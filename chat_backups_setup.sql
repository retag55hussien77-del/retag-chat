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

do $$
begin
  if not exists (
    select 1 from storage.buckets
    where id = 'chat-backups' and public = false
      and file_size_limit <= 52428800
  ) then
    raise exception 'chat-backups exists with unexpected public/size settings; inspect it manually and stop.';
  end if;
end $$;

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


-- Safe restore archive: do not insert client-supplied history into live messages.
-- A client backup cannot prove that a row originally came from the other participant.
-- Keep restored rows in an account-private archive until trusted provenance is available.
create table if not exists public.chat_backup_messages (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  source_key text not null,
  original_message_id text not null,
  sender_id uuid not null,
  receiver_id uuid not null,
  content text not null,
  original_created_at timestamptz not null,
  restored_at timestamptz not null default now(),
  unique (owner_id, source_key),
  check (sender_id <> receiver_id),
  check (owner_id = sender_id or owner_id = receiver_id)
);

alter table public.chat_backup_messages enable row level security;
drop policy if exists "Retag users read own restored archive" on public.chat_backup_messages;
create policy "Retag users read own restored archive"
on public.chat_backup_messages for select to authenticated
using (owner_id = auth.uid());

revoke all on public.chat_backup_messages from public, anon, authenticated;
grant select on public.chat_backup_messages to authenticated;

create or replace function public.retag_restore_chat_backup_messages(p_messages jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_owner uuid := auth.uid();
  v_item jsonb;
  v_sender uuid;
  v_receiver uuid;
  v_content text;
  v_created_at timestamptz;
  v_source_key text;
  v_inserted integer := 0;
  v_skipped integer := 0;
  v_total integer := 0;
begin
  if v_owner is null then
    raise exception 'Authentication required';
  end if;
  if p_messages is null or jsonb_typeof(p_messages) <> 'array' then
    raise exception 'Backup messages must be a JSON array';
  end if;
  if pg_column_size(p_messages) > 52428800 then
    raise exception 'Restore payload exceeds 50 MiB';
  end if;
  if jsonb_array_length(p_messages) > 20000 then
    raise exception 'Restore batch exceeds 20,000 messages';
  end if;

  for v_item in select value from jsonb_array_elements(p_messages)
  loop
    v_total := v_total + 1;
    if jsonb_typeof(v_item) <> 'object'
       or coalesce(v_item->>'id','') !~ '^[0-9]{1,20}$'
       or coalesce(v_item->>'sender_id','') = ''
       or coalesce(v_item->>'receiver_id','') = ''
       or coalesce(v_item->>'created_at','') = ''
       or coalesce(v_item->>'content','') = ''
       or octet_length(coalesce(v_item->>'content','')) > 1048576 then
      raise exception 'Backup contains an invalid or incomplete message';
    end if;

    v_sender := (v_item->>'sender_id')::uuid;
    v_receiver := (v_item->>'receiver_id')::uuid;
    v_content := v_item->>'content';
    v_created_at := (v_item->>'created_at')::timestamptz;
    v_source_key := 'msg:' || (v_item->>'id');

    if v_owner <> v_sender and v_owner <> v_receiver then
      raise exception 'Backup contains a message outside the signed-in user conversations';
    end if;
    if v_sender = v_receiver then
      raise exception 'Backup contains an invalid self-conversation message';
    end if;

    insert into public.chat_backup_messages
      (owner_id, source_key, original_message_id, sender_id, receiver_id, content, original_created_at)
    values
      (v_owner, v_source_key, v_item->>'id', v_sender, v_receiver, v_content, v_created_at)
    on conflict (owner_id, source_key) do nothing;

    if found then
      v_inserted := v_inserted + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
  end loop;

  return jsonb_build_object(
    'received', v_total,
    'archived', v_inserted,
    'already_present', v_skipped
  );
end;
$function$;

-- SECURITY DEFINER is used because restoring a conversation also recreates the
-- other participant's original sent rows. The function validates every participant
-- against auth.uid(), inserts only (never updates/deletes), and has a fixed search_path.
revoke all on function public.retag_restore_chat_backup_messages(jsonb) from public, anon;
grant execute on function public.retag_restore_chat_backup_messages(jsonb) to authenticated;
