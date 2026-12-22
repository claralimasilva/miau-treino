# GymCats social Web Push (#164)

This is a separate feature from workout reminder Web Push and Android FCM. No shared
table, cron job, or consent with either. The PWA uses its **same browser
PushSubscription and same app-owned VAPID key** but keeps two independent local
consent records, and two distinct server registrations. A user can enable GymCats
without setting a workout reminder time.

## Deployment (disabled until explicit acceptance)

- Review and apply `supabase/sql/batch_20_01_gymiau_web_push.sql` after the existing
  notices schema and Treino OAuth guard. Gate disabled; no deliveries.
- Deploy `gymiau-web-push` Edge Function with gateway JWT verification off only
  because the scheduler uses its own secret; each app request validates JWT via
  Auth /user then calls authenticated scoped RPC. Origin only
  https://miau-treino.vercel.app. No Github Pages social registration.
- Reuse existing app VAPID secrets `MIAU_TREINO_VAPID_PUBLIC`,
  `MIAU_TREINO_VAPID_PRIVATE`, `MIAU_TREINO_VAPID_SUBJECT` (the browser
  subscription applicationServerKey must be identical for both features).
  Generate a dedicated hex64 random `GYMIAU_WEB_PUSH_DISPATCH_TOKEN` and
  put the same value into Vault named `gymiau_web_push_dispatch_token`.
  Never paste into chat, logs, source, or cron command.
- Keep `GYMIAU_WEB_PUSH_ENABLED=false`. Authenticated scheduler-only readiness
  POST with headers `x-gymiau-web-push-cron` from Vault and
  `X-Miau-Check: readiness` validates VAPID configuration, no subscription,
  queue or delivery.
- After review/authorization use a single test-account UUID in gate:
  `update gymiau_private.web_push_gate set enabled=true,pilot_uid=<AUTHORIZED_TEST_UUID>,cutoff_at=clock_timestamp() where singleton;`
  Set Edge flag true. Open official PWA in browser installed on iOS Home Screen
  (iOS/iPadOS 16.4+), allow notifications from an explicit tap on GymCats bell
  settings. Test only if specifically authorized; do not send unsolicited pushes.
- Apply the staged scheduler file `supabase/sql/hosted/batch_20_02_gymiau_web_push_dispatch.sql` to create the dedicated one-minute job inactive. It invokes only the fixed Edge URL and reads its private token from Vault while gate enabled. Activate with `select cron.alter_job(jobid,active:=true) from cron.job where jobname='gymiau-web-push-minute';` after readiness and pilot authorization. After pilot, general activation must set `pilot_uid=null` with a fresh cutoff and separately reviewed authorization.
- Emergency off: set gate enabled=false, make dedicated cron inactive, set
  Edge flag false. No changes to existing Android/reminder workers.

## Security

Registration validates actual Auth user, non-anonymous JWT, exact expected
owner and Treino OAuth scope; five devices max per user, globally unique
endpoint within social table, provider-only HTTPS endpoints, 30-day expiry.
Private RLS and service-only queue RPCs. The collector checks current notice
visibility, cutoff, consent registration date, 15-minute TTL, unread;
dedupe unique (notice, registration), bounded 200 collect/10 claim/2 parallel,
three-minute lease/four tries. Target repeats eligibility immediately before
sending. Only registration ID, notice UUID, expiry, and kind are sent, not name,
group, title, caption, or post content. Worker caches local opaque consent and
dedupe; disabling social doesn't unsubscribe a still-enabled workout reminder.
Logout clears both. Click stays same origin, consumes one-use route and verifies
account/notice/current group membership in Flutter using exact authenticated RPC (older servers fall back to the access-filtered inbox). Expired or inaccessible
notice returns to GymCats with bell guidance. Web worker old version fails
closed; app update/reopen may be needed. Do not say iPhone delivery is confirmed
until verified on installed PWA. No live calls in development.
