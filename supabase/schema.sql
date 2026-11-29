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


-- =====================================================================
-- FLOTTE - Mise à jour 003 (version 1.0.1)
-- 4 rôles + rattachement, validation à trois niveaux, photos multiples,
-- compte de dépenses unique par voiture, papiers du chauffeur.
-- =====================================================================

-- ---------- Rôles et rattachement ----------
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('owner','superadmin','admin','driver'));
alter table public.profiles add column if not exists manager_id uuid references public.profiles(id) on delete set null;

create or replace function public.is_manager() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role in ('owner','superadmin','admin') from profiles where id = auth.uid() and active), false)
$$;

create or replace function public.is_top() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role in ('owner','superadmin') from profiles where id = auth.uid() and active), false)
$$;

-- Peut-on voir et gérer ce compte ? (propriétaire : tous ; super admin : son équipe
-- et les comptes sans responsable ; admin : ses chauffeurs)
create or replace function public.can_manage_member(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when tgt.owner_id <> me.owner_id or tgt.role = 'owner' then false
      when me.role = 'owner' then true
      when tgt.role = 'superadmin' then false
      when me.role = 'superadmin' then
           tgt.manager_id is null
        or tgt.manager_id = me.id
        or exists (select 1 from profiles a where a.id = tgt.manager_id and a.role = 'admin'
                   and (a.manager_id = me.id or a.manager_id is null))
      when me.role = 'admin' then tgt.role = 'driver' and tgt.manager_id = me.id
      else false end
    from profiles me, profiles tgt
    where me.id = auth.uid() and me.active and tgt.id = t), false)
$$;

-- Peut-on voir cette voiture ?
create or replace function public.can_see_vehicle(v uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when veh.owner_id <> me.owner_id then false
      when me.role = 'owner' then true
      when me.role = 'driver' then me.vehicle_id = veh.id
      when me.role = 'superadmin' then
           not exists (select 1 from profiles d where d.vehicle_id = veh.id and d.role = 'driver')
        or exists (select 1 from profiles d where d.vehicle_id = veh.id and d.role = 'driver' and can_manage_member(d.id))
      when me.role = 'admin' then
           exists (select 1 from profiles d where d.vehicle_id = veh.id and d.role = 'driver' and can_manage_member(d.id))
      else false end
    from profiles me, vehicles veh
    where me.id = auth.uid() and me.active and veh.id = v), false)
$$;

create or replace function public._can_manage(p_member uuid) returns profiles
language plpgsql stable security definer set search_path = public as $$
declare m profiles;
begin
  select * into m from profiles where id = p_member;
  if m.id is null or m.role = 'owner' or m.id = auth.uid() or not can_manage_member(p_member) then
    raise exception 'Non autorisé';
  end if;
  return m;
end $$;
revoke execute on function public._can_manage(uuid) from public, anon, authenticated;

-- Création de compte avec responsable.
drop function if exists public.create_member(text, text, text, text, uuid);
create or replace function public.create_member(
  p_full_name text, p_phone text, p_password text, p_role text,
  p_vehicle uuid default null, p_manager uuid default null
) returns json
language plpgsql security definer set search_path = public, auth, extensions as $$
declare
  me profiles;
  mg profiles;
  new_id uuid := gen_random_uuid();
  lid text;
  mail text;
  mgr uuid;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null then raise exception 'Non autorisé'; end if;
  if p_role not in ('superadmin','admin','driver') then raise exception 'Rôle invalide'; end if;
  if p_role = 'superadmin' and me.role <> 'owner' then
    raise exception 'Seul le propriétaire peut créer un super administrateur';
  end if;
  if p_role = 'admin' and me.role not in ('owner','superadmin') then
    raise exception 'Seuls le propriétaire et le super administrateur peuvent créer un administrateur';
  end if;
  if me.role not in ('owner','superadmin','admin') then raise exception 'Non autorisé'; end if;
  if length(trim(coalesce(p_full_name,''))) < 2 then raise exception 'Nom invalide'; end if;
  if length(coalesce(p_password,'')) < 6 then raise exception 'Code trop court (6 caractères minimum)'; end if;
  if p_vehicle is not null and not exists (select 1 from vehicles where id = p_vehicle and owner_id = me.owner_id) then
    raise exception 'Voiture inconnue';
  end if;

  -- Responsable
  if me.role = 'admin' then
    mgr := me.id;
  elsif me.role = 'superadmin' then
    mgr := coalesce(p_manager, me.id);
    if p_role = 'admin' then mgr := me.id; end if;
  else
    mgr := p_manager;
  end if;
  if p_role = 'superadmin' then mgr := null; end if;
  if mgr is not null and mgr <> me.id then
    select * into mg from profiles where id = mgr and owner_id = me.owner_id and active;
    if mg.id is null then raise exception 'Responsable inconnu'; end if;
    if p_role = 'admin' and mg.role <> 'superadmin' then
      raise exception 'Un administrateur dépend d''un super administrateur';
    end if;
    if p_role = 'driver' and mg.role not in ('superadmin','admin') then
      raise exception 'Un chauffeur dépend d''un administrateur ou d''un super administrateur';
    end if;
    if me.role = 'superadmin' and not (mg.role = 'admin' and mg.manager_id = me.id) then
      raise exception 'Vous ne pouvez rattacher qu''à vous-même ou à vos administrateurs';
    end if;
  end if;

  lid := (case p_role when 'superadmin' then 'SAD-' when 'admin' then 'ADM-' else 'CHF-' end)
         || lpad(nextval('login_seq')::text, 4, '0');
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

  insert into profiles (id, owner_id, role, full_name, phone, login_id, vehicle_id, manager_id,
                        must_change_password, profile_completed, created_by)
  values (new_id, me.owner_id, p_role, trim(p_full_name), nullif(trim(coalesce(p_phone,'')), ''), lid,
          case when p_role = 'driver' then p_vehicle end, mgr, true, p_role <> 'driver', me.id);

  insert into audit_log (owner_id, action, details)
  values (me.owner_id, 'creation_compte',
          jsonb_build_object('compte', lid, 'role', p_role, 'nom', p_full_name, 'responsable', mgr));

  return json_build_object('id', new_id, 'login_id', lid);
