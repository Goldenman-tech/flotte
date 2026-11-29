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
