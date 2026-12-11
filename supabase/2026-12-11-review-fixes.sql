-- QaPoBojm: database fixes from the full app review (2026-12-11)
-- Project tdgwfzisedycdgjbutjq only. Run as one transaction.
begin;

-- 1) Friendships: nobody can make themselves "friends" without the other person accepting.
drop policy if exists "Send friend requests" on public.friendships;
create policy "Send friend requests" on public.friendships for insert to authenticated
  with check (auth.uid() = requester_id and status = 'pending' and requester_id <> addressee_id);

drop policy if exists "Update own friendships" on public.friendships;
create policy "Addressee answers friend requests" on public.friendships for update to authenticated
  using (auth.uid() = addressee_id)
  with check (auth.uid() = addressee_id and status in ('accepted', 'declined'));

-- one friendship per pair, whichever direction it was sent
create unique index if not exists friendships_one_per_pair
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));

-- 2) Notifications: no spoofed sender names, invites only between friends, no spam to strangers.
drop policy if exists "Insert invites and friend requests" on public.notifications;
create policy "Insert invites and friend requests" on public.notifications for insert to authenticated
  with check (
    sender_name = (select p.name from public.profiles p where p.id = auth.uid())
    and recipient_id <> auth.uid()
    and (
      (type = 'friend_request' and exists (
        select 1 from public.friendships f
        where f.requester_id = auth.uid() and f.addressee_id = recipient_id and f.status = 'pending'))
      or
      (type = 'room_invite'
        and exists (
          select 1 from public.friendships f
          where f.status = 'accepted'
            and ((f.requester_id = auth.uid() and f.addressee_id = recipient_id)
              or (f.addressee_id = auth.uid() and f.requester_id = recipient_id)))
        and exists (
          select 1 from public.room_members m
          where m.room_code = payload->>'room_code' and m.user_id = auth.uid()))
    )
  );

-- 3) Join requests: only the host decides; a requester can only re-send (back to pending) or cancel.
drop policy if exists "Update join request - pending or host" on public.join_requests;
create policy "Update join request - host or re-request" on public.join_requests for update to public
  using (true)
  with check (
    status = 'pending'
    or exists (select 1 from public.rooms r where r.code = join_requests.room_code and r.admin_id = auth.uid())
  );

create or replace function public.join_requests_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare is_host boolean;
begin
  select exists (select 1 from rooms r where r.code = old.room_code and r.admin_id = auth.uid()) into is_host;
  -- nobody may move a request to another room or change who it is for
  if new.room_code is distinct from old.room_code or new.user_name is distinct from old.user_name then
    raise exception 'NOT_ALLOWED';
  end if;
  if not is_host then
    -- requester (or anyone else): may only set it back to pending, and may not change the account
    if new.status <> 'pending' or new.user_id is distinct from old.user_id then
      raise exception 'NOT_ALLOWED';
    end if;
    -- an approved request stays approved
    if old.status = 'approved' then
      raise exception 'NOT_ALLOWED';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists trg_join_requests_guard on public.join_requests;
create trigger trg_join_requests_guard before update on public.join_requests
  for each row execute function public.join_requests_guard();

drop policy if exists "Cancel own join request" on public.join_requests;
create policy "Cancel own join request" on public.join_requests for delete to authenticated
  using (user_id = auth.uid() and status = 'pending');

-- 4) Delete my account: removes everything server-side, including the login itself.
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_AUTHENTICATED'; end if;
  delete from rooms where admin_id = uid;                 -- your events (cascades members, requests, stories)
  delete from join_requests where user_id = uid;
  delete from notification_prefs where user_id = uid;
  delete from profiles where id = uid;                    -- cascades friendships, DMs, memberships, locations, notifications, stories
  delete from auth.users where id = uid;                  -- the login itself
end $$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- own avatar file can be removed too
drop policy if exists "Delete own avatar" on storage.objects;
create policy "Delete own avatar" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and owner_id = (auth.uid())::text);

-- 5) Image links must point to our own storage (blocks script injection and tracking links).
alter table public.profiles add constraint profiles_avatar_url_storage
  check (avatar_url is null or avatar_url like 'https://tdgwfzisedycdgjbutjq.supabase.co/storage/v1/object/public/avatars/%');
alter table public.rooms add constraint rooms_cover_url_storage
  check (cover_url is null or cover_url like 'https://tdgwfzisedycdgjbutjq.supabase.co/storage/v1/object/public/event-covers/%');
alter table public.stories add constraint stories_image_url_storage
  check (image_url like 'https://tdgwfzisedycdgjbutjq.supabase.co/storage/v1/object/public/stories/%');

-- 6) Upload limits for the two buckets that had none.
update storage.buckets set file_size_limit = 5242880, allowed_mime_types = array['image/jpeg','image/png','image/webp']
  where id in ('avatars', 'event-covers');

commit;
