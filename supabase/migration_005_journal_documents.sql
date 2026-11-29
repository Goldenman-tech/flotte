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
