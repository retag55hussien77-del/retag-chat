# Retag Chat — account and backup integration preview

Status: isolated development preview only. This file does not replace `account_preview.html`, does not modify the production app, and is not wired into the existing `index.html` navigation.

## Included flow
- Email/password sign-in and account creation using the existing shared `retag-auth.js` client.
- After sign-in, checks whether the authenticated account has at least one row in `public.chat_backups`.
- Shows the optional restore offer only when a backup metadata row exists.
- "Not now" hides the offer and leaves the user signed in; the user can continue to the app.
- "Open backup" opens `backup_preview.html`.
- A persistent settings-style entry opens the backup page later, even when the initial offer was dismissed.
- Missing/unconfigured backup metadata does not block account sign-in and does not display a restore offer.

## Important limits
- The current backup page is still a text-only prototype.
- The restore target is a private archive, not live conversations.
- This preview depends on the backup SQL migration, private Storage bucket, effective RLS/Storage policies, and a real two-account test. Those database changes have not been applied.
- The existing `index.html` has not been changed. The new preview is not yet integrated into the production app's actual settings/navigation.
- Do not treat this as production-ready or publish it as the live app until schema/policy review and real-device testing are complete.
