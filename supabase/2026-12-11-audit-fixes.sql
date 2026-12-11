-- QaPoBojm: fixes from the security audit (2026-12-11). Project tdgwfzisedycdgjbutjq only.

-- 1) Nobody can create an event that shows someone else as host.
drop policy if exists "Enable insert for authenticated users only" on public.rooms;
create policy "Create own events" on public.rooms for insert to authenticated
  with check (admin_id = auth.uid());

-- 2) Event guard: chat/votes/RSVP only change through the safe functions; host can't be swapped by hand;
--    max 10 new events or offers per account per 24h.
-- SECURITY INVOKER on purpose: current_user must be the caller's role (anon/authenticated).
create or replace function public.rooms_guard()
returns trigger language plpgsql security invoker set search_path = public as $$
begin
  if current_user in ('anon', 'authenticated') then
    if tg_op = 'INSERT' then
      if (select count(*) from rooms r where r.admin_id = auth.uid() and r.created_at > now() - interval '24 hours') >= 10 then
        raise exception 'RATE_LIMIT';
      end if;
      new.messages := '[]'::jsonb; new.votes := '{}'::jsonb; new.rsvp := '{}'::jsonb;
      new.created_at := now();
    else
      if new.messages is distinct from old.messages or new.votes is distinct from old.votes
         or new.rsvp is distinct from old.rsvp or new.admin_id is distinct from old.admin_id
         or new.code is distinct from old.code or new.created_at is distinct from old.created_at then
        raise exception 'NOT_ALLOWED';
      end if;
    end if;
  end if;
  return new;
end $$;
revoke all on function public.rooms_guard() from public, anon, authenticated;
drop trigger if exists trg_rooms_guard on public.rooms;
create trigger trg_rooms_guard before insert or update on public.rooms
  for each row execute function public.rooms_guard();

-- 3) Size limits so nobody can fill the database with huge texts.
alter table public.profiles add constraint profiles_name_len check (char_length(name) <= 50);
alter table public.rooms add constraint rooms_text_len check (
  char_length(coalesce(name, '')) <= 100 and char_length(coalesce(description, '')) <= 2000
  and char_length(coalesce(location, '')) <= 300 and char_length(coalesce(destination, '')) <= 300
  and char_length(coalesce(city, '')) <= 100 and char_length(coalesce(category, '')) <= 30
  and jsonb_array_length(coalesce(options, '[]'::jsonb)) <= 30
  and jsonb_array_length(coalesce(members, '[]'::jsonb)) <= 500);
alter table public.direct_messages add constraint direct_messages_text_len check (char_length(text) between 1 and 2000);
alter table public.join_requests add constraint join_requests_name_len check (char_length(user_name) between 1 and 40);

-- 4) Join requests: only for yourself, and at most 30 waiting per event.
drop policy if exists "Create join request" on public.join_requests;
create policy "Create join request" on public.join_requests for insert to public
  with check (status = 'pending' and (user_id is null or user_id = auth.uid()));
create or replace function public.join_requests_limit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from join_requests j where j.room_code = new.room_code and j.status = 'pending') >= 30 then
    raise exception 'RATE_LIMIT';
  end if;
  return new;
end $$;
revoke all on function public.join_requests_limit() from public, anon, authenticated;
drop trigger if exists trg_join_requests_limit on public.join_requests;
create trigger trg_join_requests_limit before insert on public.join_requests
  for each row execute function public.join_requests_limit();

-- 5) Membership rows only for events you host or were added to, under your own name.
grant execute on function public._is_room_member(jsonb, text, text) to authenticated;
grant execute on function public._clean_member(text) to authenticated;
drop policy if exists "Authenticated users can join" on public.room_members;
create policy "Authenticated users can join" on public.room_members for insert to authenticated
  with check (
    user_id = auth.uid()
    and user_name = (select p.name from public.profiles p where p.id = auth.uid())
    and exists (select 1 from public.rooms r where r.code = room_members.room_code
                and (r.admin_id = auth.uid() or public._is_room_member(r.members, r.admin, room_members.user_name)))
  );

-- 6) Emails only for accepted friends (a pending request no longer reveals it).
create or replace function public.get_profile_emails(p_ids uuid[])
returns table(id uuid, email text) language sql stable security definer set search_path = public as $$
  select p.id, p.email from public.profiles p
  where p.id = any(p_ids) and auth.uid() is not null
    and (p.id = auth.uid() or exists (
      select 1 from public.friendships f
      where f.status = 'accepted'
        and ((f.requester_id = auth.uid() and f.addressee_id = p.id)
          or (f.addressee_id = auth.uid() and f.requester_id = p.id))));
$$;

-- 7) A guest can't use the host's name to act in the event.
create or replace function public._may_act_as(p_code text, p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from public.rooms r where r.code = p_code and r.admin_id is not null
                 and public._clean_member(r.admin) = trim(p_name))
      then exists (select 1 from public.rooms r where r.code = p_code and r.admin_id = auth.uid())
    when exists (select 1 from public.room_members rm join public.profiles p on p.id = rm.user_id
                 where rm.room_code = p_code and p.name = trim(p_name))
      then auth.uid() is not null and exists (
             select 1 from public.room_members rm join public.profiles p on p.id = rm.user_id
             where rm.room_code = p_code and p.name = trim(p_name) and rm.user_id = auth.uid())
    else true
  end
$$;
