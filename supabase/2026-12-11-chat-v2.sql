-- QaPoBojm chat v2 (Instagram-style DMs + group chat actions). Project tdgwfzisedycdgjbutjq only.

-- ===== Direct messages: kinds, replies, photos, shared events, unsend =====
alter table public.direct_messages alter column text set default '';
alter table public.direct_messages drop constraint if exists direct_messages_text_len;
alter table public.direct_messages
  add column if not exists kind text not null default 'text',
  add column if not exists reply_to uuid references public.direct_messages(id) on delete set null,
  add column if not exists image_path text,
  add column if not exists payload jsonb,
  add column if not exists deleted_at timestamptz;
alter table public.direct_messages add constraint direct_messages_kind check (kind in ('text', 'photo', 'event'));
alter table public.direct_messages add constraint direct_messages_content check (
  char_length(text) <= 2000
  and (deleted_at is not null or kind <> 'text' or char_length(btrim(text)) >= 1)
  and (kind <> 'photo' or deleted_at is not null or image_path like (sender_id::text || '/%'))
  and (payload is null or pg_column_size(payload) < 2000));
create index if not exists direct_messages_pair_idx on public.direct_messages (sender_id, recipient_id, created_at desc);
create index if not exists direct_messages_inbox_idx on public.direct_messages (recipient_id, is_read);

-- ===== Blocks, reports, per-chat settings, reactions =====
create table if not exists public.blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id));
alter table public.blocks enable row level security;
create policy "See own blocks" on public.blocks for select to authenticated using (blocker_id = auth.uid());
create policy "Block someone" on public.blocks for insert to authenticated with check (blocker_id = auth.uid() and public.is_permanent_user());
create policy "Unblock" on public.blocks for delete to authenticated using (blocker_id = auth.uid());

create table if not exists public.user_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reported_id uuid not null references public.profiles(id) on delete cascade,
  reason text check (char_length(reason) <= 300),
  created_at timestamptz not null default now());
alter table public.user_reports enable row level security;
create policy "Report someone" on public.user_reports for insert to authenticated
  with check (reporter_id = auth.uid() and public.is_permanent_user() and reported_id <> auth.uid());

create table if not exists public.chat_settings (
  user_id uuid not null references public.profiles(id) on delete cascade,
  peer_id uuid not null references public.profiles(id) on delete cascade,
  muted boolean not null default false,
  hidden_before timestamptz,
  accepted boolean not null default false,
  declined boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (user_id, peer_id));
alter table public.chat_settings enable row level security;
create policy "Own chat settings" on public.chat_settings for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and public.is_permanent_user());

create table if not exists public.dm_reactions (
  message_id uuid not null references public.direct_messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null check (char_length(emoji) between 1 and 8),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id));
alter table public.dm_reactions enable row level security;
create or replace function public._is_dm_party(p_message uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from direct_messages m where m.id = p_message and (m.sender_id = auth.uid() or m.recipient_id = auth.uid()))
$$;
grant execute on function public._is_dm_party(uuid) to authenticated;
create policy "See reactions in my chats" on public.dm_reactions for select to authenticated using (public._is_dm_party(message_id));
create policy "React in my chats" on public.dm_reactions for insert to authenticated with check (user_id = auth.uid() and public._is_dm_party(message_id));
create policy "Change my reaction" on public.dm_reactions for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and public._is_dm_party(message_id));
create policy "Remove my reaction" on public.dm_reactions for delete to authenticated using (user_id = auth.uid());

-- ===== Who may message whom (friends, or a message request) =====
create or replace function public._is_blocked_between(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from blocks where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a))
$$;
grant execute on function public._is_blocked_between(uuid, uuid) to authenticated;

create or replace function public._are_friends(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from friendships f where f.status = 'accepted'
    and ((f.requester_id = a and f.addressee_id = b) or (f.requester_id = b and f.addressee_id = a)))
$$;
grant execute on function public._are_friends(uuid, uuid) to authenticated;

