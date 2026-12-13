# Retag Chat — Branch Implementation Status

This document describes prepared preview work only. It is not a production-readiness approval.

## Prepared on `feature/account-auth-preview`
- Shared Supabase Auth helper: `retag-auth.js`
- Account signup/login preview: `account_preview.html`
- Two-account text messaging and Realtime preview: `messages_preview.html`
- Private image attachment preview: `attachments_preview.html`
- Contacts/profile directory preview: `contacts_preview.html`
- Review-only SQL drafts: `supabase_setup.sql`, `accounts_setup.sql`, and `message_attachments_setup.sql`
- Security and progress notes: `RETAG_SECURITY_REVIEW.md`, `ACCOUNT_AUTH_PROGRESS.md`, `MESSAGING_PREVIEW_PROGRESS.md`, `CONTACTS_PREVIEW_PROGRESS.md`

## Not completed / not verified
- No live Supabase project inspection was available in this work session.
- No SQL migration was executed.
- No live account creation, profile save, directory lookup, two-user messaging, Realtime delivery, image upload, or recipient image download was tested.
- The live Storage bucket and all effective RLS policies must be audited; permissive policies can combine and unintentionally widen access.
- Usernames need a database uniqueness constraint before being relied on as unique handles.
- Contacts currently means discovering users who have created a profile; it does not match the phone address book.
- Images require the reviewed attachment table and recipient-safe private Storage policies to be applied only after live schema/policy review.
- Voice/video calls, status updates, groups, push notifications, app packaging, and Google Play release are not implemented.

## Protected scope
- All preview additions and edits are on `feature/account-auth-preview`.
- The production `main/index.html` has not been changed.
- No Supabase settings, live database schema, or user records were changed.
- No secret/service-role key is included in the frontend.

## Next safe sequence
1. Inspect the actual Supabase schema, bucket privacy, and every effective RLS policy.
2. Reconcile and test the SQL drafts against that live inventory before any execution.
3. Test two real accounts: profile save, discovery, text send/receive, and Realtime.
4. Apply the recipient-safe image migration only after approval and then test both upload and download.
5. Add remaining features incrementally, then integrate into the main app after acceptance tests.
6. Prepare Android packaging and Google Play release only after the production app is complete and security-tested.


## Profile and settings preview
- Added `settings_preview.html` and `SETTINGS_PREVIEW_PROGRESS.md` on `feature/account-auth-preview`.
- The profile section reads and can explicitly save the signed-in user's own `profiles` row (subject to live RLS/schema).
- Account, privacy, chats, appearance, notifications, storage/data, and linked-devices sections are present as an isolated UI preview.
- Non-profile settings switches are demo-only and do not persist; avatar upload and all platform-dependent features remain deferred pending schema, Storage, and security review.
- No live SQL, Supabase settings, user records, or `main/index.html` were changed.


## Supabase policy audit
- Added `SUPABASE_POLICY_AUDIT.md` with the repository SQL review and partial policy inventory from user-provided Supabase screenshots.
- Screenshots confirm RLS is enabled on `profiles` and `messages`, but show overlapping policy rows. Full expressions are clipped and still require a read-only inventory.
- Key unresolved items: broad profile SELECT, sender-only message INSERT check, unrestricted sender UPDATE, and recipient access for private image objects.
- Preferred image draft is `message_attachments_setup.sql`; `message_images_setup.sql` is an alternative and must not be combined with it.
- No SQL or live Supabase changes were made; `main/index.html` remains untouched.

## Encrypted chat backup and optional restore (design draft)
- Added `chat_backups_setup.sql` as a review-only migration draft for per-user encrypted backup metadata and a private `chat-backups` Storage bucket.
- Added `CHAT_BACKUP_RESTORE_PLAN.md` describing the opt-in restore prompt, no-backup behavior, client-side encryption, idempotent restore requirements, and remaining implementation work.
- The SQL has NOT been executed. No live Supabase schema, policies, bucket settings, or user data were changed.
- The feature is NOT production-functional: an isolated text-only encrypted export/preview and private-archive restore prototype now exist on the development branch. Attachment inclusion, integration into the main app, quotas, retention, and live security tests remain.
- Production `main/index.html` remains unchanged; all work stays on `feature/account-auth-preview`.


## Encrypted backup preview implementation
- Added `backup_preview.html` to the development branch. It supports browser-side AES-256-GCM encryption, PBKDF2-SHA256 key derivation, private Storage upload, per-account backup listing, download, local decryption, and message-history preview.
- Export is paginated and refuses to create a backup at the prototype's 20,000-message cap rather than silently producing an incomplete archive.
- The prototype is text-only: attachments are not included. Decrypt currently previews archived messages; it does not insert them into live chats. The login-time optional restore prompt and Settings restore entry are not implemented yet.
- It depends on the review-only SQL migration `chat_backups_setup.sql`; no live migration, Supabase settings, or user data were changed. Test with two accounts and inspect all effective policies before applying anything.


## Optional restore flow prototype
- Updated `backup_preview.html`: if the signed-in account has one or more backup metadata rows, it offers optional opening of the newest backup and a **Not now** action. With no backup row, no restore offer appears. After decryption and owner validation, the user must separately confirm archiving.
- The restore RPC writes only to the owner-private `chat_backup_messages` archive and skips duplicate source keys. It does not insert into live `messages`.
- Extended `chat_backups_setup.sql` with the private archive table and a guarded SECURITY DEFINER RPC. It validates that every archived row belongs to a conversation involving the authenticated user.
- Important: this is a review-only migration and has NOT been executed. SECURITY DEFINER needs careful independent review against actual schema, function ownership, grants, and every effective policy. No live Supabase changes were made.
- Remaining: main-app login integration, attachment restore, real-project two-account testing, and validation of the live messages schema before migration.


## Restore security refinement
- Directly reinserting client-supplied backup rows into live `messages` was rejected because a client backup cannot independently prove the other participant authored those rows; doing so could enable impersonation.
- Restore now targets a separate per-account `chat_backup_messages` archive table with owner-only read policy and a stable unique source key. The RPC checks the signed-in user is a participant in every row and inserts only into the private archive.
- Repeated restores skip rows already archived. Live messages are never updated or deleted, and no archived row is presented as a new live message.
- This is an archive restore prototype, not yet restoration into active chat threads. The SQL is still review-only and unexecuted; actual schema, function ownership/grants, and all policies require audit before applying.


## Backup prototype hardening and attachment boundary
- Fixed the anonymous DO-block dollar-quote delimiter in `chat_backups_setup.sql`; the previous delimiter was malformed.
- Hardened the archive restore RPC to reject a null/non-array payload, payloads over 50 MiB, batches over 20,000 rows, and individual message content over 1 MiB.
- Updated `backup_preview.html` labels so opening a backup is clearly a preview step, and added a stable secondary ID sort to paginated export to avoid page-boundary ambiguity when timestamps tie.
- Added attachment-backup requirements to `CHAT_BACKUP_RESTORE_PLAN.md`. Attachment bytes remain out of scope until the private Storage policies and an owner-private archive design are fully audited.
- JavaScript syntax check passed for the backup preview. These are branch-only edits; no SQL was executed and no live Supabase settings or data were changed.
