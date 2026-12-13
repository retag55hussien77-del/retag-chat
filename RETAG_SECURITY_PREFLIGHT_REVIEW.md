# Retag Chat — security preflight review (backup + messaging)

Status: repository-only static review. No live Supabase connection, SQL execution, policy inventory, account login, upload, or two-account test was performed. This document is a review aid, not approval to run migrations.

## Findings that block production use

### 1. Profile privacy
`supabase_setup.sql` creates a SELECT policy on `public.profiles` with `using (true)` for every authenticated user. This exposes every column in each visible profile row, not just public display fields. The table currently includes profile/contact fields such as `bio`, `avatar_url`, and the optional `contact_phone` added by `accounts_setup.sql`. Do not assume a UI hiding a field protects it. Decide which fields are public; keep private contact details in a separate table or expose a restricted view/RPC. Audit and remove any older broad policies because permissive policies are OR-combined.

### 2. Message mutation integrity
The draft message INSERT policy checks only `sender_id = auth.uid()`; it does not validate recipient existence, block self-messaging, or constrain allowed message fields. The UPDATE policy checks only that the sender remains the authenticated user, so a sender may be able to change `receiver_id` and other columns. Before production, restrict client column privileges and/or add database-side validation so participants and creation time cannot be rewritten. Decide whether sent messages are editable and for how long; enforce that rule server-side. Audit all pre-existing policies and grants.

### 3. Storage access is not yet proven
The initial `chat-images` read policy is uploader-folder-only. The attachment draft replaces one named read policy with a participant-linked policy, but Supabase permissive policies are OR-combined: any older broad policy can still expose objects. The actual bucket settings, object policies, and recipient download path have not been inventoried. Do not enable attachment backup or publish image sharing until the full effective policy set is checked using separate sender, recipient, and unrelated third-party accounts.

### 4. Backup migration is still a draft
The backup SQL assumes `public.messages` has the exact listed columns and that the `chat-backups` bucket/policies can safely be created. It does not prove those assumptions match the live project. The SECURITY DEFINER restore RPC writes only to the private archive, which is safer than inserting untrusted restored rows into live messages, but its owner, grants, effective table privileges, and execution behavior still need review against the real database. Do not execute it yet.

### 5. Backup is not a complete chat backup
The browser preview exports text message rows only. It does not include attachment bytes, voice notes, status media, group metadata, or other app data. Never label it a complete backup. Archive restore does not repopulate active conversations; it stores rows in a private per-account archive.

## Static checks completed on the development branch

- Inline JavaScript syntax passed in `account_backup_integration_preview.html`, `backup_preview.html`, and `index_backup_integration_preview.html`.
- The login page's backup lookup uses `chat_backups.user_id`, matching the draft metadata table.
- Auth helper method names used by the login preview match `retag-auth.js`.
- The backup preview uses browser-side PBKDF2/AES-GCM encryption and a private Storage bucket path.
- Backup restore calls `retag_restore_chat_backup_messages`; the client page does not directly insert restored rows into `public.messages`.
- The settings clone contains a link to the backup preview.

These checks establish syntax and repository-level consistency only. They do not establish that Supabase is configured or that the feature works online.

## Required read-only inventory before any migration

Run only after the project owner explicitly authorizes a read-only audit. Capture:
1. Exact columns, types, constraints, indexes, triggers, and grants for `profiles`, `messages`, `message_attachments`, `chat_backups`, and `chat_backup_messages`.
2. Every RLS policy on those tables, including policy command, role, USING, and WITH CHECK expressions.
3. Every policy on `storage.objects`, plus bucket privacy, MIME allowlist, and size limits for `chat-images` and `chat-backups`.
4. Function definitions, owners, SECURITY DEFINER status, search_path, and EXECUTE grants for all Retag RPCs.
5. Realtime publication membership for `messages`.
6. Existing profile/message grants and any legacy policies that may combine with the new policies.

Do not paste service-role secrets, passwords, recovery phrases, or private user data into a chat or frontend file.

## Two-account and third-party acceptance matrix

| Test | Account A | Account B | Unrelated C | Expected result |
|---|---|---|---|---|
| Profile privacy | Read public profile fields | Read public profile fields | Read public profile fields | Only explicitly public fields are exposed; private contact data is not returned |
| Direct message | Send to B | Receive from A | Cannot read A↔B messages | Only A and B can read the conversation |
| Sender integrity | Send as A | Cannot impersonate A | Cannot impersonate A | Sender identity is always derived from auth.uid() |
| Message update | Edit permitted own content | Cannot rewrite A's sender/recipient | Cannot edit | Participant IDs and creation time remain immutable |
| Image access | Upload own image | Download only when linked to B's message | Cannot list/download | Private object policy allows only participants |
| Backup discovery | See A's backup metadata | See only B's own metadata | See only C's own metadata | No cross-account metadata visibility |
| Backup download | Download A's own encrypted object | Cannot download A's object | Cannot download A's object | Storage path and RLS both enforce ownership |
| Restore | Restore with correct phrase | Cannot restore A's backup | Cannot restore A's backup | Rows go only to A's private archive |
| Wrong phrase/corruption | Attempt decrypt | — | — | Clear error; no archive writes |
| Duplicate restore | Restore same backup twice | — | — | Second run adds no duplicate archive rows |
| No backup | Sign in without backup row | — | — | No restore prompt |
| Not now | Dismiss offer | — | — | Remains signed in; can open backup later |

## Release gate

Do not merge these preview pages into `main`, publish backup as live, or execute SQL until:
- the complete read-only inventory has been reviewed;
- profile and message privacy/integrity issues above are resolved;
- backup migration has been reviewed against the actual live schema and all existing policies;
- two-account plus unrelated-third-party tests pass;
- a real-device test confirms login, logout, backup creation, wrong-passphrase handling, and archive restore;
- product wording clearly says text-only backup and archive-only restore until attachments and active-history reintegration are genuinely supported.

## Current boundary

All changes remain on `feature/account-auth-preview`. The production `main` branch, live Supabase database, Storage buckets, and user data have not been changed.
