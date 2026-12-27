# Documents, purpose and consent backend (migration 020)

The Flutter form now loads these options and the published consent version.
Admin > Setup edits documents and purposes and publishes both consent texts atomically
through migration 021. Apply migrations 020 and 021 before using these screens. Existing requests keep their original consent data; their new
fields remain empty until a valid resubmission.

## Apply to a development project

From the project folder, after checking which Supabase project is linked:

```powershell
supabase db push
supabase functions deploy student-submit-request
```

Migration: `supabase/migrations/202612210020_documents_purpose_terms.sql`.
The status endpoint needs no redeployment: it already forwards the SQL response.

## Form API

Read active `document_types` and `clearance_purposes`, ordered by `sort_order,id`.
Read `app_settings` key `current_consent_version` (JSON string, initially `v1`),
then key `consent_texts:<version>` (JSON object with `terms` and `privacy`).
Anonymous reads of settings reveal only these consent keys.

Keep the existing verified-email flow. Add these fields inside `details` in the
`student-submit-request` body (also required when resubmitting with `request_id`):

```json
{
  "document_type_ids": ["UUID from document_types"],
  "purpose_id": "UUID from clearance_purposes",
  "purpose_other_text": "Required when requires_other_text is true",
  "privacy_consent": true,
  "privacy_notice_version": "v1",
  "terms_version": "v1"
}
```

The existing privacy checkbox field now means acceptance of BOTH displayed texts.
The database sets `consented_at`; the client cannot choose that time. A changed
published version requires re-reading and accepting the current texts. Failed
submissions roll back the request, its notifications, and token consumption.
Regular FHE students still receive `not_required` without creating a request.

Registrar queues/review, executive detail, signatory history and reference lookup
return `documents` (array of `document_type_id` and `label`), `purpose_id`,
`purpose_label`, `purpose_other_text`, `terms_version`, `privacy_notice_version`,
`privacy_consent`, and `consented_at`. Direct staff queries may select the new
request columns and embed `request_documents(document_type_id,label)` under the
existing request access rules. These fields appear in request details, Check Status and request-list CSV exports.

## Admin edits

Signed-in Admins who completed password setup can edit the two option tables.
Use `is_active=false` to retire used options; foreign keys prevent deleting them.
Request records snapshot labels, so renaming an option preserves older records.
The seeded document/purpose labels and consent texts are placeholders for school
review and replacement before launch.

To publish updated texts, insert an app_settings row such as:

- key: `consent_texts:v2`
- value: `{"terms":"School-approved terms...","privacy":"School-approved privacy..."}`

Then update `current_consent_version` to the JSON string `"v2"`.
Published text cannot be overwritten. Both texts share one version, and earlier
versions remain readable. Include the non-transferable clearance/QR notice in
terms and academic standing information in the privacy notice.

## Test

With an isolated local PostgreSQL server on port 55439 (never production):

```powershell
python supabase/tests/run_schema_checks.py --port 55439
flutter analyze
```

The Python runner creates and removes its own throwaway database, applies all
migrations, and checks permissions and workflows. New checks cover empty/inactive
documents, duplicate selections, missing purpose, blank Other, missing consent,
stale terms, rollback, historical labels, staff/reference responses, resubmission,
and notification privacy.

On a development deployment, verify an email and submit through the API with the
fields above. Check that missing documents, missing purpose, unchecked consent,
and old versions fail. Submit successfully, inspect staff detail and reference
lookup, and confirm email/push/bell messages contain no document, purpose, or
consent text. Verify a non-Admin cannot change options or publish consent texts.

## UI verification

Run `flutter analyze` and `flutter test test/request_choices_test.dart test/student_flow_test.dart test/role_navigation_test.dart`.
Start the configured website with `flutter run -d chrome --web-port=7357 --dart-define-from-file=env/web.json`.
In Admin > Setup, add and rename document/purpose options, retire one, and publish
both texts with a fresh version. Cancel publication once and verify nothing changes.
On the student form, select multiple documents, choose Other and supply an explanation,
read both notices and accept both checkboxes. Missing selections or consent must block
submission. Confirm selected labels on Check Status and role-appropriate request details,
and check the two extra request CSV columns. Renaming or retiring a choice must keep
older request labels. Repeat on a phone-width viewport and resubmit a rejected request.
The seeded school text and option labels require school review before public use.
