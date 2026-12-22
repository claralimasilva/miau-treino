# GymCats Android push — operational activation

Current status (2026-12-22): the deployed Edge worker matches the current source, v8. Registration and service-only queue RPCs exist. No dispatch Cron task, no queue jobs. Registration is opt-in through GymCats' bell. Do not assume Edge secrets are present. Do not send real device pushes to validate this setup.

1. Review staged migration `supabase/sql/hosted/batch_19_03_gymiau_push_dispatch.sql`. Its exact-body guards protect unrelated changes. It installs a disabled DB gate, post-activation cutoff in collect/target, and an inactive one-minute job. No credentials or calls.
2. Create/rotate the same cryptographically random 32-byte lowercase hex dispatch token through approved secure secret-entry channels: Edge secret `GYMIAU_ANDROID_PUSH_DISPATCH_TOKEN` and Vault secret named `gymiau_android_push_dispatch_token`. Do not put the value in source, SQL editor history, command output, or chat. No token is included here. Keep `GYMIAU_ANDROID_PUSH_ENABLED=false` initially. For Google credentials reuse only if explicitly approved: set `GYMIAU_FCM_USE_MIAU_APPS_ACCOUNT=true` (existing `MIAU_FIREBASE_SERVICE_ACCOUNT` in shared Edge secrets), or dedicated `GYMIAU_FCM_SERVICE_ACCOUNT`. Target project must be `miauboxd`. Never copy credentials into app.
3. A readiness-only POST to the existing Edge function, Authorization from Vault and `X-Miau-Check: readiness`, checks Google OAuth only; no queue operations. It requires separately authorized execution. Expect 200 `{"ready":true}`. Use controlled secret handling and report only response code/status; no headers or token.
4. If readiness succeeds, set Edge `GYMIAU_ANDROID_PUSH_ENABLED=true` while DB gate disabled. Then explicitly activate:
```sql
begin;
update gymiau_private.android_push_dispatch_gate
  set enabled=true, cutoff_at=clock_timestamp()
  where singleton and not enabled;
select cron.alter_job(jobid,active:=true)
  from cron.job where jobname='gymiau-android-push-minute';
commit;
```
Existing pre-activation notices and any stale jobs fail the cutoff. Collector has 15min age limit, registration cutoff, visibility filter, dedup per notice/device; target repeats those checks immediately before dispatch.
5. Verify metadata only (do not list device records, token, notices, or payload):
```sql
select singleton, enabled, cutoff_at from gymiau_private.android_push_dispatch_gate;
select jobid,jobname,schedule,active from cron.job where jobname='gymiau-android-push-minute';
select count(*) as valid_credentials from vault.secrets where name='gymiau_android_push_dispatch_token';
select count(*) as pending from gymiau_private.android_push_jobs where not done;
```
Actual handset delivery cannot be claimed without a notification from real activity. No synthetic/real notification is needed as part of installation.
6. Kill switch: disable DB gate and cron before setting Edge flag false:
```sql
begin;
update gymiau_private.android_push_dispatch_gate set enabled=false where singleton;
select cron.alter_job(jobid,active:=false)
  from cron.job where jobname='gymiau-android-push-minute';
commit;
```
No history or user data deleted. Re-enable only with fresh cutoff. A request already past target revalidation may complete (FCM delivery cannot be revoked); no new target will pass once disabled.

Existing Android opt-in is separate from system permission: GymCats bell → notifications enable. Explicitly disabled channels stay muted. OS Force Stop is not a supported delivery state; normal background and swipe away should be. This staged activation does not change the app, local fallback, or PWA.
