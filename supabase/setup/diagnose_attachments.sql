-- Paste into the project's SQL Editor as its database owner.
-- Read-only: no student data, file names, references, or secret values returned.
select to_regclass('public.request_attachments') as attachment_table,
       to_regclass('public.student_service_diagnostics') as diagnostics_table;

select n.nspname as schema_name, c.relname, c.relrowsecurity as rls_enabled
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where (n.nspname,c.relname) in (('public','request_attachments'),
  ('public','student_service_diagnostics'),('storage','objects'));

select id, public, file_size_limit, allowed_mime_types
from storage.buckets where id='request-attachments';
-- Expect public=false, 5242880, image/jpeg + image/png + application/pdf.

select schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check
from pg_policies where
 (schemaname='public' and tablename in ('request_attachments','student_service_diagnostics'))
 or (schemaname='storage' and tablename='objects');
-- Expect attachments_flow_read; diagnostics_admin_read; and the RESTRICTIVE
-- request_attachments_server_only policy for ALL operations to anon/authenticated,
-- using and with-check both excluding bucket_id='request-attachments'.

select p.proname, pg_get_function_identity_arguments(p.oid) as arguments,
       p.prosecdef as security_definer, p.proconfig,
       has_function_privilege('anon',p.oid,'EXECUTE') as anon_execute,
       has_function_privilege('authenticated',p.oid,'EXECUTE') as staff_execute,
       has_function_privilege('service_role',p.oid,'EXECUTE') as server_execute
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('attachment_student',
 'attachment_rate_limit','attachment_finalize','attachment_deleted',
 'attachment_cleanup_batch','attachment_staff_path','record_student_service_failure')
order by p.proname;
-- Seven rows after current migrations. Only attachment_staff_path is staff-callable;
-- the other six are server-only. The current attachment_student has nine arguments
-- including p_comment (migration 026); phase 5A originally had eight (022).

select table_name,grantee,privilege_type from information_schema.role_table_grants
where table_schema='public' and table_name in
 ('request_attachments','student_service_diagnostics')
 and grantee in ('anon','authenticated','service_role','PUBLIC');
-- Only authenticated SELECT, still restricted by the policies above.

select conname,pg_get_constraintdef(oid) as definition from pg_constraint
where conrelid=to_regclass('public.student_service_diagnostics')
 and conname='student_service_diagnostics_action_check';
-- After 034, this includes attachment_list and attachment_upload.

select jobname,schedule,active from cron.job where jobname in
 ('clearance-attachment-cleanup','student-service-diagnostics-retention');
select name, length(decrypted_secret)>0 as configured from vault.decrypted_secrets
where name in ('notification_project_url','notification_worker_secret');
-- Presence only. Do not print or share decrypted secret values.