end $$;
grant execute on function public.create_member(text, text, text, text, uuid, uuid) to authenticated;

-- Changer le responsable d'un compte.
create or replace function public.set_member_manager(p_member uuid, p_manager uuid) returns void
language plpgsql security definer set search_path = public as $$
declare me profiles; m profiles; mg profiles;
begin
  m := _can_manage(p_member);
  select * into me from profiles where id = auth.uid();
  if me.role = 'admin' then raise exception 'Non autorisé'; end if;
  if m.role = 'superadmin' then raise exception 'Le super administrateur dépend directement du propriétaire'; end if;
  if p_manager is null then
    if me.role <> 'owner' then raise exception 'Seul le propriétaire peut retirer un responsable'; end if;
  else
    select * into mg from profiles where id = p_manager and owner_id = m.owner_id and active;
    if mg.id is null then raise exception 'Responsable inconnu'; end if;
    if m.role = 'admin' and mg.role <> 'superadmin' then
      raise exception 'Un administrateur dépend d''un super administrateur';
    end if;
    if m.role = 'driver' and mg.role not in ('superadmin','admin') then
      raise exception 'Un chauffeur dépend d''un administrateur ou d''un super administrateur';
    end if;
    if me.role = 'superadmin' and not (mg.id = me.id or (mg.role = 'admin' and mg.manager_id = me.id)) then
      raise exception 'Vous ne pouvez rattacher qu''à vous-même ou à vos administrateurs';
    end if;
  end if;
  update profiles set manager_id = p_manager where id = p_member;
  insert into audit_log (owner_id, action, details)
  values (m.owner_id, 'changement_responsable', jsonb_build_object('compte', m.login_id, 'responsable', p_manager));
end $$;
grant execute on function public.set_member_manager(uuid, uuid) to authenticated;

-- Nom d'utilisateur : préfixes réservés.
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
  if v ~ '^(chf|adm|sad)-' then raise exception 'Ce début de nom est réservé'; end if;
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

-- ---------- Photos multiples ----------
alter table public.payments add column if not exists photos jsonb not null default '[]'::jsonb;
alter table public.expenses add column if not exists photos jsonb not null default '[]'::jsonb;
alter table public.reports  add column if not exists photos jsonb not null default '[]'::jsonb;

-- ---------- Dépenses : compte unique par voiture ----------
alter table public.expenses alter column driver_id drop not null;
alter table public.expenses add column if not exists kind text not null default 'exploitation';
alter table public.expenses drop constraint if exists expenses_kind_check;
alter table public.expenses add constraint expenses_kind_check check (kind in ('depart','exploitation'));

-- ---------- Validation à trois niveaux ----------
alter table public.payments
  add column if not exists admin_decision text, add column if not exists admin_by uuid,
  add column if not exists admin_at timestamptz, add column if not exists admin_reason text,
  add column if not exists sa_decision text, add column if not exists sa_by uuid,
  add column if not exists sa_at timestamptz, add column if not exists sa_reason text,
  add column if not exists owner_decision text, add column if not exists owner_by uuid,
  add column if not exists owner_at timestamptz, add column if not exists owner_reason text;
alter table public.expenses
  add column if not exists admin_decision text, add column if not exists admin_by uuid,
  add column if not exists admin_at timestamptz, add column if not exists admin_reason text,
  add column if not exists sa_decision text, add column if not exists sa_by uuid,
  add column if not exists sa_at timestamptz, add column if not exists sa_reason text,
  add column if not exists owner_decision text, add column if not exists owner_by uuid,
  add column if not exists owner_at timestamptz, add column if not exists owner_reason text;

-- Reprise des décisions déjà prises (avant les déclencheurs).
update public.payments p set admin_decision = p.status, admin_by = p.reviewed_by, admin_at = p.reviewed_at, admin_reason = p.reject_reason
 where p.status in ('validated','rejected') and p.admin_decision is null and p.sa_decision is null and p.owner_decision is null
   and exists (select 1 from public.profiles r where r.id = p.reviewed_by and r.role = 'admin');
update public.payments p set owner_decision = p.status, owner_by = p.reviewed_by, owner_at = p.reviewed_at, owner_reason = p.reject_reason
 where p.status in ('validated','rejected') and p.admin_decision is null and p.sa_decision is null and p.owner_decision is null;
update public.expenses p set admin_decision = p.status, admin_by = p.reviewed_by, admin_at = p.reviewed_at, admin_reason = p.reject_reason
 where p.status in ('validated','rejected') and p.admin_decision is null and p.sa_decision is null and p.owner_decision is null
   and exists (select 1 from public.profiles r where r.id = p.reviewed_by and r.role = 'admin');
