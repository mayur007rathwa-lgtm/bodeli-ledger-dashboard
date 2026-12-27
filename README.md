# Bodeli Division Ledger Dashboard

Consumer ledger dashboard for MGVCL, Baroda O&M Circle, Bodeli O&M Division.

**Open the dashboard:** https://mayur007rathwa-lgtm.github.io/bodeli-ledger-dashboard/

## How to use

1. Open the dashboard and press **Upload LDG text file** (or drag and drop the file).
   Use the ledger text export, for example `034LDG102026.txt` (`|` separated, with the header row).
   Several subdivision files can be chosen together.
2. Search by consumer number, name or village, or by meter number.
3. Filter with the ▾ buttons (Excel style multi-select). Connection Date and PDC Date are grouped by month.
4. Press a Tariff card to filter the Consumer List by that tariff.
5. Export the filtered list with **Export Excel** (.xlsx, full list) or **Export PDF** (first 3,000 rows).

## Data privacy

The page contains no consumer data. The uploaded file is read only inside your own browser
and is never sent to any server or saved anywhere.

## Import DC order

DC Order tab → **📥 Import DC order**: Excel / CSV, pasted numbers, a photo (camera or gallery) or a PDF.
Only the consumer number is read; the name, meter and Pending Arrears come from the dashboard. Photos and scanned PDFs are
read inside the browser by `dc-ocr.js` with the files in `vendor/`, and are not sent anywhere.

## Offline use

Download `index.html` from the latest release and open it in Chrome or Edge.

## Division master file (Supabase)

The Division admin signs in on the website and uploads the latest LDG text files. They are
stored in a private Supabase Storage bucket (`ledger`), and every signed-in viewer sees them
without uploading. Only the used columns are stored, gzip compressed.

1. Create a free Supabase project. In Authentication, turn off new user sign ups.
2. Add users in Authentication > Users (the admin login and the viewer logins, auto confirmed).
3. Put the admin email in `supabase/setup.sql` and run it in the SQL Editor.
4. Put the Project URL and the anon / publishable key in `BD_SUPABASE_URL` and
   `BD_SUPABASE_KEY` near the top of `index.html`. The anon key is meant to be public;
   the storage policies protect the data.

## SDN wise logins and Division admins

Run `supabase/sdn-users.sql` once (after `setup.sql`). Sign in is needed to see data: the server gives each SDN login only its own SDN files (`sdn/<SDN>/…` in the bucket).

- **SDN login**: sees only the SDN(s) given to that login, enforced by the Storage rule.
- **Division admin**: sees every SDN, uploads the master, payment and adjustment files, and gets the
  SDN of each login is set in the bd_users table (Supabase Table Editor).
- Logins are made in Supabase > Authentication > Users.

## Staff mobile link from the Division admin

Run `supabase/admin-staff-link.sql` once (after `staff-link.sql`, `sdn-users.sql` and `dc-history.sql`). The Division
admin can then make, send and stop the staff mobile link of any SDN's DC order in DC Report. The link still belongs to
the SDN login, so staff remarks reach both the SDN and the Division admin. DC History shows who made or stopped it.

## Login Activity

Run `supabase/login-log.sql` once (after `sdn-users.sql`). Each login with a password is then saved with its date, time
and device. The Division admin sees the date-wise record in ☰ > Login Activity and can download it in Excel. No login can
change or delete it.
