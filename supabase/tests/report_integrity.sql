-- Run as a privileged SQL user against a disposable Supabase DB after 01..05.
-- The rollback removes all test accounts and civic records.
begin;

do $$
declare
  reporter_a uuid := gen_random_uuid();
  reporter_b uuid := gen_random_uuid();
  request_a uuid := gen_random_uuid();
  request_b uuid := gen_random_uuid();
  first_ticket jsonb;
  merged jsonb;
  retry jsonb;
  other_ticket jsonb;
begin
  if has_table_privilege('authenticated', 'public.tickets', 'UPDATE')
    or has_table_privilege('authenticated', 'public.tickets', 'INSERT')
    or has_table_privilege('authenticated', 'public.proofs', 'INSERT')
    or has_table_privilege('authenticated', 'public.bus_checkins', 'INSERT')
    or has_table_privilege('authenticated', 'public.schools', 'UPDATE')
    or has_table_privilege('authenticated', 'public.streetlights', 'UPDATE')
    or has_table_privilege('authenticated', 'public.report_receipts', 'SELECT')
  then
    raise exception 'Direct civic table privileges were not revoked';
  end if;

  insert into auth.users (id) values (reporter_a), (reporter_b);
  perform set_config('request.jwt.claim.sub', reporter_a::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', reporter_a)::text, true);
  first_ticket := public.submit_report('pothole', 3, -85, 0, 5, null, reporter_a, request_a);
  perform set_config('request.jwt.claim.sub', reporter_b::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', reporter_b)::text, true);
  merged := public.submit_report('pothole', 4, -85, 0, 5, null, reporter_b, request_b);
  retry := public.submit_report('pothole', 4, -85, 0, 5, null, reporter_b, request_b);
  if merged->>'id' is distinct from first_ticket->>'id'
     or retry->>'id' is distinct from first_ticket->>'id'
     or (retry->>'upvotes')::integer is distinct from (merged->>'upvotes')::integer
     or (merged->>'upvotes')::integer is distinct from (first_ticket->>'upvotes')::integer + 1 then
    raise exception 'Merged submission retry was not idempotent';
  end if;
  other_ticket := public.submit_report('streetlight', 2, -85, 0, 5, null, reporter_b, request_a);
  if other_ticket->>'id' is not distinct from first_ticket->>'id' then
    raise exception 'Submission IDs are not scoped to reporters';
  end if;
end
$$;

rollback;
