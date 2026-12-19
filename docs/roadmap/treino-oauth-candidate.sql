-- REVIEW CANDIDATE ONLY. Do not run on production before staging acceptance.
-- Snapshot of pre_request from 17 Dec 2026; recheck live baseline before applying.
-- Preserve the existing app_allowed consent/session/owner guard and existing routes.
begin;

CREATE OR REPLACE FUNCTION miau_oauth_private.pre_request()
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  route text := current_setting('request.path', true);
begin
  if auth.jwt()->>'client_id' is null then return; end if;
  -- Exact routes used by Miau Treino; ownership/membership checks remain in place.
  if miau_oauth_private.app_allowed('miau-treino') and
      coalesce(route, '') in (
        '/miau_backups',
        '/rpc/gymiau_action',
        '/rpc/gymiau_group_view',
        '/rpc/gymiau_group_ranking',
        '/rpc/gymiau_post_action',
        '/rpc/gymiau_group_feed',
        '/rpc/gymiau_moderate_post',
        '/rpc/gymiau_banner_action',
        '/rpc/gymiau_fitness_action'
      ) then
    return;
  end if;
  if not miau_oauth_private.app_allowed('miauboxd') or
      coalesce(route, '') not in (
        '/miau_backups',
        '/miauboxd_credential_backups',
        '/miauboxd_social_activity',
        '/miauboxd_social_activity_likes',
        '/miauboxd_social_activity_replies',
        '/miauboxd_social_blocks',
        '/miauboxd_social_follows',
        '/miauboxd_social_hidden_works',
        '/miauboxd_social_notifications',
        '/miauboxd_social_profiles',
        '/miauboxd_social_progress',
        '/miauboxd_social_replies',
        '/miauboxd_social_reports',
        '/miauboxd_social_review_likes',
        '/miauboxd_social_reviews',
        '/miauboxd_social_works',
        '/rpc/miau_backup_revision',
        '/rpc/miauboxd_social_activity_reactions',
        '/rpc/miauboxd_social_counts',
        '/rpc/miauboxd_social_library_summary',
        '/rpc/miauboxd_social_mark_notices_read',
        '/rpc/miauboxd_social_report',
        '/rpc/miauboxd_social_resolve_mention',
        '/rpc/miauboxd_social_review_reactions',
        '/rpc/miauboxd_social_review_summary',
        '/rpc/miauboxd_social_revision',
        '/rpc/miauboxd_social_send_activity_reply',
        '/rpc/miauboxd_social_send_review_reply',
        '/rpc/miauboxd_social_set_activity_like',
        '/rpc/miauboxd_social_set_review_like',
        '/rpc/miauboxd_social_sync_v5',
        '/rpc/miauboxd_social_withdraw_reviews', '/miauboxd_award_votes', '/rpc/miauboxd_award_cast_vote', '/rpc/miauboxd_award_suggest'
      ) then
    raise insufficient_privilege using message = 'OAuth app access not allowed';
  end if;
end
$function$;

-- Preserve previous mappings and permit only the registered Treino public ID.
alter table miau_oauth_private.clients drop constraint clients_app_id_check;
alter table miau_oauth_private.clients add constraint clients_app_id_check check (
  app_id = 'miauboxd'
  or (app_id = 'miau-remedios' and client_id = 'f590cad9-3865-4b04-bd93-b539bae0d34f'::uuid)
  or (app_id = 'miau-treino' and client_id = '093ea7f5-4a7c-493a-9030-93d99788a374'::uuid)
);

-- Keep the client disabled during the rollout. Do not overwrite an existing mapping.
insert into miau_oauth_private.clients(client_id, app_id, enabled)
values ('093ea7f5-4a7c-493a-9030-93d99788a374', 'miau-treino', false)
on conflict (client_id) do nothing;

-- Existing permissive GymCats policies still enforce post ownership and group membership.
-- Do not grant access to any other bucket, or to bucket management.
alter policy miau_oauth_pilot_guard on storage.objects
using (
  (select auth.jwt()->>'client_id') is null or
  (bucket_id in ('gymiau-posts', 'gymiau-banners') and
   (select miau_oauth_private.app_allowed('miau-treino')))
)
with check (
  (select auth.jwt()->>'client_id') is null or
  (bucket_id in ('gymiau-posts', 'gymiau-banners') and
   (select miau_oauth_private.app_allowed('miau-treino')))
);

-- Keep Web Push, account deletion and other Edge endpoints blocked pending review.
commit;
