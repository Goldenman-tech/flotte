-- =====================================================================
-- FLOTTE - Base de données Supabase (offre gratuite)
-- Application de Goldenman Technologies
--
-- À coller UNE FOIS dans Supabase > SQL Editor > New query > Run.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------

create table if not exists public.vehicles (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  name text not null,              -- ex. Toyota Yaris
  kind text,                       -- type : berline, minibus...
  plate text,                      -- immatriculation
  year int,
  created_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  owner_id uuid not null,          -- le propriétaire de la flotte
  role text not null check (role in ('owner','admin','driver')),
  full_name text not null,
  phone text,
  login_id text not null unique,   -- e-mail (propriétaire) ou CHF-0001 / ADM-0001
  vehicle_id uuid references public.vehicles(id) on delete set null,
  active boolean not null default true,
  must_change_password boolean not null default false,
  -- Versement attendu par jour ISO (1 = lundi ... 7 = dimanche)
  schedule jsonb not null default '{"1":0,"2":12000,"3":12000,"4":12000,"5":12000,"6":10000,"7":0}',
  start_date date not null default current_date,
  created_by uuid,
  created_at timestamptz not null default now()
);

create table if not exists public.vehicle_costs (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  vehicle_id uuid not null references public.vehicles(id) on delete cascade,
  category text not null,          -- Achat, Vignette, Carte grise, Carte bleue...
  label text,
  amount bigint not null check (amount >= 0),
  cost_date date not null default current_date,
  created_at timestamptz not null default now()
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  driver_id uuid not null references public.profiles(id) on delete cascade,
  vehicle_id uuid references public.vehicles(id) on delete set null,
  pay_date date not null default current_date,
  amount bigint not null check (amount > 0),
  method text not null default 'especes',   -- especes, orange_money, mtn_momo
  reference text,
  photo_path text,
  note text,
  status text not null default 'pending' check (status in ('pending','validated','rejected')),
  reject_reason text,
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  driver_id uuid not null references public.profiles(id) on delete cascade,
  vehicle_id uuid references public.vehicles(id) on delete set null,
  exp_date date not null default current_date,
  category text not null,
  amount bigint not null check (amount > 0),
  note text,
  photo_path text,
  status text not null default 'pending' check (status in ('pending','validated','rejected')),
  reject_reason text,
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  author_id uuid not null references public.profiles(id) on delete cascade,
  vehicle_id uuid references public.vehicles(id) on delete set null,
  kind text not null check (kind in ('incident','doleance','suggestion','commentaire')),
  body text not null,
  photo_path text,
  status text not null default 'ouvert' check (status in ('ouvert','traite')),
  created_at timestamptz not null default now()
);

create table if not exists public.audit_log (
  id bigserial primary key,
  owner_id uuid,
  actor_id uuid default auth.uid(),
  action text not null,
  details jsonb,
  created_at timestamptz not null default now()
);

create index if not exists payments_driver_idx on public.payments(driver_id, pay_date);
create index if not exists expenses_driver_idx on public.expenses(driver_id, exp_date);
create index if not exists profiles_owner_idx on public.profiles(owner_id);

create sequence if not exists public.login_seq start 1;

-- ---------------------------------------------------------------------
-- Fonctions d'aide (droits)
-- ---------------------------------------------------------------------

create or replace function public.my_owner() returns uuid
language sql stable security definer set search_path = public as $$
  select owner_id from profiles where id = auth.uid() and active
$$;

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid() and active
$$;

create or replace function public.is_manager() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role in ('owner','admin') from profiles where id = auth.uid() and active), false)
$$;

-- ---------------------------------------------------------------------
-- Création automatique du profil propriétaire à l'inscription
-- ---------------------------------------------------------------------

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.raw_user_meta_data->>'signup', '') = 'owner' then
    insert into profiles (id, owner_id, role, full_name, login_id, created_by)
    values (new.id, new.id, 'owner',
            coalesce(nullif(new.raw_user_meta_data->>'full_name', ''), 'Propriétaire'),
            lower(new.email), new.id)
    on conflict (id) do nothing;
  end if;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- Gestion des comptes (administrateurs et chauffeurs)
