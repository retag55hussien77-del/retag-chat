# Retag Chat — backup and restore implementation plan

Status: design and review draft only. No SQL was executed, no Supabase settings/data were changed, and the production `main/index.html` remains untouched.

## User-approved behavior
- Each signed-in account can create a backup of its chat history.
- On a later login, show a restore offer only when a backup exists.
- Restore is optional: **Restore** or **Not now**.
- If no backup exists, show no restore prompt and no restore choices.
- A user can also start a restore later from Settings.

## Security design
- Backups are encrypted in the browser before upload using a recovery passphrase chosen by the user (PBKDF2 key derivation + AES-GCM authenticated encryption).
- Supabase stores only ciphertext and non-sensitive metadata in a private `chat-backups` bucket.
- The recovery passphrase and encryption key are never uploaded or stored in the database.
- If the user loses the recovery passphrase, the encrypted backup cannot be decrypted by the app or support.
- Per-user RLS and Storage path policies restrict backup metadata and objects to the owning account.
- Existing policies must be inventoried first because permissive Supabase policies OR together.

## Migration draft
See `chat_backups_setup.sql`. It is review-only and must not be executed until the live schema, policies, bucket settings, and grants are checked.

## Restore correctness requirements
- Restore must be opt-in.
- Restore must be idempotent; repeated restore attempts must not duplicate messages.
- Existing newer messages must not be deleted or overwritten.
- Backups need a versioned manifest and stable source identifiers.
- Attachment files must be exported/imported and verified separately; a text-only export must never be labelled a complete chat backup.
- If an attachment is unavailable or corrupted, report it without silently dropping the rest of the conversation.
- A failed restore must leave the existing chat history intact.

## Work still required before production
1. Read-only inventory of live `profiles`, `messages`, `message_attachments`, and `storage.objects` policies and schema.
2. Decide and implement stable message identity / deduplication and conflict rules.
3. Implement encrypted export/import, including attachment bytes and integrity checks.
4. Implement login-time restore offer and Settings entry point.
5. Add quotas, retention, cancellation, progress, and cleanup of orphaned backup objects.
6. Test with two accounts, logout/login, no-backup account, wrong passphrase, corrupted backup, duplicate restore, and interrupted upload/restore.
7. Only then integrate into the production app after user acceptance.

## Important scope note
This is not yet a working cloud backup feature. The SQL is a draft; no live database changes or live tests have occurred.


## Encrypted backup preview added
- Added `backup_preview.html` as an isolated browser prototype on the development branch.
- It checks the signed-in Supabase user, reads that user's messages, encrypts the export in-browser using PBKDF2-SHA256 (310,000 iterations) and AES-256-GCM, then uploads only the encrypted file to the private `chat-backups` bucket and inserts its metadata row.
- The recovery passphrase is not stored or sent to Supabase. The user must keep it safe; it cannot be recovered if lost.
- The preview lists only backups belonging to the signed-in account, downloads the selected encrypted object, decrypts locally, and displays a preview.
- Export uses paged reads and stops rather than silently accepting the 20,000-message prototype cap.
- Scope limitations: this prototype includes text message rows only, not attachment bytes; opening a backup is a decrypted preview, NOT an import into live conversations. It has an optional restore offer only inside this isolated preview page; it is not integrated into the main app login flow or Settings.
- It requires the reviewed `chat_backups_setup.sql` migration and a successful two-account RLS/Storage test before it can work against Supabase. No migration has been executed and no live data/settings were changed.


## Guarded restore prototype added
- Added an optional restore offer to `backup_preview.html` only when the signed-in account has at least one backup row. The user can choose to restore the newest backup or dismiss the offer; backup rows remain available for later manual opening.
- After local decryption and owner check, the user can explicitly start restore. The page calls `retag_restore_chat_backup_messages` and reports inserted vs already-present rows.
- Added a review-only SQL extension in `chat_backups_setup.sql`: a separate `chat_backup_messages` archive table with an owner-scoped unique source key, owner-only read policy, and a narrowly scoped SECURITY DEFINER RPC. The RPC checks authentication, caps batch size, validates each row and verifies the signed-in user is a participant in every restored conversation. It inserts only into the private archive and skips repeated source keys; it never writes to, updates, or deletes live messages.
- This RPC is security-sensitive and remains unexecuted. It must be reviewed against the actual live schema, all existing policies, function ownership/grants, and tested with two accounts before any application. No live data/settings were changed.
- Still missing: integration into the main app login flow, attachment export/archive design, automated tests against the real project, and confirmation that the deployed messages table accepts the exact column set assumed by the migration.


## Security refinement: restore to a private archive
- The first draft idea of inserting client-provided restored rows directly into live `messages` was rejected: an encrypted client backup cannot independently prove the other participant authored each row, so that design could enable message impersonation.
- The migration now creates `public.chat_backup_messages`, a private per-account archive with owner-only read access and a stable unique source key. The restore RPC validates that each row involves the signed-in account and inserts into this archive only.
- Repeated restore skips already archived source rows. It does not write to, update, or delete live `public.messages` rows.
- This is a safe archive restore prototype, not yet a full reintegration of restored history into active chats. Live chat reintegration requires trusted provenance or a separate verified migration strategy.
- The SQL remains review-only and unexecuted. Audit actual table/column names, function ownership, grants, and all effective policies before applying it.


## Attachment backup — next implementation boundary

The current browser prototype is deliberately text-only. Do not label it a complete chat backup while attachments are omitted.

Before adding attachment bytes, the implementation must:
- Read attachment rows only for messages visible to the signed-in participant, in bounded batches.
- Download each object through the private Storage SDK; never create public URLs or assume a recipient can download until the effective Storage policies have been audited and tested.
- Verify each downloaded object's byte size against the attachment metadata and the 10 MiB per-file limit in the current attachment draft.
- Include the original message/attachment identifiers, media type, byte size, and a SHA-256 digest in the encrypted manifest; encrypt the file bytes together with the manifest before upload.
- Enforce a conservative total-size cap before encryption/upload. If any attachment is missing, unreadable, oversized, or fails its digest check, clearly mark the backup incomplete and do not call it a complete backup.
- Keep restored attachment bytes in a separate owner-private archive. Do not recreate active message rows or make an old attachment appear to have been newly sent by the other participant.
- Make archive writes idempotent using owner-scoped source keys, and test interrupted uploads, duplicate restores, corrupted files, and cross-account access.

The current `message_attachments_setup.sql` is itself a review draft and its Storage policies may not be the complete effective policy set. Attachment backup implementation remains blocked on a full policy/schema audit and a tested archive-storage design. No migration or live Supabase change is authorized by this plan.
