-- Storage catalog stand-in for disposable PostgreSQL CI only.
create schema storage;
create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(bucket_id text references storage.buckets(id),name text,primary key(bucket_id,name));
alter table storage.objects enable row level security;
-- The real Storage API supplies operation context; emulate only authenticated download in SQL CI.
create function storage.allow_any_operation(operations text[]) returns boolean language sql stable as $fixture$ select 'object.get_authenticated'=any(operations); $fixture$;
grant usage on schema storage to authenticated,anon;
grant select,insert,delete,update on storage.objects to authenticated;