-- ---------------------------------------------------------------------

-- Crée un compte. Propriétaire : admin ou chauffeur. Admin : chauffeur seulement.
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
  if length(coalesce(p_password,'')) < 6 then raise exception 'Mot de passe trop court (6 caractères minimum)'; end if;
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

  insert into profiles (id, owner_id, role, full_name, phone, login_id, vehicle_id, must_change_password, created_by)
  values (new_id, me.owner_id, p_role, trim(p_full_name), p_phone, lid, p_vehicle, true, me.id);

  insert into audit_log (owner_id, action, details)
  values (me.owner_id, 'creation_compte', jsonb_build_object('compte', lid, 'role', p_role, 'nom', p_full_name));

  return json_build_object('id', new_id, 'login_id', lid);
end $$;

-- Vérifie que l'appelant peut gérer ce compte.
create or replace function public._can_manage(p_member uuid) returns profiles
language plpgsql stable security definer set search_path = public as $$
declare me profiles; m profiles;
begin
  select * into me from profiles where id = auth.uid() and active;
  select * into m from profiles where id = p_member;
  if me.id is null or m.id is null or m.owner_id <> me.owner_id or m.role = 'owner' then
    raise exception 'Non autorisé';
  end if;
  if me.role = 'owner' then return m; end if;
  if me.role = 'admin' and m.role = 'driver' then return m; end if;
  raise exception 'Non autorisé';
end $$;

-- Réinitialise le mot de passe d'un compte (le propriétaire garde toujours la main).
create or replace function public.reset_member_password(p_member uuid, p_password text) returns void
language plpgsql security definer set search_path = public, auth, extensions as $$
declare m profiles;
begin
  m := _can_manage(p_member);
  if length(coalesce(p_password,'')) < 6 then raise exception 'Mot de passe trop court'; end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')), updated_at = now() where id = p_member;
  update profiles set must_change_password = true where id = p_member;
  insert into audit_log (owner_id, action, details)
  values (m.owner_id, 'reinitialisation_mot_de_passe', jsonb_build_object('compte', m.login_id));
end $$;

-- Modifie un compte : nom, téléphone, voiture, calendrier de versement, actif/suspendu.
create or replace function public.update_member(
  p_member uuid, p_full_name text, p_phone text, p_vehicle uuid, p_schedule jsonb, p_active boolean
) returns void
language plpgsql security definer set search_path = public as $$
declare m profiles;
begin
  m := _can_manage(p_member);
  if p_vehicle is not null and not exists (select 1 from vehicles where id = p_vehicle and owner_id = m.owner_id) then
    raise exception 'Voiture inconnue';
  end if;
  update profiles set
    full_name = coalesce(nullif(trim(p_full_name), ''), full_name),
    phone = p_phone,
    vehicle_id = p_vehicle,
    schedule = coalesce(p_schedule, schedule),
    active = coalesce(p_active, active)
  where id = p_member;
  insert into audit_log (owner_id, action, details)
  values (m.owner_id, 'modification_compte', jsonb_build_object('compte', m.login_id, 'actif', p_active, 'calendrier', p_schedule));
end $$;

-- Appelé par l'utilisateur après avoir changé son propre mot de passe.
create or replace function public.password_changed() returns void
language sql security definer set search_path = public as $$
  update profiles set must_change_password = false where id = auth.uid()
$$;

-- ---------------------------------------------------------------------
-- Journal d'audit automatique sur l'argent
-- ---------------------------------------------------------------------

create or replace function public.audit_money() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into audit_log (owner_id, action, details)
  values (coalesce(new.owner_id, old.owner_id), tg_table_name || '_' || lower(tg_op),
          jsonb_build_object('avant', to_jsonb(old), 'apres', to_jsonb(new)));
  return coalesce(new, old);
end $$;

