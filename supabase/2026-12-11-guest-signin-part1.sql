-- Part 1 (safe to apply any time): guest accounts can't do account-only things; event lookup by code.
create or replace function public.is_permanent_user()
returns boolean language sql stable set search_path = public as $$
  select auth.uid() is not null and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
$$;
grant execute on function public.is_permanent_user() to anon, authenticated;

-- guest accounts have no email
alter table public.profiles alter column email drop not null;

-- Guests (anonymous accounts) can join and take part in events, but not create events/offers,
-- add friends, send DMs, share location, post stories or change notification settings.
do $$
declare t text;
begin
  foreach t in array array['rooms','friendships','direct_messages','user_locations','stories','story_reports','notifications','notification_prefs'] loop
    execute format('drop policy if exists "Accounts only (no guests)" on public.%I', t);
    execute format('create policy "Accounts only (no guests)" on public.%I as restrictive for insert to authenticated with check (public.is_permanent_user())', t);
  end loop;
end $$;

-- Find an event by its code: members/host/public get the full event; others get a preview
-- (no chat, votes, RSVPs, options, exact place) — enough to ask to join.
create or replace function public.get_room_by_code(p_code text)
returns setof public.rooms language plpgsql stable security definer set search_path = public as $$
declare r public.rooms%rowtype; uid uuid := auth.uid(); allowed boolean;
begin
  select * into r from rooms where code = upper(trim(p_code));
  if not found then return; end if;
  allowed := r.visibility = 'public'
    or (uid is not null and (r.admin_id = uid
        or exists (select 1 from room_members m where m.room_code = r.code and m.user_id = uid)
        or (r.visibility = 'friends' and exists (
              select 1 from friendships f where f.status = 'accepted'
                and ((f.requester_id = uid and f.addressee_id = r.admin_id) or (f.addressee_id = uid and f.requester_id = r.admin_id))))));
  if not allowed then
    r.messages := null; r.votes := null; r.rsvp := null; r.options := null;
    r.location := null; r.destination := null; r.lat := null; r.lng := null; r.description := null;
  end if;
  return next r;
end $$;
revoke all on function public.get_room_by_code(text) from public;
grant execute on function public.get_room_by_code(text) to anon, authenticated;

-- email search only for real accounts
create or replace function public.find_profile_by_email(p_email text)
returns table(id uuid, name text, avatar_url text) language sql stable security definer set search_path = public as $$
  select p.id, p.name, p.avatar_url from public.profiles p
  where public.is_permanent_user() and lower(p.email) = lower(trim(p_email))
  limit 1;
$$;
