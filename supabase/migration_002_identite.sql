-- =====================================================================
-- FLOTTE - Mise à jour 002 : informations personnelles du chauffeur
-- et changement du nom d'utilisateur.
-- (Déjà incluse dans schema.sql pour une nouvelle installation.)
-- =====================================================================

alter table public.profiles
  add column if not exists birth_date date,
  add column if not exists id_number text,
  add column if not exists id_photo_path text,
  add column if not exists license_photo_path text,
  add column if not exists extra jsonb not null default '{}'::jsonb,
  add column if not exists profile_completed boolean not null default false;

-- Seuls les chauffeurs doivent remplir leurs informations.
update public.profiles set profile_completed = true where role in ('owner', 'admin');

-- Nom d'utilisateur unique, sans tenir compte des majuscules.
create unique index if not exists profiles_login_lower on public.profiles (lower(login_id));

-- Profil propriétaire créé à l'inscription : déjà complet.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.raw_user_meta_data->>'signup', '') = 'owner' then
    insert into profiles (id, owner_id, role, full_name, login_id, created_by, profile_completed)
    values (new.id, new.id, 'owner',
            coalesce(nullif(new.raw_user_meta_data->>'full_name', ''), 'Propriétaire'),
            lower(new.email), new.id, true)
    on conflict (id) do nothing;
  end if;
  return new;
end $$;

-- Création d'un compte : seul le nom et le code sont obligatoires.
create or replace function public.create_member(
  p_full_name text, p_phone text, p_password text, p_role text, p_vehicle uuid default null
) returns json
language plpgsql security definer set search_path = public, auth, extensions as $$
declare
  me profiles;
  new_id uuid := gen_random_uuid();
  lid text;
  mail text;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null then raise exception 'Non autorisé'; end if;
  if p_role not in ('admin','driver') then raise exception 'Rôle invalide'; end if;
  if p_role = 'admin' and me.role <> 'owner' then
    raise exception 'Seul le propriétaire peut créer un administrateur';
  end if;
  if me.role not in ('owner','admin') then raise exception 'Non autorisé'; end if;
  if length(trim(coalesce(p_full_name,''))) < 2 then raise exception 'Nom invalide'; end if;
  if length(coalesce(p_password,'')) < 6 then raise exception 'Code trop court (6 caractères minimum)'; end if;
  if p_vehicle is not null and not exists (select 1 from vehicles where id = p_vehicle and owner_id = me.owner_id) then
    raise exception 'Voiture inconnue';
  end if;

  lid := (case when p_role = 'admin' then 'ADM-' else 'CHF-' end) || lpad(nextval('login_seq')::text, 4, '0');
  mail := lower(lid) || '@flotte.app';

  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, email_change, email_change_token_new, recovery_token)
  values ('00000000-0000-0000-0000-000000000000', new_id, 'authenticated', 'authenticated', mail,
    crypt(p_password, gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object('full_name', p_full_name), now(), now(), '', '', '', '');

  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), new_id, new_id::text,
    jsonb_build_object('sub', new_id::text, 'email', mail, 'email_verified', true),
    'email', now(), now(), now());

  insert into profiles (id, owner_id, role, full_name, phone, login_id, vehicle_id,
                        must_change_password, profile_completed, created_by)
  values (new_id, me.owner_id, p_role, trim(p_full_name), nullif(trim(coalesce(p_phone,'')), ''), lid, p_vehicle,
          true, p_role = 'admin', me.id);

  insert into audit_log (owner_id, action, details)
  values (me.owner_id, 'creation_compte', jsonb_build_object('compte', lid, 'role', p_role, 'nom', p_full_name));

  return json_build_object('id', new_id, 'login_id', lid);
end $$;

-- Le chauffeur (ou l'admin) choisit son propre nom d'utilisateur.
create or replace function public.change_my_username(p_username text) returns text
language plpgsql security definer set search_path = public, auth as $$
declare
  me profiles;
  v text := lower(trim(coalesce(p_username, '')));
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null or me.role = 'owner' then raise exception 'Non autorisé'; end if;
  if v = lower(me.login_id) then return me.login_id; end if;
  if v !~ '^[a-z0-9][a-z0-9._-]{2,29}$' then
    raise exception 'Nom d''utilisateur : 3 à 30 caractères, lettres, chiffres, point, tiret ou souligné';
  end if;
  if v ~ '^(chf|adm)-' then raise exception 'Ce début de nom est réservé'; end if;
  if exists (select 1 from profiles where lower(login_id) = v and id <> me.id) then
    raise exception 'Ce nom d''utilisateur est déjà pris';
  end if;
  update auth.users set email = v || '@flotte.app', updated_at = now() where id = me.id;
  update auth.identities
     set identity_data = identity_data || jsonb_build_object('email', v || '@flotte.app'), updated_at = now()
   where user_id = me.id and provider = 'email';
  update profiles set login_id = v where id = me.id;
  insert into audit_log (owner_id, action, details)
  values (me.owner_id, 'changement_identifiant', jsonb_build_object('ancien', me.login_id, 'nouveau', v));
  return v;
end $$;

-- Informations personnelles remplies par la personne elle-même.
create or replace function public.complete_my_profile(
  p_phone text, p_birth_date date, p_id_number text,
  p_id_photo text, p_license_photo text, p_extra jsonb default '{}'::jsonb
) returns void
language plpgsql security definer set search_path = public as $$
declare me profiles;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null then raise exception 'Non autorisé'; end if;
  if coalesce(p_phone, '') !~ '^[0-9]{9}$' then raise exception 'Téléphone : 9 chiffres'; end if;
  if p_birth_date is null or p_birth_date > current_date - interval '18 years' then
    raise exception 'Date de naissance invalide (18 ans minimum)';
  end if;
  if length(trim(coalesce(p_id_number, ''))) < 4 then raise exception 'Numéro de carte d''identité invalide'; end if;
  if coalesce(p_id_photo, me.id_photo_path) is null then raise exception 'Photo de la carte d''identité manquante'; end if;
  if me.role = 'driver' and coalesce(p_license_photo, me.license_photo_path) is null then
    raise exception 'Photo du permis de conduire manquante';
  end if;
  update profiles set
    phone = p_phone,
    birth_date = p_birth_date,
    id_number = upper(trim(p_id_number)),
    id_photo_path = coalesce(p_id_photo, id_photo_path),
    license_photo_path = coalesce(p_license_photo, license_photo_path),
    extra = coalesce(extra, '{}'::jsonb) || coalesce(p_extra, '{}'::jsonb),
    profile_completed = true
  where id = me.id;
  insert into audit_log (owner_id, action, details)
  values (me.owner_id, 'informations_personnelles', jsonb_build_object('compte', me.login_id));
end $$;

grant execute on function public.change_my_username(text) to authenticated;
grant execute on function public.complete_my_profile(text, date, text, text, text, jsonb) to authenticated;

select 'Flotte : mise à jour 002 installée' as resultat;
