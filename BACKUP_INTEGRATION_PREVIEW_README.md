# Retag Chat — backup login/settings preview pair

Two isolated development pages have been added:

- `account_backup_integration_preview.html`: email/password sign-in, optional backup detection, restore offer only when a backup metadata row exists, "Not now", and a persistent backup/settings entry.
- `index_backup_integration_preview.html`: a copy of the current app interface with a new backup entry inside Settings. It opens `backup_preview.html`.

The original `account_preview.html` and `index.html` are intentionally untouched. This keeps the current app stable while the new flow is reviewed.

## Test expectations
1. Sign in with an account that has no `chat_backups` row: no restore prompt should appear.
2. Sign in with an account that has a backup metadata row: the optional prompt should appear.
3. Choose "Not now": the session remains signed in and the app can be opened.
4. From the app preview Settings, open the backup page later.
5. Test a wrong passphrase, an unavailable backup file, and a second account that must not see the first account's backups.

## Limitations
- JavaScript syntax was checked, but no real Supabase login or two-account test was run.
- The flow requires the reviewed backup SQL and private Storage setup; neither was applied.
- Backup contents are currently text-only. Restore writes to a private archive, not live chats.
- The original app navigation is not yet switched to these preview pages. Do not publish this as production functionality.
