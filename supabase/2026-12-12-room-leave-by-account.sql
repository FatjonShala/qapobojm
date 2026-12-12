-- room_leave: host is recognised by account (admin_id), not only by display name.
-- Fixes: after renaming your profile, "Leave event" did nothing and the event stayed in My Events.
-- Last member out => event is deleted (host, or a signed-in member of the room).
create or replace function public.room_leave(p_code text, p_name text)
returns text language plpgsql security definer set search_path to 'public' as $fn$
declare
  r public.rooms%rowtype;
  me text := trim(coalesce(p_name, ''));
  uid uuid := auth.uid();
  is_host boolean;
  is_linked boolean;
  host_name text;
  remaining jsonb;
  new_admin text;
  new_admin_id uuid;
begin
  select * into r from public.rooms where code = p_code for update;
  if not found then return 'gone'; end if;

  is_host := uid is not null and uid = r.admin_id;
  is_linked := uid is not null and exists (select 1 from public.room_members rm where rm.room_code = p_code and rm.user_id = uid);
  if not is_host and not public._may_act_as(p_code, me) then raise exception 'NOT_ALLOWED'; end if;
  host_name := public._clean_member(r.admin);

  -- remove my current name, and (if I am the host) the name I hosted under
  select coalesce(jsonb_agg(m), '[]'::jsonb) into remaining
  from jsonb_array_elements(coalesce(r.members, '[]'::jsonb)) m
  where public._clean_member(m #>> '{}') <> me
    and not (is_host and public._clean_member(m #>> '{}') = host_name);

  if uid is not null then
    delete from public.room_members where room_code = p_code and user_id = uid;
  end if;

  if jsonb_array_length(remaining) = jsonb_array_length(coalesce(r.members, '[]'::jsonb)) and not is_host then
    return 'not_member';
  end if;

  if jsonb_array_length(remaining) = 0 then
    if is_host or is_linked then
      delete from public.rooms where code = p_code;
      return 'deleted';
    end if;
    update public.rooms set members = '[]'::jsonb, rsvp = coalesce(rsvp, '{}'::jsonb) - me, votes = coalesce(votes, '{}'::jsonb) - me
    where code = p_code;
    return 'left';
  end if;

  if is_host or host_name = me then
    new_admin := public._clean_member(remaining->>0);
    select rm.user_id into new_admin_id
    from public.room_members rm join public.profiles p on p.id = rm.user_id
    where rm.room_code = p_code and p.name = new_admin limit 1;
    update public.rooms
      set members = remaining, admin = new_admin, admin_id = new_admin_id,
          rsvp = coalesce(rsvp, '{}'::jsonb) - me - host_name, votes = coalesce(votes, '{}'::jsonb) - me - host_name
    where code = p_code;
  else
    update public.rooms
      set members = remaining, rsvp = coalesce(rsvp, '{}'::jsonb) - me, votes = coalesce(votes, '{}'::jsonb) - me
    where code = p_code;
  end if;
  return 'left';
end;
$fn$;
