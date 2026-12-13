-- Retag Chat: encrypted cloud chat backups (REVIEW ONLY)
-- DO NOT RUN until the live schema, bucket inventory, and all effective policies are audited.
-- Backup objects are encrypted in the browser before upload. The recovery passphrase is never sent to Supabase.
-- This draft stores encrypted backup blobs and metadata only; it does not alter messages or profiles.

begin;

create table if not exists public.chat_backups (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  storage_path text not null unique,
  format_version integer not null default 1 check (format_version = 1),
  encrypted_size_bytes bigint not null check (encrypted_size_bytes > 0 and encrypted_size_bytes <= 52428800),
  created_at timestamptz not null default now()
);

alter table public.chat_backups enable row level security;

drop policy if exists "Retag users read own chat backups" on public.chat_backups;
drop policy if exists "Retag users create own chat backups" on public.chat_backups;
drop policy if exists "Retag users delete own chat backups" on public.chat_backups;

create policy "Retag users read own chat backups"
on public.chat_backups for select to authenticated
using (user_id = auth.uid());

create policy "Retag users create own chat backups"
on public.chat_backups for insert to authenticated
with check (
  user_id = auth.uid()
  and split_part(storage_path, '/', 1) = auth.uid()::text
);

create policy "Retag users delete own chat backups"
on public.chat_backups for delete to authenticated
using (user_id = auth.uid());

revoke all on public.chat_backups from public, anon, authenticated;
grant select, insert, delete on public.chat_backups to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat-backups', 'chat-backups', false, 52428800, array['application/octet-stream'])
on conflict (id) do nothing;

do $
begin
  if not exists (
    select 1 from storage.buckets
    where id = 'chat-backups' and public = false
      and file_size_limit <= 52428800
  ) then
    raise exception 'chat-backups exists with unexpected public/size settings; inspect it manually and stop.';
  end if;
end $;

drop policy if exists "Retag users upload own encrypted chat backups" on storage.objects;
drop policy if exists "Retag users read own encrypted chat backups" on storage.objects;
drop policy if exists "Retag users delete own encrypted chat backups" on storage.objects;

create policy "Retag users upload own encrypted chat backups"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'chat-backups'
  and (storage.foldername(name))[1] = auth.uid()::text
);

create policy "Retag users read own encrypted chat backups"
on storage.objects for select to authenticated
using (
  bucket_id = 'chat-backups'
  and (storage.foldername(name))[1] = auth.uid()::text
);

create policy "Retag users delete own encrypted chat backups"
on storage.objects for delete to authenticated
using (
  bucket_id = 'chat-backups'
  and (storage.foldername(name))[1] = auth.uid()::text
);

commit;

-- Required before execution:
-- 1. Audit existing policies on public.chat_backups and storage.objects. Permissive policies OR together.
-- 2. Verify the live Supabase Storage bucket settings and SQL privileges.
-- 3. Confirm messages and attachment schema and define export/restore semantics.
-- 4. Configure retention/quotas and orphan cleanup.
-- 5. Test with two users and verify a third user cannot list/download another user's backup.
-- 6. Test recovery using only the user's recovery passphrase. Lost passphrases cannot be reset by the server.
--
-- Product behavior:
-- - On login, offer restore only if at least one backup metadata row exists.
-- - "Restore" is opt-in; "Not now" enters without importing.
-- - No backup row means no restore prompt or restore choices.
-- - Restore must be idempotent and merge by stable source identifiers; do not blindly duplicate rows.
-- - Encrypt backup content client-side with a passphrase-derived key (PBKDF2 + AES-GCM).
-- - Never store the recovery passphrase or derived key in Supabase.
