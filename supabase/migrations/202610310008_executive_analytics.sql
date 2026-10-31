-- Read-only aggregates. Invoker views preserve the existing table RLS.
-- The explicit role predicate also prevents signatories seeing partial totals.
begin;

create view public.analytics_terms
with (security_invoker = true, security_barrier = true) as
select t.id as academic_term_id, t.name as term_name, t.starts_on,
  count(r.id) filter (where r.undergraduate_category = 'shiftee') as shiftees,
  count(r.id) filter (where r.undergraduate_category = 'transferee') as transferees
from public.academic_terms t
left join public.clearance_requests r on r.academic_term_id = t.id
  and r.undergraduate_category in ('shiftee', 'transferee')
where (select clearance_private.actor_role()) in ('admin', 'registrar')
group by t.id, t.name, t.starts_on;

create view public.analytics_program_counts
with (security_invoker = true, security_barrier = true) as
select r.academic_term_id, p.id as program_id, p.code as program_code,
  p.name as program_name,
  count(*) filter (where r.undergraduate_category = 'shiftee') as shiftees,
  count(*) filter (where r.undergraduate_category = 'transferee') as transferees
from public.clearance_requests r
join public.programs p on p.id = r.program_id
where r.undergraduate_category in ('shiftee', 'transferee')
  and (select clearance_private.actor_role()) in ('admin', 'registrar')
group by r.academic_term_id, p.id, p.code, p.name;

create view public.analytics_reasons
with (security_invoker = true, security_barrier = true) as
select r.academic_term_id, reason.id as reason_id, reason.label as reason_label,
  count(*) as request_count
from public.clearance_requests r
join public.exit_survey_responses s on s.request_id = r.id
join public.reasons reason on reason.id = s.reason_id
where r.undergraduate_category in ('shiftee', 'transferee')
  and (select clearance_private.actor_role()) in ('admin', 'registrar')
group by r.academic_term_id, reason.id, reason.label;

create view public.analytics_destinations
with (security_invoker = true, security_barrier = true) as
select r.academic_term_id, source.id as source_program_id,
  source.code as source_code, source.name as source_name,
  destination.id as destination_program_id, destination.code as destination_code,
  destination.name as destination_name, d.name as destination_department,
  count(*) as request_count
from public.clearance_requests r
join public.exit_survey_responses s on s.request_id = r.id
join public.programs source on source.id = r.program_id
join public.programs destination on destination.id = s.destination_program_id
join public.departments d on d.id = destination.department_id
where r.undergraduate_category = 'shiftee'
  and (select clearance_private.actor_role()) in ('admin', 'registrar')
group by r.academic_term_id, source.id, source.code, source.name,
  destination.id, destination.code, destination.name, d.name;

revoke all on public.analytics_terms, public.analytics_program_counts,
  public.analytics_reasons, public.analytics_destinations
  from public, anon, authenticated;
grant select on public.analytics_terms, public.analytics_program_counts,
  public.analytics_reasons, public.analytics_destinations to authenticated;

-- No student identifiers or free-text survey answers are exposed by these views.
-- All statuses count; resubmission updates the same request rather than adding one.
commit;
