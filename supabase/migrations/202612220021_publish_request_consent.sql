-- Publish both immutable texts and the version pointer atomically.
begin;
create function public.publish_request_consent(
 p_version text, p_terms text, p_privacy text, p_expected_version text
) returns void language plpgsql security definer set search_path='' as $$
declare current_version text;
begin
 if clearance_private.actor_role() is distinct from 'admin' then
   raise exception 'An active Admin is required.';
 end if;
 select value #>> '{}' into current_version from public.app_settings
 where key='current_consent_version' for update;
 if current_version is distinct from p_expected_version then
   raise exception 'The published version changed. Reload before publishing.';
 end if;
 if p_version is null or length(btrim(p_version)) not between 1 and 50
   or nullif(btrim(p_terms),'') is null or nullif(btrim(p_privacy),'') is null then
   raise exception 'A new version and both texts are required.';
 end if;
 insert into public.app_settings(key,value) values ('consent_texts:'||btrim(p_version),
   jsonb_build_object('terms',btrim(p_terms),'privacy',btrim(p_privacy)));
 update public.app_settings set value=to_jsonb(btrim(p_version)) where key='current_consent_version';
end;
$$;
revoke all on function public.publish_request_consent(text,text,text,text) from public,anon;
grant execute on function public.publish_request_consent(text,text,text,text) to authenticated;
notify pgrst,'reload schema';
commit;
