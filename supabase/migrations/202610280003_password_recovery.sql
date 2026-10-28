-- Apply after 001 and 002. Email recovery sessions can read their own profile,
-- but cannot use staff/Registrar/Admin powers until a fresh password sign-in.
begin;

create function clearance_private.is_password_recovery_session()
returns boolean language sql stable set search_path = '' as $$
  select exists (
    select 1 from jsonb_array_elements(
      case when jsonb_typeof(auth.jwt()->'amr') = 'array'
        then auth.jwt()->'amr' else '[]'::jsonb end
    ) entry
    where entry->>'method' in ('recovery', 'invite')
      or entry #>> '{}' in ('recovery', 'invite')
  );
$$;
revoke all on function clearance_private.is_password_recovery_session() from public, anon;
grant execute on function clearance_private.is_password_recovery_session() to authenticated;

create or replace function clearance_private.actor_role()
returns text language sql stable security definer set search_path = '' as $$
  select role from public.profiles
  where id = (select auth.uid()) and is_active and not must_change_password
    and not clearance_private.is_password_recovery_session();
$$;

create or replace function clearance_private.can_read_request(p_request_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.clearance_requests r on r.id = p_request_id
    where p.id = (select auth.uid()) and p.is_active and not p.must_change_password
      and not clearance_private.is_password_recovery_session()
      and (
        p.role in ('registrar', 'admin') or (
          p.role = 'staff' and r.status = 'in_progress' and exists (
            select 1 from public.clearance_approvals a
            where a.request_id = r.id and a.step_order = r.current_step_order
              and a.status = 'pending' and a.position_id = p.position_id
              and (not a.is_department_scoped or p.department_id = r.department_id)
          )
        )
      )
  );
$$;
commit;
