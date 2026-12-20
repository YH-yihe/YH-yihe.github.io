-- Public image hosting for signed-in users.
-- Limits: at most 10 images per user and at most 2 MB (2,097,152 bytes) per image.
-- Run this entire file in the Supabase SQL Editor after public.profiles exists.
--
-- Hosted Supabase projects do not let the postgres role add indexes or triggers
-- to storage.objects: that table belongs to supabase_storage_admin. The script
-- therefore only adds a bucket, a helper function and RLS policies; it does not
-- switch roles or change the storage.objects table itself.

begin;

-- Public bucket so generated image links can be embedded anywhere.
-- Besides the access rules, these bucket settings are enforced by the Storage
-- API for both file size and file type.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'image-host',
  'image-host',
  true,
  2097152,
  array['image/jpeg', 'image/jpg', 'image/png', 'image/gif', 'image/webp', 'image/avif']
)
on conflict (id) do update
set name = excluded.name,
    public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- Reserve the next upload slot before the INSERT is checked. The advisory lock
-- serializes concurrent uploads for the same user; it is released automatically
-- when this statement's transaction ends.
create or replace function public.enforce_image_host_quota()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  used_count integer;
begin
  if caller_id is null then
    raise exception '请先登录后再上传图片' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('image-host:' || caller_id::text, 0));

  select count(*)
    into used_count
    from storage.objects as stored_object
   where stored_object.bucket_id = 'image-host'
     and stored_object.name like caller_id::text || '/%';

  if used_count >= 10 then
    raise exception '每位用户最多上传 10 张图片' using errcode = '54000';
  end if;

  return true;
end;
$$;

revoke all on function public.enforce_image_host_quota() from public, anon;
grant execute on function public.enforce_image_host_quota() to authenticated;

-- Anyone may view a hosted image. Signed-in users may only create images in
-- their own UUID folder inside the dedicated bucket, and only while they have
-- quota left. The policy is allowed on hosted projects even though postgres
-- does not own storage.objects.
drop policy if exists "Image host public read" on storage.objects;
create policy "Image host public read"
on storage.objects for select
to public
using (bucket_id = 'image-host');

drop policy if exists "Image host auth upload" on storage.objects;
create policy "Image host auth upload"
on storage.objects for insert
to authenticated
with check (
  bucket_id = 'image-host'
  and split_part(name, '/', 1) = auth.uid()::text
  and split_part(name, '/', 2) <> ''
  and split_part(name, '/', 3) = ''
  and public.enforce_image_host_quota()
);

drop policy if exists "Image host auth delete" on storage.objects;
create policy "Image host auth delete"
on storage.objects for delete
to authenticated
using (
  bucket_id = 'image-host'
  and split_part(name, '/', 1) = auth.uid()::text
  and split_part(name, '/', 2) <> ''
  and split_part(name, '/', 3) = ''
);

commit;
