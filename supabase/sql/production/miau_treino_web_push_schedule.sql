-- Run only after deploying and testing the dedicated Edge Function.
-- Vault secret miau_treino_push_cron_secret must match MIAU_TREINO_PUSH_CRON_SECRET.
-- Never paste secret values into Git or print them in query results.
select cron.schedule('miau-treino-web-push-every-five-minutes', '*/5 * * * *',
  $job$
  select net.http_post(
    url := 'https://gpdlrimrskohvgcanuod.supabase.co/functions/v1/miau-treino-web-push',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-miau-treino-push-cron', (select decrypted_secret
        from vault.decrypted_secrets where name = 'miau_treino_push_cron_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 120000
  ) where exists (select 1 from vault.decrypted_secrets
    where name = 'miau_treino_push_cron_secret');
  $job$);
