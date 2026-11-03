# Privacy, CSV exports and completed QR

No new database migration is needed. The existing consent fields and Row Level
Security rules are used. Consent is mandatory for submissions and resubmissions;
it starts unchecked. The completed QR contains only the request reference code.

Admin and Registrar homes both have **Executive analytics** and **Request lists & CSV**.
Choose an academic term, then **Export CSV**. Analytics exports term totals,
program counts, reasons and destination mapping in one file. Request exports
include every page for the selected term, including completed and rejected requests.
Birthdates, email addresses and written survey answers are excluded from exports.
Files use UTF-8 and spreadsheet-safe escaping. Export uses the native share sheet:
choose a file-saving or sharing app available on the phone. Canceling closes the sheet.

The sharing package follows the [share_plus documentation](https://pub.dev/packages/share_plus/versions/11.1.0).

## Run and check

From the project folder, with an Android emulator running or phone connected:

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

1. Open the student request form. Complete the fields and leave consent unchecked.
   Submit: the form must show the consent error. Read the notice and check consent:
   the error clears, and submission is allowed when all other fields are valid.
2. Check a completed request using Student ID and birthdate. Confirm the reference,
   completion date and QR appear. Scan with another phone: the text must equal the
   displayed reference code. An unfinished request must have no QR.
3. Sign in as Registrar, open Executive analytics, choose a term, and export.
   Open the file in a spreadsheet and compare its counts with the displayed term.
4. Open Request lists & CSV, choose a term, and export. Check the reference codes,
   statuses and dates. With over 100 requests, confirm the file includes later pages.
5. Repeat both exports as Admin. Signatory and signed-out users must have no access.
6. Interrupt the connection while fetching a request export: an inline error and
   Retry CSV export button should appear. The export button is disabled while busy.

Native Android/iOS sharing needs a full app restart after adding the plugin.
