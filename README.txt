HOUSEHOLD FLOAT — Version 3 (multiple private floats and receipt photographs)

Use this version instead of V1/V2. setup.sql is for a NEW, empty Supabase project.
If V2 SQL has already run successfully, run ONLY upgrade-v2-receipts.sql instead.
If V1 SQL has already been run, stop: a migration is required to preserve data.

One app, one database, multiple named expense accounts. All administrators can
see and manage every account; carers can see only accounts explicitly assigned
to them. Each account begins at £0 and has its own balance and immutable ledger.

1. Create a free Supabase project. Keep the database password private.
   Enable Data API; leave automatic API table grants off; enable automatic RLS.
2. In SQL Editor > New query paste all of setup.sql. Save it as Household Float
   V3 Setup and run it ONCE. Check that it finishes successfully.
3. Disable public signups in Authentication settings. In Authentication > Users
   > Add user > Create new user, create separate login accounts for the two
   administrators and each carer. Use strong unique passwords and verified email
   addresses. Share credentials privately; never add passwords or personal data
   to GitHub. Use Auto Confirm User if offered and the email has been verified.
4. In SQL Editor run the following with the two administrators' real login emails
   (do not paste passwords here). Adjust the names if needed:

   insert into public.float_members (user_id, display_name, role)
   select u.id, v.display_name, 'admin'
   from auth.users u
   join (values
     ('your-email@example.com', 'Administrator 1'),
     ('julie-email@example.com', 'Julie')
   ) as v(email, display_name) on lower(u.email)=lower(v.email);

   Verify exactly two rows were added using:
   select display_name, role from public.float_members;
   Carers are assigned from the app itself, not via this SQL.
5. Find the project URL and publishable API key via Connect or Settings > API Keys.
   Edit website/config.js with the URL and publishable key (legacy anon key also
   works). NEVER use a secret/service_role key or database password in the app.
6. Create a GitHub repository called household-float. Upload ONLY the contents
   of website/ into the root. Settings > Pages > Deploy from a branch > main >
   /(root) > Save. The website code is public if using free GitHub Pages, but the
   database is protected by login and row-level security.
7. Sign in as an administrator. Click Create new expense account, enter a name,
   then select the new account. In Account settings and carer access, grant
   access by entering the carer's name and existing Supabase login email. You
   can assign several carers to an account, rename it, or remove access.
   Use Add money to the float to record transfers. No real money moves in the app.
8. TEST BEFORE using real records. Create two separate test accounts and two
   carer logins. Assign a different carer to each. Add £1 to A and £2 to B as
   admin; confirm each sees only their own account and its correct balance.
   In A enter a £0.25 expense as its carer: A should become £0.75, B stay £2.
   Confirm carers cannot top up, reverse, create accounts, assign other users,
   or query another account's ledger by its ID. Check signed-out API requests
   cannot read any data. Confirm both admins see all accounts. Revoke one carer's
   access, refresh and verify they can no longer read/write the removed account.
   Reverse test transactions as admin, keeping the audit trail. Use fresh named
   accounts for real floats; enter £100 for the actual transfer, not as a test.
9. Send the HTTPS link to each carer. Add to Home screen in Android Chrome or
   iPhone Safari. Internet connection required. Sign out on shared devices.
   Administrators can export each account's CSV and store it securely.

Notes: No direct edits or deletions of ledger entries; admin reversals preserve
history. Negative balances are allowed to reflect real overspending. A £20
on-screen warning is included. No automatic email alerts or bank connection. Receipt photos are optional.
One JPEG per expense; resized in the browser, max 3 MB stored. Photos are private
and linked by transaction ID. Carers may attach to their own expenses; admins
may attach to any expense. No in-app deletion or replacement. An upload failure
will not undo the expense: use Attach receipt in its history to retry. CSV
contains receipt identifiers, not image files; back up photos separately.
Before real use, upload a test photo, open as both administrators and the
assigned carer, then attempt read/upload from a different carer and signed-out
session (must fail). Verify revocation, retry after failed upload, and denial
of overwrite/delete. Test camera/gallery and receipt readability on actual phones. Carer logins still need to be created in Supabase; account
creation/renaming and assignment/revocation are in-app. Removing access does
not erase previous transactions. Avoid medical information, bank credentials,
and other unnecessary personal data. Keep regular backups. Free projects may
pause after inactivity. JavaScript syntax checked; live database behaviour and
permissions have not yet been tested. Complete the tests before real use.
