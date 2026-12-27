-- Read-only. Paste into Supabase SQL Editor. No policies/data are changed.
select 'programs_active' as item,count(*) from public.programs where is_active
union all select 'programs_with_active_department',count(*) from public.programs p
  join public.departments d on d.id=p.department_id where p.is_active and d.is_active
union all select 'open_terms',count(*) from public.academic_terms where accepts_requests
union all select 'active_documents',count(*) from public.document_types where is_active
union all select 'active_purposes',count(*) from public.clearance_purposes where is_active;

select tablename,policyname,roles,cmd,qual from pg_policies
where schemaname='public' and tablename in
  ('programs','departments','academic_terms','document_types','clearance_purposes','app_settings');
select name,has_table_privilege('anon','public.'||name,'SELECT') as anon_select
from unnest(array['programs','departments','academic_terms','document_types','clearance_purposes']) name;

-- Reproduce the public role, not SQL Editor's owner privileges.
begin;
set local role anon;
select count(*) as anonymous_selectable_programs from public.programs p
  join public.departments d on d.id=p.department_id where p.is_active and d.is_active;
select count(*) as anonymous_open_terms from public.academic_terms where accepts_requests;
select count(*) as anonymous_active_documents from public.document_types where is_active;
select count(*) as anonymous_active_purposes from public.clearance_purposes where is_active;
rollback;
