# QR and claiming screens

Apply migration 026 and deploy the updated `request-attachments` function first,
as described in [backend setup](completion_and_claiming_setup.md). Existing PIN
email configuration and `request-approval-pin` must also be deployed.

Run the website:

```powershell
flutter run -d chrome --dart-define-from-file=env/web.json
```

1. Check a Completed request with all approvals and no open holds. Its dark QR
   card must show the reference, completion date and non-transferable notice.
   Download QR: a PNG downloads on web. Scan that PNG and confirm its entire
   payload is only the reference. Pending or blocked requests must have no QR.
2. On Android (`flutter run --dart-define-from-file=env/web.json` with your device
   connected), Download QR opens the system share sheet. Save/share the PNG using
   an installed target. Check its quiet border and scan it successfully.
3. Under Someone else will claim, submit an empty comment: required error. Enter
   instructions, select a JPG/PNG/PDF, remove the selection and pick again. Save;
   check progress, the saved comment and attachment. Use a combined PDF or another
   comment for the second document. Try a file over 5 MB and a renamed invalid
   file; the server must reject it. Leave an unsaved form with Back and check the
   discard confirmation. After release the form must disappear on status refresh.
4. As Registrar and Admin, open Requests and select the Verify QR toolbar icon.
   Type a reference and verify; check student name, status, completion date,
   approvers and claim instructions. Refresh and browser Back/Forward must work.
   Admin has no Release button. An ordinary signatory cannot retrieve QR details;
   an active Registrar release delegate can use its own QR route. See
   [the migration 037 test steps](release_pin_repair.md).
5. Scan a QR using the camera. Accept camera permission, then test denied camera
   permission. Manual reference entry must work in both cases. Browser camera
   access requires HTTPS or localhost; unsupported platforms use manual entry.
6. Open a claim attachment. Images should preview with zoom; PDFs have an Open
   file in viewer action. Wait for URL expiry and reopen to get a fresh URL.
   Expired/deleted files show an unavailable label without losing the comment.
7. Release as Registrar (or its active release delegate): enter claimant name, record whether ID was checked, add an optional
   note, confirm and enter the emailed PIN. Test cancellation, wrong PIN and
   expiry. Success refreshes to Already released, with no Release button. Repeat
   from another tab: the server rejects a second release.
8. Check widths of 360, 840 and 1920 pixels and larger text settings. Verify
   lists/CSV still contain no claim comments or attachment details.

Automated checks:

```powershell
flutter analyze
flutter test test/qr_claiming_test.dart test/attachments_section_test.dart test/approval_pin_sheet_test.dart
flutter build web --debug --dart-define-from-file=env/web.json
```

The scanner dependency handles supported web/mobile cameras. This workspace can
compile web and run widget tests; real camera permissions, hosted Storage/email,
and Android share destinations require the manual tests above.
