# Retag Chat — production readiness review

Updated: 2026-12-13

## Scope
This review is based on the repository's current `main` branch files `index.html`, `supabase_setup.sql`, and `RETAg_IMPLEMENTATION_CHECKPOINT.md`. It is a repository review only. No Supabase project was accessed, no SQL was executed, and no live data or settings were changed.

## Verified state on main
- `index.html` is a browser-only prototype. Chat and profile state is stored in browser `localStorage`.
- The page does not initialize Supabase or provide a real sign-up/sign-in/session flow.
- Sample conversations are seeded in the page and are local demo data, not conversations delivered to other users.
- The AI screen itself labels the feature as a demo and says it is not connected to a live service.
- Calls, updates, and communities are prototype screens, not connected services.
- `supabase_setup.sql` creates a broad authenticated profile SELECT policy with `using (true)`.
- The same SQL restricts image reads to the uploader's own UID folder. That does not yet authorize a conversation recipient to read an image sent by another user.
- The checkpoint document already warns against replacing the live page with an account gate before per-account data isolation and backend readiness are established.

## Production blockers
1. **Account isolation:** migrate or isolate existing local demo data before introducing authentication. A shared browser must never display one signed-in user's private chat data to another.
2. **Profile privacy:** replace broad profile row access with a deliberately limited public-profile design. Private fields must not become readable merely because a user is authenticated.
3. **Message authorization:** verify sender/recipient constraints and update/delete rules against the actual deployed schema and all existing RLS policies. PostgreSQL permissive policies can combine, so adding a restrictive-looking policy is not enough if older permissive policies remain.
4. **Private media:** design and test recipient-authorized reads for private attachments. Do not make the bucket public as a workaround.
5. **Live project inventory:** inspect the deployed tables, columns, constraints, grants, triggers, Storage policies, functions, and Realtime configuration before applying migrations.
6. **Acceptance tests:** test with at least two separate accounts and a third unauthorized account, including same-device account switching and a second device.

## Safe implementation order
1. Run the read-only Supabase inventory against the intended project after an authorized project owner opens the SQL editor. Review the output without exposing keys or personal records.
2. Resolve schema and policy differences; prepare a migration with explicit rollback notes.
3. Implement Supabase Auth and per-user data isolation in a separate reviewed change.
4. Implement private text messaging and Realtime; verify authorization with two accounts.
5. Implement private media access only after recipient authorization is proven.
6. Add other modules (status, groups, calls, backup, and AI) as independent tested features.
7. Package for Android only after the web app's real account and messaging flows pass acceptance tests.

## Do not do
- Do not place a Supabase service-role key or any secret key in browser code.
- Do not run draft migrations against production before inspecting the live schema and policies.
- Do not make Storage public to hide authorization problems.
- Do not claim that demo contacts, messages, AI, calls, or tabs are live services.
- Do not merge the experimental preview pages wholesale into production; they are isolated previews and have not passed live Supabase integration tests.

## Current decision
Keep the current `main/index.html` intact until the backend inventory and account-isolation plan are complete. This avoids presenting an unverified login flow as secure or risking existing local demo data. The next meaningful production change should be a reviewed, narrowly scoped authentication-and-isolation implementation, not a cosmetic merge of preview files.
