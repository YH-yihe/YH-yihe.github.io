-- Public image hosting for signed-in users.
-- Limits: at most 10 images per user and at most 2 MB (2,097,152 bytes) per image.
-- Run this entire file in the Supabase SQL Editor after public.profiles exists.

-- Public bucket so generated image links can be embedded anywhere.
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

create index if not exists storage_objects_image_host_owner_idx
on storage.objects (bucket_id, split_part(name, '/', 1));

-- Enforce the per-user count even when two uploads arrive at the same time.
-- The transaction-level advisory lock serializes inserts for one owner only.
create or replace function public.enforce_image_host_limits()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  owner_folder text := split_part(new.name, '/', 1);
  path_parts text[] := string_to_array(new.name, '/');
  object_size bigint;
  object_mime text;
  used_count integer;
begin
  if new.bucket_id <> 'image-host' then
    return new;
  end if;

  if caller_id is null and auth.role() = 'anon' then
    raise exception '请先登录后再上传图片' using errcode = '42501';
  end if;

  if coalesce(array_length(path_parts, 1), 0) <> 2
    or owner_folder !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    or coalesce(path_parts[2], '') = '' then
    raise exception '图片存储路径无效' using errcode = '22023';
  end if;

  if caller_id is not null and owner_folder <> caller_id::text then
    raise exception '只能管理自己的图片' using errcode = '42501';
  end if;

  object_mime := lower(btrim(split_part(coalesce(new.metadata->>'mimetype', ''), ';', 1)));
  if object_mime <> ''
    and object_mime not in ('image/jpeg', 'image/jpg', 'image/png', 'image/gif', 'image/webp', 'image/avif') then
    raise exception '仅支持 JPG、PNG、GIF、WebP 或 AVIF 图片' using errcode = '22023';
  end if;

  -- Storage API first checks RLS with a short-lived INSERT that has no final
  -- file metadata, uploads the bytes, and only then commits the real metadata.
  -- Missing metadata must therefore be allowed here; the bucket's size/MIME
  -- limits and the UPDATE below validate the completed object.
  if new.metadata ? 'size' then
    if coalesce(new.metadata->>'size', '') !~ '^[0-9]+$' then
      raise exception '无法确认图片大小' using errcode = '22023';
    end if;
    object_size := (new.metadata->>'size')::bigint;
    if object_size <= 0 then
      raise exception '图片内容为空' using errcode = '22023';
    end if;
    if object_size > 2097152 then
      raise exception '单张图片不能超过 2MB' using errcode = '22023';
    end if;
  end if;

  perform pg_advisory_xact_lock(hashtextextended('image-host:' || owner_folder, 0));

  if tg_op = 'INSERT' then
    select count(*)
    into used_count
    from storage.objects as stored_object
    where stored_object.bucket_id = 'image-host'
      and split_part(stored_object.name, '/', 1) = owner_folder;
  else
    select count(*)
    into used_count
    from storage.objects as stored_object
    where stored_object.bucket_id = 'image-host'
      and split_part(stored_object.name, '/', 1) = owner_folder
      and stored_object.id <> new.id;
  end if;

  if used_count >= 10 then
    raise exception '每位用户最多上传 10 张图片' using errcode = '54000';
  end if;

  return new;
end;
$$;

drop trigger if exists enforce_image_host_limits_on_storage on storage.objects;
create trigger enforce_image_host_limits_on_storage
before insert or update on storage.objects
for each row execute function public.enforce_image_host_limits();

revoke all on function public.enforce_image_host_limits() from public, anon, authenticated;

-- Anyone may view a hosted image; signed-in users may only create or delete
-- files under their own UUID folder inside the dedicated bucket.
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
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "Image host auth delete" on storage.objects;
create policy "Image host auth delete"
on storage.objects for delete
to authenticated
using (
  bucket_id = 'image-host'
  and (storage.foldername(name))[1] = auth.uid()::text
);
