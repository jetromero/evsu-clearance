# Optional staff profile photos

Apply this database update before running the updated app:

1. In Supabase, open **SQL Editor** and create a new query.
2. Copy all of `supabase/migrations/202611120016_profile_photos.sql` into it.
3. Click **Run** once, after migrations 001–015. This creates a private
   `staff-photos` bucket and the narrow photo permissions. No new secret or Edge
   Function is required. Existing password and clearance functions stay unchanged.
4. In the project terminal run:

   ```powershell
   flutter pub get
   dart run tool/prepare_public_config.dart
   flutter analyze
   flutter test test/profile_photo_test.dart
   flutter run --dart-define-from-file=.dart_tool/public_config.json
   ```

Use a fresh staff account to test onboarding. Existing staff who already finished
password setup are marked as prompted by the migration and will not be interrupted.
Existing accounts still required to change their password will receive the prompt.

The password-change flow still signs the person out. After they sign in with their
new password, the bottom sheet offers **Choose photo** and **Skip**. The database
claims the prompt once before display, so it cannot repeat across restarts or
devices. Closing it with Android Back also counts as shown. Cancelling the gallery
or crop returns to the prompt; failed uploads show retry instructions and allow Skip.
No photo is required to use the app.

From the account avatar, open **Profile** to change or remove a photo anytime.
The gallery opens a square cropping sheet, then the app removes image metadata and
creates a 512×512 JPEG under 300KB. Choose a JPEG or PNG photo; test the real gallery
and cropping on an Android phone and an iPhone. This feature uses no camera access.
Android interrupted-picker recovery is attempted the next time Choose/Change photo
is pressed. An interrupted onboarding prompt itself is not repeated.

Photos use private signed links valid for five minutes; visible avatars refresh
their link every four minutes. Only the owner and Admin/Registrar can read them.
Other signatories cannot read other people's photos. Student views do not use photos.
An already-issued link may remain valid until expiry after logout/deactivation;
there is no public bucket URL. The app clears its URL providers on logout.

Admin > Staff > tap a person > **Remove photo** allows removal with confirmation.
Admins cannot upload a photo for someone else. Staff account creation has no photo
field. A removed photo does not make the one-time prompt reappear.

For testing:

- Confirm no prompt appears before the forced password change or on its sign-out screen.
- Skip, restart, and sign in again: no repeat prompt.
- With a second fresh account, cancel the gallery/crop, then choose and save a photo.
- Test a failed/offline upload, Retry, and Skip; try double tapping while saving.
- Check the avatar and Profile after saving, changing, and removing a photo.
- As Admin remove another person's photo; their avatar falls back after refresh.
- Confirm account creation, password resets, role tabs and clearance actions still work.

Automated database checks use an isolated local PostgreSQL cluster with a Storage
schema stub. They validate SQL permissions and one-time claims, not real file upload,
MIME/size checks, or signed-link delivery; those require the phone/Supabase tests above.
