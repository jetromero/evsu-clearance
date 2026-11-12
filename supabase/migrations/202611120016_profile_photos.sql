-- Private staff photos and an account-wide, one-time optional setup prompt.
begin;

alter table public.profiles
  add column photo_path text,
  add column prompted_for_photo boolean not null default true;
-- Existing staff who finished setup should not receive a new onboarding prompt.
update public.profiles set prompted_for_photo = false where must_change_password;
alter table public.profiles alter column prompted_for_photo set default false;
alter table public.profiles add constraint own_photo_path check (
  photo_path is null or photo_path ~ ('^' || id::text || '/[0-9]+\.jpg$')
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('staff-photos', 'staff-photos', false, 307199, array['image/jpeg']);

-- Storage already enables RLS. No anonymous reads, including signed-URL creation.
-- Staff see their own photo; Admin/Registrar can see photos in staff-only views.
create policy staff_photos_read on storage.objects for select to authenticated
using (bucket_id = 'staff-photos' and clearance_private.actor_role() is not null
  and ((storage.foldername(name))[1] = (select auth.uid())::text
    or clearance_private.actor_role() in ('admin', 'registrar')));
create policy staff_photos_insert on storage.objects for insert to authenticated
with check (bucket_id = 'staff-photos' and clearance_private.actor_role() is not null
  and name ~ ('^' || (select auth.uid())::text || '/[0-9]+\.jpg$'));
-- Immutable filenames avoid stale avatar caches. Replacement uploads a new file.
create policy staff_photos_delete on storage.objects for delete to authenticated
using (bucket_id = 'staff-photos' and clearance_private.actor_role() is not null
  and ((storage.foldername(name))[1] = (select auth.uid())::text
    or clearance_private.actor_role() = 'admin'));

-- Claim atomically before display, so Skip, dismissal, app restarts and another
-- device cannot cause the prompt to repeat. No other profile column is writable.
create function public.claim_profile_photo_prompt()
returns boolean language plpgsql security definer set search_path = '' as $$
declare claimed uuid;
begin
  if clearance_private.actor_role() is null then
    raise exception 'An active staff account with completed password setup is required.';
  end if;
  update public.profiles set prompted_for_photo = true
    where id = (select auth.uid()) and not prompted_for_photo and photo_path is null
    returning id into claimed;
  return claimed is not null;
end;
$$;

create function public.set_own_profile_photo(p_path text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if clearance_private.actor_role() is null then
    raise exception 'An active staff account with completed password setup is required.';
  end if;
  if p_path is null or p_path !~ ('^' || (select auth.uid())::text || '/[0-9]+\.jpg$')
    or not exists (select 1 from storage.objects where bucket_id = 'staff-photos' and name = p_path) then
    raise exception 'Upload your own profile photo first.';
  end if;
  update public.profiles set photo_path = p_path, prompted_for_photo = true
    where id = (select auth.uid());
end;
$$;

-- Call after deleting through the Storage API. Match the old path so a
-- concurrent replacement cannot be accidentally cleared by an Admin removal.
create function public.clear_profile_photo(p_profile_id uuid, p_path text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if clearance_private.actor_role() is null or
    (p_profile_id is distinct from (select auth.uid()) and clearance_private.actor_role() <> 'admin') then
    raise exception 'You can remove only your own photo unless you are an Admin.';
  end if;
  update public.profiles set photo_path = null, prompted_for_photo = true
    where id = p_profile_id and photo_path = p_path;
end;
$$;

revoke all on function public.claim_profile_photo_prompt(),
  public.set_own_profile_photo(text), public.clear_profile_photo(uuid,text) from public, anon, authenticated;
grant execute on function public.claim_profile_photo_prompt(),
  public.set_own_profile_photo(text), public.clear_profile_photo(uuid,text) to authenticated;
-- The existing profiles RLS and column grants remain intact. Photo writes use
-- only the narrow RPCs above, never a broad own-profile UPDATE policy.
commit;
