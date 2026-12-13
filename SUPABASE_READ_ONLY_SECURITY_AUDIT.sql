-- Retag Chat — READ-ONLY Supabase security inventory
-- Safe inspection queries only: SELECT statements; no CREATE/ALTER/DROP/INSERT/UPDATE/DELETE.
-- Run in Supabase SQL Editor only with project-owner authorization.
-- Do not export message contents, profile values, auth credentials, service-role keys, or private files.
-- This script reports metadata only. Review every result before considering any migration.

-- 1) Target tables: existence and RLS state.
select n.nspname as schema_name, c.relname as table_name,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as rls_forced
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind in ('r','p')
  and c.relname in ('profiles','messages','message_attachments',
                    'chat_backups','chat_backup_messages')
order by c.relname;

-- 2) Columns and types (no row data).
select table_name, ordinal_position, column_name, data_type,
       udt_name, is_nullable, column_default
from information_schema.columns
where table_schema = 'public'
  and table_name in ('profiles','messages','message_attachments',
                     'chat_backups','chat_backup_messages')
order by table_name, ordinal_position;

-- 3) Constraints: primary keys, foreign keys, unique and check constraints.
select tc.table_name, tc.constraint_name, tc.constraint_type,
       pg_get_constraintdef(pc.oid, true) as definition
from information_schema.table_constraints tc
join pg_constraint pc
  on pc.conname = tc.constraint_name
 and pc.conrelid = (quote_ident(tc.table_schema)||'.'||quote_ident(tc.table_name))::regclass
where tc.table_schema = 'public'
  and tc.table_name in ('profiles','messages','message_attachments',
                        'chat_backups','chat_backup_messages')
order by tc.table_name, tc.constraint_type, tc.constraint_name;

-- 4) Every RLS policy on target tables AND Storage objects.
-- Important: permissive policies are OR-combined; one broad legacy policy can defeat a narrow policy.
select schemaname, tablename, policyname, permissive, roles,
       cmd, qual as using_expression, with_check as check_expression
from pg_policies
where (schemaname = 'public'
       and tablename in ('profiles','messages','message_attachments',
                         'chat_backups','chat_backup_messages'))
   or (schemaname = 'storage' and tablename = 'objects')
order by schemaname, tablename, policyname;

-- 5) Table-level grants on the target tables.
select grantee, table_schema, table_name, privilege_type, is_grantable
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('profiles','messages','message_attachments',
                     'chat_backups','chat_backup_messages')
order by table_name, grantee, privilege_type;

-- 6) Column-level grants. These matter when restricting which message fields a client can update.
select grantee, table_schema, table_name, column_name,
       privilege_type, is_grantable
from information_schema.column_privileges
where table_schema = 'public'
  and table_name in ('profiles','messages','message_attachments',
                     'chat_backups','chat_backup_messages')
order by table_name, grantee, column_name, privilege_type;

-- 7) Indexes and triggers on target tables.
select schemaname, tablename, indexname, indexdef
from pg_indexes
where schemaname = 'public'
  and tablename in ('profiles','messages','message_attachments',
                    'chat_backups','chat_backup_messages')
order by tablename, indexname;

select event_object_table as table_name, trigger_name,
       action_timing, event_manipulation, action_statement
from information_schema.triggers
where event_object_schema = 'public'
  and event_object_table in ('profiles','messages','message_attachments',
                             'chat_backups','chat_backup_messages')
order by event_object_table, trigger_name, event_manipulation;

-- 8) Storage bucket configuration (metadata only).
select id, name, public, file_size_limit, allowed_mime_types
from storage.buckets
where id in ('chat-images','chat-backups')
order by id;

-- 9) Retag restore and other Retag-related functions: owner, SECURITY DEFINER,
-- search_path/config, and ACL. Function definitions are intentionally not emitted here.
select n.nspname as schema_name,
       p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as identity_arguments,
       pg_get_userbyid(p.proowner) as function_owner,
       p.prosecdef as security_definer,
       p.proconfig as function_settings,
       coalesce(p.proacl::text, '(default ACL)') as function_acl
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and (p.proname like 'retag_%'
       or p.proname like '%backup%'
       or p.proname like '%restore%')
order by p.proname, identity_arguments;

-- 10) Realtime publication membership for messages.
select pub.pubname, ns.nspname as schema_name, cls.relname as table_name
from pg_publication_tables pub
join pg_class cls on cls.relname = pub.tablename
join pg_namespace ns on ns.nspname = pub.schemaname
where pub.schemaname = 'public'
  and pub.tablename = 'messages'
order by pub.pubname;

-- 11) Effective role membership relevant to authenticated/anon access.
select r.rolname as role_name, m.rolname as member_name,
       g.admin_option
from pg_auth_members g
join pg_roles r on r.oid = g.roleid
join pg_roles m on m.oid = g.member
where r.rolname in ('authenticated','anon')
   or m.rolname in ('authenticated','anon')
order by role_name, member_name;

-- Review checklist:
-- * Any SELECT policy using true on profiles? Determine whether every selected column is public.
-- * Any broad policy on storage.objects? Remember OR-combination.
-- * Can authenticated users UPDATE receiver_id, sender_id, created_at, or other protected columns?
-- * Do all message INSERT policies validate the authenticated sender and intended recipient?
-- * Is the recipient allowed to download only an attachment linked to a message they participate in?
-- * Does the backup RPC have a trusted owner, fixed safe search_path, narrow EXECUTE grants,
--   and only the intended archive-table write privileges?
-- * Are there duplicate/legacy policies or grants not represented in the proposed migration?
--
-- This inventory does not test row-level behavior. After metadata review, use dedicated test
-- accounts A, B, and unrelated C to test actual access. Never test by exposing real conversations.
