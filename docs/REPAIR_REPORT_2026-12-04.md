# Repair report 2026-12-04 (corrected)

The earlier version of this report said the repair left 116 passing tests and a fixed Flutter build.
A review of the archive found that some of those claims did not match the files, and a few changes
made things worse. This version describes what was checked and what was fixed afterwards.

## Problems found in the archive
1. `evox_app/pubspec.yaml` was downgraded (`flutter_contacts <2.2.0`, `record ^5`) while the code uses the
   `flutter_contacts` 2.3 API (`FlutterContacts.permissions`, `ContactProperty`). `flutter_lints` was removed
   although `analysis_options.yaml` includes it. Both would break `flutter analyze`.
2. `evox_app/lib/main.dart` ignored the server address saved on the login screen.
3. `evox_app/test/widget_test.dart` looked for the text "Authorized Email Access Required", which exists nowhere
   in the app, and used the real secure-storage plugin. It could not pass.
4. `backend/app/core/config.py` got insecure defaults (a built-in JWT secret and owner password, no length checks).
5. `backend/app/schemas.py` lost e-mail format checks, and the admin `status` accepted any text.
6. `backend/requirements.txt` added `python-jose` (not used) and `python-multipart` (not needed).
7. `admin_management_panel.dart` is not used by the app and calls endpoints the server does not have.

## Fixed
Items 1 to 6 were restored to the versions that passed CI. Item 7 is excluded from analysis, not deleted.
The contact-search fix (`evox-contact-fix`) is now merged, and a leaked leading "thought" line is removed from AI replies.

## Not verified here
No Flutter SDK and no network were available while preparing the fix: run the GitHub Actions build to confirm.
