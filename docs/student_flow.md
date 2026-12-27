# Student request and status screens

> Historical phase guide. Current requests require email-code verification and
> reference-only status lookup, with no birthdate. Follow [student identity setup](student_identity_setup.md)
> and the [current panel script](panel_test_script.md); obsolete RPCs below are not current entry points.

Students tap **I'm a Student** to request clearance, or **Check Status** to look up earlier requests. Neither screen asks them to create an account or sign in.

The app uses the existing `submit_clearance_request` and `get_student_clearance_history` database functions. It never reads student request tables directly. No new migration or Edge Function deployment is needed for this phase if the previous schema migrations are already applied.

## Prepare the dropdowns in Supabase

1. Confirm the app's `.env` contains your project's URL and public publishable/anon key. Keep the service-role key in Edge Functions only.
2. Open Supabase **Table Editor → departments**. Add your actual campus departments, with a unique uppercase `code`, `name`, and `is_active = true`. Leave generated IDs alone.
3. Open **programs**. Add each actual course/program with its uppercase `code`, `name`, `department_id` selected from departments, and `is_active = true`.
4. Open **academic_terms**. Add the real term's `code`, `name`, `starts_on`, and `ends_on`. Set `accepts_requests = true` for each term students may choose. Terms with this switched off are hidden from the request form.
5. The original migration already populated **student_types**, **reasons**, **positions**, and **clearance_steps**. Keep the applicable student types and reasons active. The app reads reason labels from these rows, and shows the custom-reason box when `requires_other_text = true`.
6. The server saves a copy of the configured signatory order with each submission. Status timelines show that saved order; changing the flow later does not rewrite an earlier request.

If departments/programs or an open term are missing, the app explains that requests are unavailable and disables submission. Status lookup still works for existing records, including records from closed terms.

The screen's data privacy notice is an initial project notice; the campus should supply its approved wording before public use. Consent is required and the database records the notice version `student-v1`.

## Run the app

Open PowerShell in the project folder:

```powershell
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run -d DEVICE_ID
```

Replace `DEVICE_ID` with the phone/emulator ID from `flutter devices`. With only one device, `flutter run` is enough. Stop and restart the app after changing `.env`.

## Test requests

1. Tap **I'm a Student**. Pick **Graduating**, **Graduated**, or **Undergrad - Returnee**. Fill in Student ID, full name, birthdate, email, program, and academic term. These statuses do not show an exit survey.
2. Leave a field empty or leave consent unchecked, then tap **Submit request**. The screen should explain what is missing without submitting.
3. Pick **Shiftee**. A reason is required. Pick **Other** and confirm an explanation is required. Pick a destination course different from the current program.
4. Pick **Transferee**. A reason is still required, but no destination course is requested. Switching status/reason clears survey fields that no longer apply.
5. Complete a request, check privacy consent, and submit. Save or copy the reference code. The Registrar must verify the request before signatories receive it.
6. Try submitting the same Student ID and academic term again while the first request is active. The server rejects another active request and points the student to Check Status. If the connection drops during submission, check status before retrying.
7. Pick **Regular non-graduating (FHE-covered)**. Confirm **Clearance not required** appears and no request is submitted.

## Test status

1. Tap **Check Status**. Enter the same Student ID and birthdate used for the request.
2. Confirm the timeline includes request submission, Registrar verification, every saved signatory, Registrar final confirmation, and Completed. Each step pairs an icon and label with its status color.
3. Before Registrar verification, the verification step is Pending and signatories are Not yet reached. After verification, only the current signatory should be Pending. The app displays what the server reports rather than advancing steps itself.
4. After actions are recorded by the existing workflow RPC or later staff screens, tap **Check Status** again to refresh. Expand **Request history** to see actions and remarks. Rejected requests show their rejection reason.
5. Confirm a completed request stays in the results with its reference code, completion date, and QR code. The QR contains only the reference code; it is not a public link to private details or a verification service.
6. Change either lookup field. Earlier results must disappear immediately. A wrong ID/birthdate returns a neutral “No matching requests found” message. Repeated checks are limited by the existing database function.

Earlier completed requests and newer requests appear separately, newest first. Student IDs and birthdates are kept in screen memory, never put in route URLs or written to app storage by this feature.

## Scope and checks

This phase adds student submission and status viewing. Staff approval screens, Firebase push registration/delivery, and a student correction/resubmission screen are later phases. The database already supports rejection resubmission without losing earlier approvals.

The request repository has an optional push-token provider ready for the notification phase. Until Firebase is configured, `device_push_token` is null; the app does not invent a device token or ask for notification permission.

Automated tests cover required fields/consent, conditional surveys, type switching, exemption, reference codes, safe lookup behavior, dynamic ordering, rejected/completed records, and date-picker bounds. Tests use fake student data and do not create live Supabase requests.