update public.expenses p set owner_decision = p.status, owner_by = p.reviewed_by, owner_at = p.reviewed_at, owner_reason = p.reject_reason
 where p.status in ('validated','rejected') and p.admin_decision is null and p.sa_decision is null and p.owner_decision is null;

-- Reprise des anciennes dépenses de voiture dans le compte unique.
insert into public.expenses (id, owner_id, driver_id, vehicle_id, exp_date, category, amount, note, kind, status,
                             owner_decision, owner_by, owner_at, created_by, created_at)
select c.id, c.owner_id, null, c.vehicle_id, c.cost_date, c.category, c.amount, c.label, 'depart', 'validated',
       'validated', c.owner_id, c.created_at, c.owner_id, c.created_at
  from public.vehicle_costs c
 where c.amount > 0
on conflict (id) do nothing;

-- Statut = décision de la personne la plus haute qui s'est prononcée.
-- À la création : décision automatique du créateur s'il est responsable ;
-- chauffeur et administrateur : seulement le jour même.
create or replace function public.money_rules() returns trigger
language plpgsql security definer set search_path = public as $$
declare r text; d date; today date := (now() at time zone 'Africa/Douala')::date;
begin
  if tg_op = 'INSERT' then
    select role into r from profiles where id = auth.uid();
    if r is not null then
      new.admin_decision := null; new.sa_decision := null; new.owner_decision := null;
      new.created_by := auth.uid();
      if tg_table_name = 'payments' then d := new.pay_date; else d := new.exp_date; end if;
      if r in ('driver','admin') and d <> today then
        raise exception 'Seuls le propriétaire et le super administrateur peuvent saisir une autre date que aujourd''hui';
      end if;
      if r = 'owner' then
        new.owner_decision := 'validated'; new.owner_by := auth.uid(); new.owner_at := now();
      elsif r = 'superadmin' then
        new.sa_decision := 'validated'; new.sa_by := auth.uid(); new.sa_at := now();
      elsif r = 'admin' then
        new.admin_decision := 'validated'; new.admin_by := auth.uid(); new.admin_at := now();
      end if;
      if tg_table_name = 'expenses' and r in ('driver','admin') then new.kind := 'exploitation'; end if;
    end if;
  end if;
  new.status := coalesce(new.owner_decision, new.sa_decision, new.admin_decision, 'pending');
  new.reject_reason := case when new.status = 'rejected' then
      case when new.owner_decision is not null then new.owner_reason
           when new.sa_decision is not null then new.sa_reason
           else new.admin_reason end end;
  return new;
end $$;

drop trigger if exists payments_rules on public.payments;
create trigger payments_rules before insert or update on public.payments
for each row execute function public.money_rules();
drop trigger if exists expenses_rules on public.expenses;
create trigger expenses_rules before insert or update on public.expenses
for each row execute function public.money_rules();

-- Décider (valider, invalider, ou annuler sa décision = null).
create or replace function public.decide(p_table text, p_id uuid, p_decision text, p_reason text default null)
returns void
language plpgsql security definer set search_path = public as $$
declare me profiles; drv uuid; veh uuid; own uuid; lvl text;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null or me.role not in ('owner','superadmin','admin') then raise exception 'Non autorisé'; end if;
  if p_decision is not null and p_decision not in ('validated','rejected') then raise exception 'Décision invalide'; end if;
  if p_table = 'payments' then
    select driver_id, vehicle_id, owner_id into drv, veh, own from payments where id = p_id;
  elsif p_table = 'expenses' then
    select driver_id, vehicle_id, owner_id into drv, veh, own from expenses where id = p_id;
  else
    raise exception 'Table invalide';
  end if;
  if own is null or own <> me.owner_id then raise exception 'Introuvable'; end if;
  if not (me.role = 'owner'
          or (drv is not null and can_manage_member(drv))
          or (drv is null and me.role = 'superadmin' and veh is not null and can_see_vehicle(veh))) then
    raise exception 'Non autorisé';
  end if;
  lvl := case me.role when 'owner' then 'owner' when 'superadmin' then 'sa' else 'admin' end;
  execute format('update public.%I set %I = $1, %I = $2, %I = now(), %I = $3, reviewed_by = $2, reviewed_at = now() where id = $4',
                 p_table, lvl || '_decision', lvl || '_by', lvl || '_at', lvl || '_reason')
    using p_decision, me.id, case when p_decision = 'rejected' then p_reason end, p_id;
end $$;
grant execute on function public.decide(text, uuid, text, text) to authenticated;

-- ---------- Signalements : état « rejeté » ----------
alter table public.reports drop constraint if exists reports_status_check;
alter table public.reports add constraint reports_status_check check (status in ('ouvert','traite','rejete'));

