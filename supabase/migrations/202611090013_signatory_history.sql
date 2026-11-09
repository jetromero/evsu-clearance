-- Apply after 001-012. Read-only access to the signed-in signatory's own audit
-- decisions. Existing request RLS and all decision/workflow functions stay intact.
begin;

create index if not exists audit_signatory_history
  on public.audit_log(actor_id, occurred_at desc, id desc)
  where actor_role = 'staff' and action in ('approved', 'rejected');

create or replace function public.get_signatory_history(
  p_page integer default 0,
  p_search text default null,
  p_action text default null
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  search_text text := lower(btrim(coalesce(p_search, '')));
  today_start timestamptz := date_trunc('day', now() at time zone 'Asia/Manila')
    at time zone 'Asia/Manila';
  today_end timestamptz := (date_trunc('day', now() at time zone 'Asia/Manila')
    + interval '1 day') at time zone 'Asia/Manila';
  result jsonb;
begin
  if clearance_private.actor_role() is distinct from 'staff' then
    raise exception 'An active signatory account with a changed password is required.';
  end if;
  if p_page is null or p_page < 0 or p_page > 100000 then
    raise exception 'Choose a valid history page.';
  end if;
  if length(search_text) > 200 then
    raise exception 'Use up to 200 characters to search history.';
  end if;
  if p_action is not null and p_action not in ('approved', 'rejected') then
    raise exception 'Choose an approval or rejection filter.';
  end if;

  -- No actor ID is accepted from the caller. Decisions remain visible to their
  -- original author after reassignment, resubmission, or completion.
  with own_decisions as (
    select l.id, l.request_id, l.action, l.step_order, l.remarks, l.occurred_at,
      r.reference_code, r.student_name, r.student_id, r.student_type_code,
      r.undergraduate_category, pr.name as program, t.name as term,
      a.position_name
    from public.audit_log l
    join public.clearance_requests r on r.id = l.request_id
    join public.programs pr on pr.id = r.program_id
    join public.academic_terms t on t.id = r.academic_term_id
    left join public.clearance_approvals a
      on a.request_id = l.request_id and a.step_order = l.step_order
    where l.actor_id = actor and l.actor_role = 'staff'
      and l.action in ('approved', 'rejected') and l.step_order is not null
  ), filtered as (
    select * from own_decisions d
    where (p_action is null or d.action = p_action)
      and (search_text = '' or strpos(lower(concat_ws(' ', d.student_name,
        d.student_id, d.reference_code, d.program, d.position_name)), search_text) > 0)
  ), page as (
    select * from filtered order by occurred_at desc, id desc
    limit 25 offset (p_page::bigint * 25)
  )
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(to_jsonb(p) order by p.occurred_at desc, p.id desc)
      from page p), '[]'::jsonb),
    'total_count', (select count(*) from filtered),
    'done_today', (select count(*) from own_decisions
      where occurred_at >= today_start and occurred_at < today_end),
    'as_of', now()
  ) into result;
  return result;
end;
$$;

revoke all on function public.get_signatory_history(integer,text,text)
  from public, anon, authenticated;
grant execute on function public.get_signatory_history(integer,text,text) to authenticated;
comment on function public.get_signatory_history(integer,text,text) is
  'Own signatory audit decisions only; daily decision count uses Asia/Manila. No birthdates, contact details, device tokens, or other staff identities.';

commit;
