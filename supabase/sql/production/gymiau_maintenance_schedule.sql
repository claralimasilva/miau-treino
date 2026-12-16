-- Run only AFTER deploying gymiau-media-maintenance Edge Function
-- with verify_jwt=false (custom secret validated via service-role-only RPC).
-- Enable pg_cron and pg_net on the Supabase project first.
-- The secret remains inside the database; never log or export its value.
select cron.schedule('gymiau-media-maintenance-daily','17 6 * * *',
  $job$
  select net.http_post(
    url := 'https://gpdlrimrskohvgcanuod.supabase.co/functions/v1/gymiau-media-maintenance',
    headers := jsonb_build_object('Content-Type','application/json',
      'x-gymiau-maintenance',(select token from gymiau_private.maintenance_key)),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  );
  $job$);