create or replace function public._may_dm(p_peer uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and p_peer <> auth.uid()
    and exists (select 1 from auth.users u where u.id = p_peer and not coalesce(u.is_anonymous, false))
    and not public._is_blocked_between(auth.uid(), p_peer)
    and (
      public._are_friends(auth.uid(), p_peer)
      or exists (select 1 from direct_messages m where m.sender_id = p_peer and m.recipient_id = auth.uid())
      or exists (select 1 from chat_settings c where c.user_id = p_peer and c.peer_id = auth.uid() and c.accepted)
      or (not exists (select 1 from chat_settings c where c.user_id = p_peer and c.peer_id = auth.uid() and c.declined)
          and (select count(*) from direct_messages m where m.sender_id = auth.uid() and m.recipient_id = p_peer) < 3)
    )
$$;
grant execute on function public._may_dm(uuid) to authenticated;

drop policy if exists "Send DMs to friends only" on public.direct_messages;
create policy "Send DMs to friends or as a request" on public.direct_messages for insert to authenticated
  with check (sender_id = auth.uid() and deleted_at is null and is_read = false and public._may_dm(recipient_id));

-- recipients could edit the text before; reading is now marked through dm_mark_read()
drop policy if exists "Mark own inbox as read" on public.direct_messages;

-- hide messages from blocked people
drop policy if exists "View own DMs" on public.direct_messages;
create policy "View own DMs" on public.direct_messages for select to authenticated
  using ((sender_id = auth.uid() or recipient_id = auth.uid())
    and not exists (select 1 from blocks b where b.blocker_id = auth.uid() and b.blocked_id in (direct_messages.sender_id, direct_messages.recipient_id)));

-- max 30 messages per minute per person
create or replace function public.dm_rate_limit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from direct_messages where sender_id = new.sender_id and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'RATE_LIMIT';
  end if;
  new.created_at := now();
  return new;
end $$;
revoke all on function public.dm_rate_limit() from public, anon, authenticated;
drop trigger if exists trg_dm_rate_limit on public.direct_messages;
create trigger trg_dm_rate_limit before insert on public.direct_messages for each row execute function public.dm_rate_limit();

create or replace function public.dm_mark_read(p_peer uuid)
returns void language sql security definer set search_path = public as $$
  update direct_messages set is_read = true
  where recipient_id = auth.uid() and sender_id = p_peer and not is_read;
$$;
create or replace function public.dm_unsend(p_message uuid)
returns text language plpgsql security definer set search_path = public as $$
declare path text;
begin
  update direct_messages set deleted_at = now(), text = '', payload = null
  where id = p_message and sender_id = auth.uid() and deleted_at is null
  returning image_path into path;
  if not found then raise exception 'NOT_ALLOWED'; end if;
  delete from dm_reactions where message_id = p_message;
  return path;  -- the app removes the photo file
end $$;
revoke all on function public.dm_mark_read(uuid), public.dm_unsend(uuid) from public, anon;
grant execute on function public.dm_mark_read(uuid), public.dm_unsend(uuid) to authenticated;

-- ===== Chat list in one call =====
create or replace function public.dm_conversations()
returns table(peer_id uuid, last_kind text, last_text text, last_deleted boolean, last_at timestamptz,
              last_from_me boolean, last_read boolean, unread int, muted boolean, is_request boolean)
language sql stable security definer set search_path = public as $$
  with me as (select auth.uid() as id),
  msgs as (
    select m.*, case when m.sender_id = (select id from me) then m.recipient_id else m.sender_id end as peer
    from direct_messages m where m.sender_id = (select id from me) or m.recipient_id = (select id from me)),
  vis as (
    select v.* from msgs v
    left join chat_settings cs on cs.user_id = (select id from me) and cs.peer_id = v.peer
    where (cs.hidden_before is null or v.created_at > cs.hidden_before)
      and not public._is_blocked_between((select id from me), v.peer)),
  last as (select distinct on (peer) * from vis order by peer, created_at desc)
  select l.peer, l.kind, left(l.text, 120), l.deleted_at is not null, l.created_at,
         l.sender_id = (select id from me), coalesce(l.is_read, false),
         (select count(*)::int from vis v where v.peer = l.peer and v.recipient_id = (select id from me) and not coalesce(v.is_read, false)),
         coalesce(cs.muted, false),
         (not public._are_friends((select id from me), l.peer)
           and not exists (select 1 from msgs x where x.peer = l.peer and x.sender_id = (select id from me))
           and not coalesce(cs.accepted, false))
  from last l
  left join chat_settings cs on cs.user_id = (select id from me) and cs.peer_id = l.peer
  where auth.uid() is not null
  order by l.created_at desc
  limit 200
$$;
revoke all on function public.dm_conversations() from public, anon;
grant execute on function public.dm_conversations() to authenticated;

-- ===== "Active 5m ago" =====
alter table public.profiles add column if not exists last_active_at timestamptz;
create or replace function public.touch_active()
returns void language sql security definer set search_path = public as $$
  update profiles set last_active_at = now()
  where id = auth.uid() and (last_active_at is null or last_active_at < now() - interval '60 seconds');
$$;
create or replace function public.get_last_active(p_peer uuid)
returns timestamptz language sql stable security definer set search_path = public as $$
  select p.last_active_at from profiles p
  where p.id = p_peer and auth.uid() is not null
    and not public._is_blocked_between(auth.uid(), p_peer)
    and (public._are_friends(auth.uid(), p_peer)
      or exists (select 1 from direct_messages m where m.sender_id = p_peer and m.recipient_id = auth.uid()))
$$;
revoke all on function public.touch_active(), public.get_last_active(uuid) from public, anon;
grant execute on function public.touch_active(), public.get_last_active(uuid) to authenticated;

-- ===== Private photo bucket for DMs =====
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('dm-photos', 'dm-photos', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
create policy "DM photos upload own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'dm-photos' and (storage.foldername(name))[1] = (auth.uid())::text and public.is_permanent_user());
create policy "DM photos visible to the two people" on storage.objects for select to authenticated
  using (bucket_id = 'dm-photos' and exists (
    select 1 from public.direct_messages m where m.image_path = storage.objects.name and m.deleted_at is null
      and (m.sender_id = auth.uid() or m.recipient_id = auth.uid())));
create policy "DM photos delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'dm-photos' and (storage.foldername(name))[1] = (auth.uid())::text);

-- live updates for reactions
alter publication supabase_realtime add table public.dm_reactions;

-- ===== Event group chat: ids, replies, reactions, unsend =====
drop function if exists public.room_send_message(text, text, text);
create or replace function public.room_send_message(p_code text, p_sender text, p_text text, p_reply_to text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.rooms%rowtype; t text := trim(coalesce(p_text, '')); msgs jsonb; total int; reply jsonb := null; q jsonb;
begin
  if t = '' then raise exception 'EMPTY_MESSAGE'; end if;
  t := left(t, 1000);
  select * into r from public.rooms where code = p_code for update;
  if not found then raise exception 'ROOM_NOT_FOUND'; end if;
  if not public._is_room_member(r.members, r.admin, p_sender) then raise exception 'NOT_A_MEMBER'; end if;
  if not public._may_act_as(p_code, p_sender) then raise exception 'NOT_ALLOWED'; end if;
  if p_reply_to is not null then
    select e into q from jsonb_array_elements(coalesce(r.messages, '[]'::jsonb)) e where e->>'id' = p_reply_to limit 1;
    if q is not null then reply := jsonb_build_object('id', q->>'id', 'sender', q->>'sender', 'text', left(coalesce(q->>'text', ''), 120)); end if;
  end if;
  msgs := coalesce(r.messages, '[]'::jsonb) || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
            'id', gen_random_uuid()::text, 'sender', trim(p_sender), 'text', t, 'time', to_jsonb(now()), 'reply_to', reply)));
  total := jsonb_array_length(msgs);
  if total > 500 then
    select jsonb_agg(e order by i) into msgs from jsonb_array_elements(msgs) with ordinality x(e, i) where i > total - 500;
  end if;
  update public.rooms set messages = msgs where code = p_code;
  return msgs;
