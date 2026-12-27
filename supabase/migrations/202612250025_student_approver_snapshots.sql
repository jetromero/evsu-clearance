-- Apply once after 024. Privacy is enforced before data leaves the database.
begin;
insert into public.app_settings(key,value) values('show_approver_names_to_students','true') on conflict(key) do nothing;
alter table public.app_settings add constraint student_approver_visibility_boolean check(
 key<>'show_approver_names_to_students' or jsonb_typeof(value)='boolean');
alter function public.student_lookup_reference(text,text,text) set schema clearance_private;
alter function clearance_private.student_lookup_reference(text,text,text) rename to lookup_before_approver_names;
revoke all on function clearance_private.lookup_before_approver_names(text,text,text) from public,anon,authenticated,service_role;
create function public.student_lookup_reference(p_reference text,p_ip_hash text,p_device_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; requests jsonb; visible boolean;
begin
 result:=clearance_private.lookup_before_approver_names(p_reference,p_ip_hash,p_device_hash);
 select (value::text)::boolean into visible from public.app_settings where key='show_approver_names_to_students';
 select coalesce(jsonb_agg(r || jsonb_build_object('show_approver_names_to_students',coalesce(visible,true),
  'steps',(select coalesce(jsonb_agg(s || case when coalesce(visible,true) then jsonb_build_object(
    'approver_name',a.approver_name,'approver_position',a.approver_position,
    'acted_for_name',a.acted_for_name,'acted_for_position',a.acted_for_position) else '{}'::jsonb end
    order by (s->>'step_order')::integer),'[]'::jsonb)
    from jsonb_array_elements(r->'steps') s left join public.clearance_approvals a
    on a.request_id=(r->>'request_id')::uuid and a.step_order=(s->>'step_order')::integer))), '[]'::jsonb)
 into requests from jsonb_array_elements(result->'requests') r;
 return result || jsonb_build_object('requests',requests);
end;
$$;
revoke all on function public.student_lookup_reference(text,text,text) from public,anon,authenticated;
grant execute on function public.student_lookup_reference(text,text,text) to service_role;
notify pgrst,'reload schema';
commit;
