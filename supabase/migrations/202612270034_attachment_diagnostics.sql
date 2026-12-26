-- Apply after 033. Reuse its Admin-only, aggregated, 14-day diagnostics.
-- No attachment grants, reference authorization, or rate limits are changed.
begin;
alter table public.student_service_diagnostics
  drop constraint student_service_diagnostics_action_check;
alter table public.student_service_diagnostics
  add constraint student_service_diagnostics_action_check check(action in (
    'send','verify','submit','lookup','recover',
    'attachment_request','attachment_list','attachment_upload','attachment_remove',
    'attachment_view','attachment_staff_view','attachment_completed_comment',
    'attachment_completed_upload','attachment_completed_list','attachment_cleanup'
  ));
notify pgrst,'reload schema';
commit;
