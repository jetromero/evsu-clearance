-- Apply once after 027. Configuration history is separate from request history.
begin;
create table public.setup_audit_log (
 id uuid primary key default gen_random_uuid(), actor_id uuid references public.profiles(id),
 actor_name text, table_name text not null, operation text not null,
 before_value jsonb, after_value jsonb, created_at timestamptz not null default clock_timestamp()
);
alter table public.setup_audit_log enable row level security;
revoke all on public.setup_audit_log from public,anon,authenticated,service_role;
grant select on public.setup_audit_log to authenticated;
create policy setup_audit_admin on public.setup_audit_log for select to authenticated
 using(clearance_private.actor_role()='admin');
create function clearance_private.audit_setup_change() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' and to_jsonb(new)=to_jsonb(old) then return new; end if;
 insert into public.setup_audit_log(actor_id,actor_name,table_name,operation,before_value,after_value)
 values(auth.uid(),(select full_name from public.profiles where id=auth.uid()),tg_table_name,tg_op,
 case when tg_op<>'INSERT' then to_jsonb(old) end,case when tg_op<>'DELETE' then to_jsonb(new) end);
 if tg_op='DELETE' then return old; end if;
 return new;
end;
$$;
revoke all on function clearance_private.audit_setup_change() from public,anon,authenticated,service_role;
do $$ declare tab text; begin
 foreach tab in array array['positions','clearance_steps','delegations','document_types','clearance_purposes','hold_types','app_settings','profiles'] loop
 execute format('create trigger setup_change_audit after insert or update or delete on public.%I for each row execute function clearance_private.audit_setup_change()',tab);
 end loop;
end $$;
-- Domain list validation applies to all Admin writers, including SQL/RPC clients.
create function clearance_private.validate_domain_settings() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.key in ('allowed_student_email_domains','allowed_staff_email_domains') then
 if jsonb_typeof(new.value)<>'array' or jsonb_array_length(new.value)=0 then raise exception 'Enter at least one domain.'; end if;
 if exists(select 1 from jsonb_array_elements_text(new.value) d where d<>lower(btrim(d)) or d !~ '^[a-z0-9]([a-z0-9.-]*[a-z0-9])?\.[a-z]{2,}$') then raise exception 'Enter valid lowercase domains.'; end if;
 end if;
 return new;
end;
$$;
create trigger validate_domain_settings before insert or update on public.app_settings for each row execute function clearance_private.validate_domain_settings();
revoke all on function clearance_private.validate_domain_settings() from public,anon,authenticated,service_role;
insert into public.app_settings(key,value) values('allowed_staff_email_domains','["evsu.edu.ph","gmail.com"]') on conflict(key) do nothing;
create function public.save_setup_settings(p_values jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare item record;
begin
 if clearance_private.actor_role() is distinct from 'admin' then raise exception 'Admin required.'; end if;
 if jsonb_typeof(p_values)<>'object' then raise exception 'Invalid settings.'; end if;
 for item in select * from jsonb_each(p_values) loop
 if item.key not in ('approval_pin_required','approval_pin_grace_minutes','web_inactivity_minutes','show_approver_names_to_students','allow_self_delegation','allowed_student_email_domains','allowed_staff_email_domains','student_email_policy') then raise exception 'Invalid setting.'; end if;
 insert into public.app_settings(key,value) values(item.key,item.value) on conflict(key) do update set value=excluded.value;
 end loop;
end;
$$;
revoke all on function public.save_setup_settings(jsonb) from public,anon,authenticated,service_role;
grant execute on function public.save_setup_settings(jsonb) to authenticated;
create function clearance_private.staff_domain_guard() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 new.email:=lower(btrim(new.email));
 if not exists(select 1 from public.app_settings s,jsonb_array_elements_text(s.value) domain
 where s.key='allowed_staff_email_domains' and domain=split_part(new.email,'@',2)) then
 raise exception 'Staff email domain is not allowed.';
 end if;
 return new;
end;
$$;
create trigger staff_domain_guard before insert or update of email on public.profiles
 for each row execute function clearance_private.staff_domain_guard();
revoke all on function clearance_private.staff_domain_guard() from public,anon,authenticated,service_role;
-- New hold types are available to the configured positions without another hidden setup step.
create function clearance_private.new_hold_permissions() returns trigger
language plpgsql security definer set search_path='' as $$ begin
 insert into public.deficiency_type_positions(type,position_id) select new.code,id from public.positions;
 return new;
end; $$;
create trigger new_hold_permissions after insert on public.hold_types for each row execute function clearance_private.new_hold_permissions();
revoke all on function clearance_private.new_hold_permissions() from public,anon,authenticated,service_role;
notify pgrst,'reload schema';
commit;
