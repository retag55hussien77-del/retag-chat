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
- Scope limitations: this prototype includes text message rows only, not attachment bytes; opening a backup is a decrypted preview, NOT an import into live conversations. It does not yet implement the automatic optional restore prompt at login or the Settings restore entry.
- It requires the reviewed `chat_backups_setup.sql` migration and a successful two-account RLS/Storage test before it can work against Supabase. No migration has been executed and no live data/settings were changed.
