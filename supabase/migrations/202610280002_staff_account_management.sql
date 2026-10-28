-- Run AFTER 202610280001_clearance_schema.sql (do not rerun the first migration).
begin;

-- Active status now changes through the Admin Edge Function, which also updates
-- the Supabase Auth sign-in ban. Keep the other permitted Admin profile edits.
revoke update (is_active) on public.profiles from authenticated;

commit;
