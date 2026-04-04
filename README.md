# Found It

Found It is a trust-based campus lost and found platform built with Flutter, Firebase, and a lightweight admin web portal. It helps students report lost or found items, submit ownership claims, chat after approvals, receive match alerts, and manage privacy-sensitive data such as exact item coordinates and private account details.

The project includes:

- A Flutter mobile app in `lib/`
- Firebase Cloud Functions in `functions/`
- Firebase Hosting admin portal in `admin-web/`
- Firestore and Storage security rules at the repo root
- Unit and integration tests in `test/`, `integration_test/`, and `functions/tests/`

## Quick Start

1. Install Flutter and Firebase CLI.
2. Run `flutter pub get`.
3. Ensure Firebase config files are present:
   - `lib/firebase_options.dart`
   - `android/app/google-services.json`
4. Start the app:

```powershell
flutter run
```

Optional Cloudinary overrides for report image uploads:

```powershell
flutter run `
  --dart-define=CLOUDINARY_CLOUD_NAME=your_cloud_name `
  --dart-define=CLOUDINARY_UPLOAD_PRESET=your_unsigned_preset `
  --dart-define=CLOUDINARY_UPLOAD_FOLDER=find_it/reports
```

## Documentation

Full project documentation lives here:

- [docs/PROJECT_DOCUMENTATION.md](/c:/Users/user/Desktop/vs/docs/PROJECT_DOCUMENTATION.md)

## Common Commands

```powershell
flutter test
flutter test integration_test
cd functions
npm install
npm run test:rules
firebase deploy --only hosting
firebase deploy --only functions
```
