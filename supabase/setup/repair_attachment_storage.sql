-- ONLY if diagnose_attachments.sql shows the bucket/policy is missing or wrong.
-- This does not replace migration 022 or its later workflow migrations.
-- No files are deleted, no public access is granted, and no tokens are changed.
begin;
do $$ begin
  if to_regclass('public.request_attachments') is null then
    raise exception 'Apply missing project migrations in order, starting with 022, instead.';
  end if;
end $$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('request-attachments','request-attachments',false,5242880,
 array['image/jpeg','image/png','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=5242880,
 allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists request_attachments_server_only on storage.objects;
create policy request_attachments_server_only on storage.objects as restrictive
 for all to anon,authenticated
 using (bucket_id <> 'request-attachments')
 with check (bucket_id <> 'request-attachments');
commit;
