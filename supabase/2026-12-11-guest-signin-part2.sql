-- Part 2 (apply ONLY after the new app is live and "Allow anonymous sign-ins" is on):
-- private and friends-only events are no longer readable by everyone.
create or replace function public._can_see_room(p_code text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from rooms r where r.code = p_code and (
      r.visibility = 'public'
      or (auth.uid() is not null and (r.admin_id = auth.uid()
          or exists (select 1 from room_members m where m.room_code = r.code and m.user_id = auth.uid())
          or (r.visibility = 'friends' and exists (
                select 1 from friendships f where f.status = 'accepted'
                  and ((f.requester_id = auth.uid() and f.addressee_id = r.admin_id)
                    or (f.addressee_id = auth.uid() and f.requester_id = r.admin_id))))))))
$$;
grant execute on function public._can_see_room(text) to anon, authenticated;

drop policy if exists "Enable read access for all users" on public.rooms;
create policy "Read public, own, joined and friends' events" on public.rooms for select to public
  using (public._can_see_room(code));

drop policy if exists "Room members are viewable by everyone" on public.room_members;
create policy "Members visible to people in the event" on public.room_members for select to public
  using (user_id = auth.uid() or public._can_see_room(room_code));

drop policy if exists "View join requests" on public.join_requests;
create policy "View own requests or as host" on public.join_requests for select to public
  using ((auth.uid() is not null and user_id = auth.uid())
    or exists (select 1 from rooms r where r.code = join_requests.room_code and r.admin_id = auth.uid()));

-- joining (membership row) is checked without being blocked by the read rules above
create or replace function public._may_join_room(p_code text, p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from rooms r where r.code = p_code
    and (r.admin_id = auth.uid() or public._is_room_member(r.members, r.admin, p_name)))
$$;
grant execute on function public._may_join_room(text, text) to authenticated;
drop policy if exists "Authenticated users can join" on public.room_members;
create policy "Authenticated users can join" on public.room_members for insert to authenticated
  with check (
    user_id = auth.uid()
    and user_name = (select p.name from public.profiles p where p.id = auth.uid())
    and public._may_join_room(room_code, user_name));

-- names without an account (old-style guests) can no longer be used to chat/vote/RSVP
create or replace function public._may_act_as(p_code text, p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from public.rooms r where r.code = p_code and r.admin_id is not null
                 and public._clean_member(r.admin) = trim(p_name))
      then exists (select 1 from public.rooms r where r.code = p_code and r.admin_id = auth.uid())
    else auth.uid() is not null and exists (
           select 1 from public.room_members rm join public.profiles p on p.id = rm.user_id
           where rm.room_code = p_code and p.name = trim(p_name) and rm.user_id = auth.uid())
  end
$$;