end $$;

create or replace function public.room_react(p_code text, p_name text, p_msg_id text, p_emoji text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.rooms%rowtype; msgs jsonb; me text := trim(coalesce(p_name, ''));
begin
  if p_emoji is not null and char_length(p_emoji) > 8 then raise exception 'INVALID_OPTION'; end if;
  select * into r from public.rooms where code = p_code for update;
  if not found then raise exception 'ROOM_NOT_FOUND'; end if;
  if not public._is_room_member(r.members, r.admin, me) then raise exception 'NOT_A_MEMBER'; end if;
  if not public._may_act_as(p_code, me) then raise exception 'NOT_ALLOWED'; end if;
  select coalesce(jsonb_agg(case when e->>'id' = p_msg_id then
      case when p_emoji is null or (e->'reactions'->>me) = p_emoji
           then jsonb_set(e, '{reactions}', coalesce(e->'reactions', '{}'::jsonb) - me)
           else jsonb_set(e, '{reactions}', coalesce(e->'reactions', '{}'::jsonb) || jsonb_build_object(me, p_emoji)) end
      else e end order by i), '[]'::jsonb)
    into msgs from jsonb_array_elements(coalesce(r.messages, '[]'::jsonb)) with ordinality x(e, i);
  update public.rooms set messages = msgs where code = p_code;
  return msgs;
end $$;

create or replace function public.room_unsend(p_code text, p_name text, p_msg_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.rooms%rowtype; msgs jsonb; me text := trim(coalesce(p_name, ''));
begin
  select * into r from public.rooms where code = p_code for update;
  if not found then raise exception 'ROOM_NOT_FOUND'; end if;
  if not public._may_act_as(p_code, me) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from jsonb_array_elements(coalesce(r.messages, '[]'::jsonb)) e where e->>'id' = p_msg_id and e->>'sender' = me) then
    raise exception 'NOT_ALLOWED';
  end if;
  select jsonb_agg(case when e->>'id' = p_msg_id
      then (e - 'reactions' - 'reply_to') || jsonb_build_object('text', '', 'deleted', true) else e end order by i)
    into msgs from jsonb_array_elements(r.messages) with ordinality x(e, i);
  update public.rooms set messages = msgs where code = p_code;
  return msgs;
end $$;
grant execute on function public.room_send_message(text, text, text, text), public.room_react(text, text, text, text), public.room_unsend(text, text, text) to anon, authenticated;
