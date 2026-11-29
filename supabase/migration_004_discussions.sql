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