drop trigger if exists audit_payments on public.payments;
create trigger audit_payments after insert or update or delete on public.payments
for each row execute function public.audit_money();
drop trigger if exists audit_expenses on public.expenses;
create trigger audit_expenses after insert or update or delete on public.expenses
for each row execute function public.audit_money();
drop trigger if exists audit_costs on public.vehicle_costs;
create trigger audit_costs after insert or update or delete on public.vehicle_costs
for each row execute function public.audit_money();

-- ---------------------------------------------------------------------
-- Sécurité ligne par ligne (chaque flotte ne voit que ses données)
-- ---------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.vehicles enable row level security;
alter table public.vehicle_costs enable row level security;
alter table public.payments enable row level security;
alter table public.expenses enable row level security;
alter table public.reports enable row level security;
alter table public.audit_log enable row level security;

drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles for select
  using (owner_id = my_owner() and (is_manager() or id = auth.uid()));

drop policy if exists vehicles_read on public.vehicles;
create policy vehicles_read on public.vehicles for select using (owner_id = my_owner());
drop policy if exists vehicles_write on public.vehicles;
create policy vehicles_write on public.vehicles for all
  using (owner_id = my_owner() and my_role() = 'owner')
  with check (owner_id = my_owner() and my_role() = 'owner');

drop policy if exists costs_owner on public.vehicle_costs;
create policy costs_owner on public.vehicle_costs for all
  using (owner_id = my_owner() and my_role() = 'owner')
  with check (owner_id = my_owner() and my_role() = 'owner');

drop policy if exists payments_read on public.payments;
create policy payments_read on public.payments for select
  using (owner_id = my_owner() and (is_manager() or driver_id = auth.uid()));
drop policy if exists payments_insert on public.payments;
create policy payments_insert on public.payments for insert
  with check (owner_id = my_owner() and (is_manager() or (driver_id = auth.uid() and status = 'pending')));
drop policy if exists payments_update on public.payments;
create policy payments_update on public.payments for update
  using (owner_id = my_owner() and is_manager()) with check (owner_id = my_owner());

drop policy if exists expenses_read on public.expenses;
create policy expenses_read on public.expenses for select
  using (owner_id = my_owner() and (is_manager() or driver_id = auth.uid()));
drop policy if exists expenses_insert on public.expenses;
create policy expenses_insert on public.expenses for insert
  with check (owner_id = my_owner() and (is_manager() or (driver_id = auth.uid() and status = 'pending')));
drop policy if exists expenses_update on public.expenses;
create policy expenses_update on public.expenses for update
  using (owner_id = my_owner() and is_manager()) with check (owner_id = my_owner());

drop policy if exists reports_read on public.reports;
create policy reports_read on public.reports for select
  using (owner_id = my_owner() and (is_manager() or author_id = auth.uid()));
drop policy if exists reports_insert on public.reports;
create policy reports_insert on public.reports for insert
  with check (owner_id = my_owner() and author_id = auth.uid());
drop policy if exists reports_update on public.reports;
create policy reports_update on public.reports for update
  using (owner_id = my_owner() and is_manager());

drop policy if exists audit_read on public.audit_log;
create policy audit_read on public.audit_log for select
  using (owner_id = my_owner() and my_role() = 'owner');

-- ---------------------------------------------------------------------
-- Photos (stockage privé, rangé par flotte)
-- ---------------------------------------------------------------------

insert into storage.buckets (id, name, public) values ('photos', 'photos', false)
on conflict (id) do nothing;

drop policy if exists photos_insert on storage.objects;
create policy photos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = my_owner()::text);
drop policy if exists photos_read on storage.objects;
create policy photos_read on storage.objects for select to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = my_owner()::text);

grant execute on function public.create_member(text, text, text, text, uuid) to authenticated;
grant execute on function public.reset_member_password(uuid, text) to authenticated;
grant execute on function public.update_member(uuid, text, text, uuid, jsonb, boolean) to authenticated;
grant execute on function public.password_changed() to authenticated;
revoke execute on function public._can_manage(uuid) from public, anon, authenticated;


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
