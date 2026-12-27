-- Paste into the TEST project's SQL Editor. Read-only; no student/photo data.
-- Manually applied projects may not have CLI migration history. Check objects
-- below even when this is null; do not rerun an already-applied migration.
select to_regclass('supabase_migrations.schema_migrations') as migration_history;

select column_name, data_type from information_schema.columns
where table_schema = 'public' and table_name = 'profiles'
and column_name in ('photo_path','prompted_for_photo');

select id, public, file_size_limit, allowed_mime_types
from storage.buckets where id = 'staff-photos';
-- Expected: public=false, limit=307199, allowed types={image/jpeg}.

select policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname = 'storage' and tablename = 'objects'
and (policyname like 'staff_photos_%' or
     coalesce(qual,'') like '%staff-photos%' or
     coalesce(with_check,'') like '%staff-photos%') order by policyname;
-- Expect 3 permissive policies (read/insert/delete) from 016 and 4 restrictive
-- guards (anon/authenticated/no_update/delete) from 030. Never add public access.

select routine_name from information_schema.routines
where routine_schema = 'public' and routine_name in
('set_own_profile_photo','clear_profile_photo','claim_profile_photo_prompt',
 'record_staff_photo_failure');

select tablename, rowsecurity from pg_tables where schemaname = 'public'
and tablename in ('profiles','staff_photo_diagnostics');

select policyname, roles, qual from pg_policies where schemaname = 'public'
and tablename = 'staff_photo_diagnostics';