-- ---------- Papiers du chauffeur ----------
create table if not exists public.member_documents (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  member_id uuid not null references public.profiles(id) on delete cascade,
  name text not null,
  number text,
  photos jsonb not null default '[]'::jsonb,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.member_documents enable row level security;

-- ---------- Droits (sécurité ligne par ligne) ----------
drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles for select
  using (owner_id = my_owner() and (id = auth.uid() or role = 'owner' or can_manage_member(id)));

drop policy if exists vehicles_read on public.vehicles;
create policy vehicles_read on public.vehicles for select
  using (owner_id = my_owner() and can_see_vehicle(id));
drop policy if exists vehicles_write on public.vehicles;
drop policy if exists vehicles_insert on public.vehicles;
create policy vehicles_insert on public.vehicles for insert
  with check (owner_id = my_owner() and is_top());
drop policy if exists vehicles_update on public.vehicles;
create policy vehicles_update on public.vehicles for update
  using (owner_id = my_owner() and is_top() and can_see_vehicle(id))
  with check (owner_id = my_owner());
drop policy if exists vehicles_delete on public.vehicles;
create policy vehicles_delete on public.vehicles for delete
  using (owner_id = my_owner() and my_role() = 'owner');

drop policy if exists payments_read on public.payments;
create policy payments_read on public.payments for select
  using (owner_id = my_owner() and (driver_id = auth.uid() or can_manage_member(driver_id)));
drop policy if exists payments_insert on public.payments;
create policy payments_insert on public.payments for insert
  with check (owner_id = my_owner() and (driver_id = auth.uid() or can_manage_member(driver_id)));
drop policy if exists payments_update on public.payments;

drop policy if exists expenses_read on public.expenses;
create policy expenses_read on public.expenses for select
  using (owner_id = my_owner() and (
       driver_id = auth.uid()
    or (driver_id is not null and can_manage_member(driver_id) and (is_top() or kind = 'exploitation'))
    or (is_top() and vehicle_id is not null and can_see_vehicle(vehicle_id))));
drop policy if exists expenses_insert on public.expenses;
create policy expenses_insert on public.expenses for insert
  with check (owner_id = my_owner() and (
       driver_id = auth.uid()
    or (driver_id is not null and can_manage_member(driver_id))
    or (driver_id is null and is_top() and vehicle_id is not null and can_see_vehicle(vehicle_id))));
drop policy if exists expenses_update on public.expenses;

drop policy if exists reports_read on public.reports;
create policy reports_read on public.reports for select
  using (owner_id = my_owner() and (author_id = auth.uid() or (is_top() and can_manage_member(author_id))));
drop policy if exists reports_update on public.reports;
create policy reports_update on public.reports for update
  using (owner_id = my_owner() and is_top() and can_manage_member(author_id));

drop policy if exists documents_read on public.member_documents;
create policy documents_read on public.member_documents for select
  using (owner_id = my_owner() and (member_id = auth.uid() or can_manage_member(member_id)));
drop policy if exists documents_write on public.member_documents;
create policy documents_write on public.member_documents for all
  using (owner_id = my_owner() and (member_id = auth.uid() or can_manage_member(member_id)))
  with check (owner_id = my_owner() and (member_id = auth.uid() or can_manage_member(member_id)));

-- Comptes existants : un chauffeur créé par un administrateur lui est rattaché.
update public.profiles d set manager_id = d.created_by
 where d.role = 'driver' and d.manager_id is null
   and exists (select 1 from public.profiles c where c.id = d.created_by and c.role in ('admin','superadmin'));

select 'Flotte : mise a jour 003 installee' as resultat;


-- =====================================================================
-- FLOTTE - Mise à jour 004 (version 1.0.2)
-- Discussions (dépenses, signalements, notes sur un membre), chat privé,
-- pastilles de notification (éléments vus / non vus).
-- =====================================================================

alter table public.vehicles add column if not exists created_by uuid default auth.uid();

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  kind text not null check (kind in ('expense','report','member','chat')),
  ref_id uuid,
  peer_a uuid,
  peer_b uuid,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null default '',
  photos jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists messages_ref_idx on public.messages (kind, ref_id, created_at);
create index if not exists messages_peer_idx on public.messages (peer_a, peer_b, created_at);
alter table public.messages enable row level security; -- accès uniquement par les fonctions ci-dessous

create table if not exists public.seen (
  user_id uuid not null references public.profiles(id) on delete cascade,
  key text not null,
  seen_at timestamptz not null default now(),
  primary key (user_id, key)
);
alter table public.seen enable row level security;
drop policy if exists seen_own on public.seen;
create policy seen_own on public.seen for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create or replace function public.seen_at(p_key text) returns timestamptz
language sql stable security definer set search_path = public as $$
  select coalesce((select seen_at from seen where user_id = auth.uid() and key = p_key), 'epoch'::timestamptz)
$$;

-- Qui peut lire et écrire dans une discussion ?
create or replace function public.can_access_thread(p_kind text, p_ref uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare me profiles;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null then return false; end if;
  if p_kind = 'expense' then
    return exists (select 1 from expenses e where e.id = p_ref and e.owner_id = me.owner_id and (
         e.driver_id = me.id
      or (e.driver_id is not null and can_manage_member(e.driver_id)
          and (me.role in ('owner','superadmin') or e.kind = 'exploitation'))
      or (me.role in ('owner','superadmin') and e.vehicle_id is not null and can_see_vehicle(e.vehicle_id))));
  elsif p_kind = 'report' then
    return exists (select 1 from reports r where r.id = p_ref and r.owner_id = me.owner_id and (
         r.author_id = me.id or (me.role in ('owner','superadmin') and can_manage_member(r.author_id))));
  elsif p_kind = 'member' then
    return me.role in ('owner','superadmin','admin') and can_manage_member(p_ref);
  end if;
  return false;
end $$;

-- Qui peut discuter avec qui (chat privé) ?
create or replace function public.can_chat(p_other uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare me profiles; o profiles; mgr profiles;
begin
  select * into me from profiles where id = auth.uid() and active;
  select * into o from profiles where id = p_other and active;
  if me.id is null or o.id is null or o.owner_id <> me.owner_id or o.id = me.id then return false; end if;
  if me.role = 'owner' or o.role = 'owner' then return true; end if;
  if me.role = 'superadmin' then return o.role <> 'superadmin' and can_manage_member(o.id); end if;
  if me.role = 'admin' then
    return o.id = me.manager_id or (o.role = 'driver' and o.manager_id = me.id);
  end if;
  if me.role = 'driver' then
    if o.id = me.manager_id then return true; end if;
    select * into mgr from profiles where id = me.manager_id;
    return mgr.id is not null and o.id = mgr.manager_id;
  end if;
  return false;
end $$;

create or replace function public.chat_contacts()
returns table (id uuid, full_name text, role text, unread int, last_at timestamptz, last_body text)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.role,
    (select count(*)::int from messages m
      where m.kind = 'chat' and m.sender_id = p.id
        and m.peer_a = least(p.id, auth.uid()) and m.peer_b = greatest(p.id, auth.uid())
        and m.created_at > seen_at('chat:' || p.id)),
    (select max(m.created_at) from messages m
      where m.kind = 'chat' and m.peer_a = least(p.id, auth.uid()) and m.peer_b = greatest(p.id, auth.uid())),
    (select m.body from messages m
      where m.kind = 'chat' and m.peer_a = least(p.id, auth.uid()) and m.peer_b = greatest(p.id, auth.uid())
      order by m.created_at desc limit 1)
  from profiles p
  where p.active and p.id <> auth.uid() and can_chat(p.id)
  order by 5 desc nulls last, 2
$$;

create or replace function public.get_messages(p_kind text, p_ref uuid, p_other uuid default null)
returns table (id uuid, sender_id uuid, sender_name text, sender_role text, body text, photos jsonb, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_kind = 'chat' then
    if not can_chat(p_other) then raise exception 'Non autorisé'; end if;
    return query
      select m.id, m.sender_id, p.full_name, p.role, m.body, m.photos, m.created_at
        from messages m join profiles p on p.id = m.sender_id
       where m.kind = 'chat' and m.peer_a = least(p_other, auth.uid()) and m.peer_b = greatest(p_other, auth.uid())
       order by m.created_at;
  else
    if not can_access_thread(p_kind, p_ref) then raise exception 'Non autorisé'; end if;
    return query
      select m.id, m.sender_id, p.full_name, p.role, m.body, m.photos, m.created_at
        from messages m join profiles p on p.id = m.sender_id
       where m.kind = p_kind and m.ref_id = p_ref
       order by m.created_at;
  end if;
end $$;

create or replace function public.send_message(
  p_kind text, p_ref uuid, p_other uuid, p_body text, p_photos jsonb default '[]'::jsonb
) returns void
language plpgsql security definer set search_path = public as $$
declare me profiles; k text;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null then raise exception 'Non autorisé'; end if;
  if length(trim(coalesce(p_body, ''))) = 0 and jsonb_array_length(coalesce(p_photos, '[]'::jsonb)) = 0 then
    raise exception 'Message vide';
  end if;
  if p_kind = 'chat' then
    if not can_chat(p_other) then raise exception 'Non autorisé'; end if;
    insert into messages (owner_id, kind, peer_a, peer_b, sender_id, body, photos)
    values (me.owner_id, 'chat', least(p_other, me.id), greatest(p_other, me.id), me.id,
            trim(coalesce(p_body, '')), coalesce(p_photos, '[]'::jsonb));
    k := 'chat:' || p_other;
  else
    if not can_access_thread(p_kind, p_ref) then raise exception 'Non autorisé'; end if;
    insert into messages (owner_id, kind, ref_id, sender_id, body, photos)
    values (me.owner_id, p_kind, p_ref, me.id, trim(coalesce(p_body, '')), coalesce(p_photos, '[]'::jsonb));
    k := p_kind || ':' || p_ref;
  end if;
  insert into seen (user_id, key, seen_at) values (me.id, k, now())
  on conflict (user_id, key) do update set seen_at = now();
end $$;

create or replace function public.mark_seen(p_keys text[]) returns void
language plpgsql security definer set search_path = public as $$
declare k text;
begin
  if auth.uid() is null then return; end if;
  foreach k in array coalesce(p_keys, '{}') loop
    insert into seen (user_id, key, seen_at) values (auth.uid(), k, now())
    on conflict (user_id, key) do update set seen_at = now();
  end loop;
end $$;

-- Discussions avec des messages non lus (pour les points sur les listes).
create or replace function public.unread_threads(p_kind text)
returns table (ref_id uuid, n int)
language sql stable security definer set search_path = public as $$
  select m.ref_id, count(*)::int
    from messages m
   where m.kind = p_kind and m.sender_id <> auth.uid()
     and m.created_at > seen_at(p_kind || ':' || m.ref_id)
     and can_access_thread(p_kind, m.ref_id)
   group by m.ref_id
$$;

-- Ma décision manque-t-elle ? (personne à mon niveau ou au-dessus ne s'est prononcé)
create or replace function public._needs_me(lvl text, a text, s text, o text) returns boolean
language sql immutable as $$
  select case lvl when 'owner' then o is null
                  when 'sa' then o is null and s is null
                  else o is null and s is null and a is null end
$$;

-- Toutes les pastilles de la personne connectée.
create or replace function public.my_badges() returns json
language plpgsql stable security definer set search_path = public as $$
declare
  me profiles; lvl text;
  v_pay int := 0; v_exp int := 0; v_rep int := 0; v_team int := 0; v_cars int := 0; v_dash int := 0; v_chat int := 0;
  d_exp int := 0; d_inc int := 0; d_dol int := 0;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null then return '{}'::json; end if;

  select count(*) into v_chat from messages m
   where m.kind = 'chat' and m.sender_id <> me.id and me.id in (m.peer_a, m.peer_b)
     and m.created_at > seen_at('chat:' || m.sender_id);

  if me.role = 'driver' then
    select count(*) into d_exp from expenses e
     where e.driver_id = me.id and exists (select 1 from messages m where m.kind = 'expense' and m.ref_id = e.id
       and m.sender_id <> me.id and m.created_at > seen_at('expense:' || e.id));
    select count(*) into d_inc from reports r
     where r.author_id = me.id and r.kind = 'incident' and exists (select 1 from messages m where m.kind = 'report'
       and m.ref_id = r.id and m.sender_id <> me.id and m.created_at > seen_at('report:' || r.id));
    select count(*) into d_dol from reports r
     where r.author_id = me.id and r.kind <> 'incident' and exists (select 1 from messages m where m.kind = 'report'
       and m.ref_id = r.id and m.sender_id <> me.id and m.created_at > seen_at('report:' || r.id));
  else
    lvl := case me.role when 'owner' then 'owner' when 'superadmin' then 'sa' else 'admin' end;

    select count(*) into v_pay from payments p
     where p.owner_id = me.owner_id and p.created_at > now() - interval '60 days'
       and can_manage_member(p.driver_id)
       and _needs_me(lvl, p.admin_decision, p.sa_decision, p.owner_decision)
       and (p.status = 'pending' or p.created_at > seen_at('payment:' || p.id));

    select count(*) into v_exp from expenses e
     where e.owner_id = me.owner_id and e.created_at > now() - interval '60 days'
       and can_access_thread('expense', e.id)
       and (
         (_needs_me(lvl, e.admin_decision, e.sa_decision, e.owner_decision)
          and (e.status = 'pending' or e.created_at > seen_at('expense-item:' || e.id)))
         or exists (select 1 from messages m where m.kind = 'expense' and m.ref_id = e.id
                    and m.sender_id <> me.id and m.created_at > seen_at('expense:' || e.id)));

    if me.role in ('owner','superadmin') then
      select count(*) into v_rep from reports r
       where r.owner_id = me.owner_id and can_manage_member(r.author_id)
         and ((r.status = 'ouvert' and r.created_at > seen_at('report-item:' || r.id))
              or exists (select 1 from messages m where m.kind = 'report' and m.ref_id = r.id
                         and m.sender_id <> me.id and m.created_at > seen_at('report:' || r.id)));

      select count(*) into v_cars from vehicles v
       where v.owner_id = me.owner_id and can_see_vehicle(v.id)
         and v.created_by is distinct from me.id
         and v.created_at > greatest(seen_at('tab:voitures'), me.created_at);
    end if;

    select count(*) into v_team from profiles p
     where p.owner_id = me.owner_id and p.id <> me.id and can_manage_member(p.id)
       and p.created_by is distinct from me.id
       and p.created_at > greatest(seen_at('tab:equipe'), me.created_at);

    select count(*) into v_dash from payments p
     where p.owner_id = me.owner_id and can_manage_member(p.driver_id)
       and p.created_by is distinct from me.id
       and p.created_at > greatest(seen_at('tab:tableau'), me.created_at);
  end if;

  return json_build_object(
    'versements', v_pay, 'depenses', v_exp, 'signalements', v_rep, 'valider', v_pay + v_exp + v_rep,
    'equipe', v_team, 'voitures', v_cars, 'tableau', v_dash, 'chat', v_chat,
    'd_depense', d_exp, 'd_incident', d_inc, 'd_doleance', d_dol, 'signaler', d_inc + d_dol);
end $$;

grant execute on function public.chat_contacts() to authenticated;
grant execute on function public.get_messages(text, uuid, uuid) to authenticated;
grant execute on function public.send_message(text, uuid, uuid, text, jsonb) to authenticated;
grant execute on function public.mark_seen(text[]) to authenticated;
grant execute on function public.unread_threads(text) to authenticated;
grant execute on function public.my_badges() to authenticated;

select 'Flotte : mise a jour 004 installee' as resultat;


-- =====================================================================
-- FLOTTE - Mise à jour 005 (version 1.0.3)
-- Contrat du chauffeur, papiers du véhicule, corrections du passé,
-- journal des actions (super administrateur), réglages de la flotte.
-- =====================================================================

-- ---------- Réglages de la flotte (choix du propriétaire) ----------
create table if not exists public.fleet_settings (
  owner_id uuid primary key,
  sa_can_edit_past boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.fleet_settings enable row level security;
drop policy if exists settings_read on public.fleet_settings;
create policy settings_read on public.fleet_settings for select using (owner_id = my_owner());
drop policy if exists settings_write on public.fleet_settings;
create policy settings_write on public.fleet_settings for all
  using (owner_id = my_owner() and my_role() = 'owner')
  with check (owner_id = my_owner() and my_role() = 'owner');

-- ---------- Contrat du chauffeur (documents « contrat ») ----------
alter table public.member_documents add column if not exists category text not null default 'autre';
alter table public.member_documents drop constraint if exists member_documents_category_check;
alter table public.member_documents add constraint member_documents_category_check check (category in ('autre','contrat'));

drop policy if exists documents_write on public.member_documents;
drop policy if exists documents_insert on public.member_documents;
create policy documents_insert on public.member_documents for insert
  with check (owner_id = my_owner() and (
    can_manage_member(member_id) or (member_id = auth.uid() and category = 'autre')));
drop policy if exists documents_update on public.member_documents;
create policy documents_update on public.member_documents for update
  using (owner_id = my_owner() and (can_manage_member(member_id) or (member_id = auth.uid() and category = 'autre')))
  with check (owner_id = my_owner() and (can_manage_member(member_id) or (member_id = auth.uid() and category = 'autre')));
drop policy if exists documents_delete on public.member_documents;
create policy documents_delete on public.member_documents for delete
  using (owner_id = my_owner() and (can_manage_member(member_id) or (member_id = auth.uid() and category = 'autre')));

-- ---------- Papiers originaux du véhicule (propriétaire et super admin) ----------
create table if not exists public.vehicle_documents (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null,
  vehicle_id uuid not null references public.vehicles(id) on delete cascade,
  name text not null,
  number text,
  expires_on date,
  photos jsonb not null default '[]'::jsonb,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.vehicle_documents enable row level security;
drop policy if exists vdocs_all on public.vehicle_documents;
create policy vdocs_all on public.vehicle_documents for all
  using (owner_id = my_owner() and is_top() and can_see_vehicle(vehicle_id))
  with check (owner_id = my_owner() and is_top() and can_see_vehicle(vehicle_id));

-- ---------- Corrections du passé (propriétaire ; super admin si autorisé) ----------
create or replace function public.edit_money(
  p_table text, p_id uuid, p_amount bigint, p_date date, p_note text, p_category text default null
) returns void
language plpgsql security definer set search_path = public as $$
declare me profiles; drv uuid; veh uuid; own uuid; allowed boolean;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null or me.role not in ('owner','superadmin') then
    raise exception 'Seuls le propriétaire et le super administrateur peuvent corriger';
  end if;
  if me.role = 'superadmin' then
    select coalesce((select sa_can_edit_past from fleet_settings where owner_id = me.owner_id), true) into allowed;
    if not allowed then raise exception 'Le propriétaire a retiré ce droit au super administrateur'; end if;
  end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Montant invalide'; end if;
  if p_table = 'payments' then
    select driver_id, vehicle_id, owner_id into drv, veh, own from payments where id = p_id;
  elsif p_table = 'expenses' then
    select driver_id, vehicle_id, owner_id into drv, veh, own from expenses where id = p_id;
  else
    raise exception 'Table invalide';
  end if;
  if own is null or own <> me.owner_id then raise exception 'Introuvable'; end if;
  if not (me.role = 'owner' or (drv is not null and can_manage_member(drv))
          or (drv is null and veh is not null and can_see_vehicle(veh))) then
    raise exception 'Non autorisé';
  end if;
  if p_table = 'payments' then
    update payments set amount = p_amount, pay_date = coalesce(p_date, pay_date), note = p_note where id = p_id;
  else
    update expenses set amount = p_amount, exp_date = coalesce(p_date, exp_date), note = p_note,
                        category = coalesce(nullif(trim(coalesce(p_category, '')), ''), category)
     where id = p_id;
  end if;
end $$;
grant execute on function public.edit_money(text, uuid, bigint, date, text, text) to authenticated;

-- ---------- Journal : enregistrer aussi voitures, comptes, signalements, papiers ----------
create or replace function public.audit_row() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return coalesce(new, old); end if;
  insert into audit_log (owner_id, action, details)
  values (coalesce(new.owner_id, old.owner_id), tg_table_name || '_' || lower(tg_op),
          jsonb_build_object('avant', to_jsonb(old), 'apres', to_jsonb(new)));
  return coalesce(new, old);
end $$;

drop trigger if exists audit_vehicles on public.vehicles;
create trigger audit_vehicles after insert or update or delete on public.vehicles
for each row execute function public.audit_row();
drop trigger if exists audit_profiles on public.profiles;
create trigger audit_profiles after update on public.profiles
for each row execute function public.audit_row();
drop trigger if exists audit_reports on public.reports;
create trigger audit_reports after update on public.reports
for each row execute function public.audit_row();
drop trigger if exists audit_mdocs on public.member_documents;
create trigger audit_mdocs after insert or update or delete on public.member_documents
for each row execute function public.audit_row();
drop trigger if exists audit_vdocs on public.vehicle_documents;
create trigger audit_vdocs after insert or update or delete on public.vehicle_documents
for each row execute function public.audit_row();

-- Journal lisible (propriétaire : tout ; super admin : ses propres actions).
create or replace function public.journal(p_only_superadmins boolean default true, p_limit int default 300)
returns table (id bigint, created_at timestamptz, actor_id uuid, actor_name text, actor_role text, action text, details jsonb)
language plpgsql stable security definer set search_path = public as $$
declare me profiles;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null or me.role not in ('owner','superadmin') then raise exception 'Non autorisé'; end if;
  return query
    select a.id, a.created_at, a.actor_id, p.full_name, p.role, a.action, a.details
      from audit_log a left join profiles p on p.id = a.actor_id
     where a.owner_id = me.owner_id
       and (case when me.role = 'owner' then (not p_only_superadmins or p.role = 'superadmin')
                 else a.actor_id = me.id end)
     order by a.created_at desc
     limit greatest(1, least(coalesce(p_limit, 300), 2000));
end $$;
grant execute on function public.journal(boolean, int) to authenticated;

-- ---------- Pastilles : + journal du super administrateur (pour le propriétaire) ----------
create or replace function public.my_badges() returns json
language plpgsql stable security definer set search_path = public as $$
declare
  me profiles; lvl text;
  v_pay int := 0; v_exp int := 0; v_rep int := 0; v_team int := 0; v_cars int := 0; v_dash int := 0; v_chat int := 0;
  v_journal int := 0; d_exp int := 0; d_inc int := 0; d_dol int := 0;
begin
  select * into me from profiles where id = auth.uid() and active;
  if me.id is null then return '{}'::json; end if;

  select count(*) into v_chat from messages m
   where m.kind = 'chat' and m.sender_id <> me.id and me.id in (m.peer_a, m.peer_b)
     and m.created_at > seen_at('chat:' || m.sender_id);

  if me.role = 'driver' then
    select count(*) into d_exp from expenses e
     where e.driver_id = me.id and exists (select 1 from messages m where m.kind = 'expense' and m.ref_id = e.id
       and m.sender_id <> me.id and m.created_at > seen_at('expense:' || e.id));
    select count(*) into d_inc from reports r
     where r.author_id = me.id and r.kind = 'incident' and exists (select 1 from messages m where m.kind = 'report'
       and m.ref_id = r.id and m.sender_id <> me.id and m.created_at > seen_at('report:' || r.id));
    select count(*) into d_dol from reports r
     where r.author_id = me.id and r.kind <> 'incident' and exists (select 1 from messages m where m.kind = 'report'
       and m.ref_id = r.id and m.sender_id <> me.id and m.created_at > seen_at('report:' || r.id));
  else
    lvl := case me.role when 'owner' then 'owner' when 'superadmin' then 'sa' else 'admin' end;

    select count(*) into v_pay from payments p
     where p.owner_id = me.owner_id and p.created_at > now() - interval '60 days'
       and can_manage_member(p.driver_id)
       and _needs_me(lvl, p.admin_decision, p.sa_decision, p.owner_decision)
       and (p.status = 'pending' or p.created_at > seen_at('payment:' || p.id));

    select count(*) into v_exp from expenses e
     where e.owner_id = me.owner_id and e.created_at > now() - interval '60 days'
       and can_access_thread('expense', e.id)
       and (
         (_needs_me(lvl, e.admin_decision, e.sa_decision, e.owner_decision)
          and (e.status = 'pending' or e.created_at > seen_at('expense-item:' || e.id)))
         or exists (select 1 from messages m where m.kind = 'expense' and m.ref_id = e.id
                    and m.sender_id <> me.id and m.created_at > seen_at('expense:' || e.id)));

    if me.role in ('owner','superadmin') then
      select count(*) into v_rep from reports r
       where r.owner_id = me.owner_id and can_manage_member(r.author_id)
         and ((r.status = 'ouvert' and r.created_at > seen_at('report-item:' || r.id))
              or exists (select 1 from messages m where m.kind = 'report' and m.ref_id = r.id
                         and m.sender_id <> me.id and m.created_at > seen_at('report:' || r.id)));

      select count(*) into v_cars from vehicles v
       where v.owner_id = me.owner_id and can_see_vehicle(v.id)
         and v.created_by is distinct from me.id
         and v.created_at > greatest(seen_at('tab:voitures'), me.created_at);
    end if;

    if me.role = 'owner' then
      select count(*) into v_journal from audit_log a join profiles p on p.id = a.actor_id
       where a.owner_id = me.owner_id and p.role = 'superadmin'
         and a.created_at > greatest(seen_at('tab:journal'), me.created_at);
    end if;

    select count(*) into v_team from profiles p
     where p.owner_id = me.owner_id and p.id <> me.id and can_manage_member(p.id)
       and p.created_by is distinct from me.id
       and p.created_at > greatest(seen_at('tab:equipe'), me.created_at);

    select count(*) into v_dash from payments p
     where p.owner_id = me.owner_id and can_manage_member(p.driver_id)
       and p.created_by is distinct from me.id
       and p.created_at > greatest(seen_at('tab:tableau'), me.created_at);
  end if;

  return json_build_object(
    'versements', v_pay, 'depenses', v_exp, 'signalements', v_rep, 'valider', v_pay + v_exp + v_rep,
    'equipe', v_team, 'voitures', v_cars, 'tableau', v_dash, 'chat', v_chat, 'journal', v_journal,
    'd_depense', d_exp, 'd_incident', d_inc, 'd_doleance', d_dol, 'signaler', d_inc + d_dol);
end $$;

select 'Flotte : mise a jour 005 installee' as resultat;
