-- Index foreign key for efficient account deletion and banner ownership checks.
begin;
create index gymiau_banner_uploader_idx on gymiau_private.group_banners(uploader);
commit;
