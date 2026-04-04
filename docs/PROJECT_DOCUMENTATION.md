# Found It Project Documentation

## 1. Overview

Found It is a trust-based lost-and-found system for campus environments. The application centers on four product goals:

- Make it easy to report lost and found items.
- Improve recovery odds with automatic lost-to-found matching.
- Reduce fraud through claim verification, trust scoring, and admin review tools.
- Protect user privacy by separating sensitive account data and exact location data from public item views.

The repository contains a Flutter mobile app, Firebase backend configuration, Cloud Functions, and a static admin web app hosted through Firebase Hosting.

## 2. Technology Stack

### Mobile app

- Flutter
- Riverpod
- Firebase Auth
- Cloud Firestore
- Cloud Functions
- Firebase Messaging
- Flutter Local Notifications
- Google Maps Flutter
- Geolocator
- Image Picker
- Cloudinary unsigned uploads for report images

### Backend and hosting

- Firebase project configuration in `firebase.json`
- Firestore security rules in `firestore.rules`
- Storage security rules in `storage.rules`
- Firebase Cloud Functions for trust, claims, analytics, and automation
- Firebase Hosting for the admin portal

### Tests

- Flutter unit tests in `test/`
- Flutter integration tests in `integration_test/`
- Firestore rules tests in `functions/tests/`

## 3. Repository Layout

```text
.
|-- lib/                    Flutter application source
|   |-- app/                App shell, actions, providers
|   |-- core/               Shared theme and trust engine utilities
|   |-- features/
|       |-- auth/           Authentication repository layer
|       |-- claims/         Claim lifecycle models, auth, repository, use cases
|       |-- chat/           Chat entities and Firestore repositories
|       |-- items/          Item entities, repositories, privacy services
|       |-- matching/       Match scoring and match service
|       |-- notifications/  Push and local notification wiring
|       |-- shared/         Shared user/profile/device/privacy services
|       |-- trust/          Trust entities, repositories, local/functions services
|       |-- legal/          Legal copy and acceptance-related content
|       |-- presentation/   UI pages and widgets
|-- functions/              Firebase Cloud Functions
|-- admin-web/              Static admin portal hosted with Firebase Hosting
|-- test/                   Dart unit/widget tests
|-- integration_test/       Flutter integration tests
|-- firestore.rules         Firestore authorization and validation rules
|-- storage.rules           Firebase Storage rules
|-- firebase.json           Firebase services configuration
```

## 4. Application Entry Flow

The mobile app starts in [`lib/main.dart`](/c:/Users/user/Desktop/vs/lib/main.dart), where Firebase is initialized and background Firebase Messaging handling is registered. The app then launches [`LostFoundApp`](/c:/Users/user/Desktop/vs/lib/app/app.dart), which:

- Initializes local and push notifications when Firebase is available
- Requests notification, location, camera, photo, and storage permissions
- Watches Firebase Auth state
- Watches the current merged user profile
- Binds notification subscriptions to the active user and role
- Routes authenticated users to the home experience and unauthenticated users to login

Riverpod providers in [`lib/app/providers.dart`](/c:/Users/user/Desktop/vs/lib/app/providers.dart) expose Firebase clients, repositories, use cases, profile streams, item streams, claims streams, trust score streams, notification preferences, and app action helpers.

## 5. Main Product Features

### 5.1 Authentication and profiles

The auth layer is backed by Firebase Auth. Public profile data lives in `users/{uid}` and private account data lives in `users/{uid}/private/account`. The shared user document service merges these two sources for app consumption and also provides migration helpers for older public-only records.

Important profile concepts:

- `role`: `user` or `admin`
- `status`: used to allow or block account activity
- `trustScore`, `trustTier`, and trust metadata
- `isUniversityVerified`: used during onboarding and trust logic
- `notificationPrefs`: defaulted and stored privately

### 5.2 Reporting lost and found items

Item reporting is coordinated through [`lib/app/app_actions.dart`](/c:/Users/user/Desktop/vs/lib/app/app_actions.dart). When a user creates an item report, the app:

- Validates the current user session
- Normalizes category and searchable text metadata
- Generates privacy-safe public location fields
- Stores exact coordinates in `items/{itemId}/private/location`
- Stores public item fields in `items/{itemId}`
- Optionally uploads an image to Cloudinary
- Attempts best-effort smart matching immediately after the item is created

Found-item reports can include verification questions. The code currently enforces at least two verification questions when such questions are provided for found items.

### 5.3 Matching engine

The smart matching subsystem compares lost and found items using:

- Text similarity
- Category compatibility
- Color similarity
- Location similarity
- Time closeness
- Optional image/label similarity signals

Client-side matching logic lives in:

- [`lib/features/matching/data/services/smart_match_service.dart`](/c:/Users/user/Desktop/vs/lib/features/matching/data/services/smart_match_service.dart)
- [`lib/features/matching/data/services/smart_match_scorer.dart`](/c:/Users/user/Desktop/vs/lib/features/matching/data/services/smart_match_scorer.dart)

The repository also contains Cloud Functions that create or update `matchAlerts` records for stronger candidate pairs.

### 5.4 Claims and recovery workflow

Claims are represented in Firestore under `claims/{claimId}` with additional private review data under `claims/{claimId}/private/review`.

The claim lifecycle implemented across repositories, app actions, and Cloud Functions includes:

- Claim creation
- Finder or admin review
- Approval or rejection
- Chat enablement after approval
- Recovery confirmation / completion

Relevant client code:

- [`lib/features/claims/data/repositories/firebase_claim_repository.dart`](/c:/Users/user/Desktop/vs/lib/features/claims/data/repositories/firebase_claim_repository.dart)
- [`lib/app/app_actions.dart`](/c:/Users/user/Desktop/vs/lib/app/app_actions.dart)

Relevant backend callables:

- `createClaimRequest`
- `acceptClaimRequest`
- `rejectClaimRequest`
- `completeClaimRequest`
- `confirmClaimReturn`
- `adminApproveClaimRecovery`
- `adminReviewClaim`
- `setItemPendingForClaim`

### 5.5 Chat

Once a claim is approved, the app creates or reuses a chat record under `chats/{chatId}` with messages stored in `chats/{chatId}/messages/{messageId}` and presence/read state stored in `chats/{chatId}/readState/{uid}`.

The app supports:

- Sending messages
- Marking chats as read
- Typing indicators
- Online status updates
- Soft-deleting messages
- Reporting chat abuse

### 5.6 Trust system

Trust is a first-class concept throughout the codebase. It is computed both locally and through backend automation. The code references trust points, trust tiers, behavioral penalties, confidence-based review, and history tracking.

Trust-related code exists in:

- [`lib/core/trust/trust_score_engine.dart`](/c:/Users/user/Desktop/vs/lib/core/trust/trust_score_engine.dart)
- [`lib/features/trust/data/services/trust_score_engine.dart`](/c:/Users/user/Desktop/vs/lib/features/trust/data/services/trust_score_engine.dart)
- [`lib/features/trust/data/services/trust_functions_service.dart`](/c:/Users/user/Desktop/vs/lib/features/trust/data/services/trust_functions_service.dart)
- [`functions/index.js`](/c:/Users/user/Desktop/vs/functions/index.js)

Cloud Functions also react to trust logs and claim state changes to adjust trust-related records.

### 5.7 Notifications

[`lib/features/notifications/data/services/notification_service.dart`](/c:/Users/user/Desktop/vs/lib/features/notifications/data/services/notification_service.dart) handles:

- FCM token registration
- Local foreground notifications
- Real-time claim alerts
- Match alerts
- Admin alerts for suspicious accounts and pending trust requests
- Preference-aware notification gating based on private account settings

### 5.8 Privacy and sensitive data handling

Two major privacy controls are implemented:

1. User privacy
   Public profile data is separated from private account data using `users/{uid}` and `users/{uid}/private/account`.

2. Location privacy
   Exact coordinates are kept in `items/{itemId}/private/location`, while public item documents expose an obfuscated search circle using `publicLat`, `publicLng`, and `publicRadiusMeters`.

The admin-only privacy migration service can backfill legacy records into the current privacy model.

## 6. Data Model Summary

The codebase references these primary collections:

- `users`
- `items`
- `claims`
- `chats`
- `matchAlerts`
- `trustLogs`
- `trustRequests`
- `flaggedAccounts`
- `adminAuditLogs`
- `chatReports`

Common subcollections:

- `users/{uid}/private/account`
- `items/{itemId}/private/location`
- `claims/{claimId}/private/review`
- `chats/{chatId}/messages`
- `chats/{chatId}/readState`

### Item document themes

Common item fields include:

- `itemId`
- `title`
- `category`
- `categoryKey`
- `description`
- `type` (`lost` or `found`)
- `status`
- `reporterId`
- `publicLocationName`
- `locationZoneId`
- `locationBuildingId`
- `publicLat`, `publicLng`, `publicRadiusMeters`
- `verificationQuestions`
- `imageUrl`
- `matchAlgorithmVersion`
- `createdAt`

### Claim document themes

Common claim fields include:

- `claimId`
- `itemId`
- `claimantId`
- `finderId`
- `ownerId`
- `status`
- `attempts`
- `answerCount`
- `chatId`
- `confidenceScore`
- `reviewedAt`
- `reviewedBy`
- `createdAt`
- `updatedAt`

## 7. Security Rules

### Firestore

[`firestore.rules`](/c:/Users/user/Desktop/vs/firestore.rules) defines role-based and ownership-based access with notable protections:

- Signed-in access checks
- Admin detection via custom claims, user document role, and one hardcoded override UID
- Public user profile validation on create
- Restrictions preventing normal users from modifying role, trust, suspicious flags, and other sensitive fields
- Specialized trust lifecycle update validation
- Private account documents readable by admins or the owning user

Important implementation note:

- The rules include a hardcoded admin override UID. This is useful during development or bootstrap administration, but it should be reviewed carefully before production release.

### Storage

[`storage.rules`](/c:/Users/user/Desktop/vs/storage.rules) currently allows any signed-in user to read and write storage objects. If file uploads expand beyond the current Cloudinary flow, this is an area that may need tighter restriction.

## 8. Cloud Functions

The backend entrypoint is [`functions/index.js`](/c:/Users/user/Desktop/vs/functions/index.js). It exports callable APIs and Firestore triggers for business logic that should not depend entirely on the client.

### Callable functions present in the repository

- `createTrustLog`
- `refreshMyRoleClaims`
- `setItemPendingForClaim`
- `createClaimRequest`
- `confirmClaimReturn`
- `adminApproveClaimRecovery`
- `acceptClaimRequest`
- `rejectClaimRequest`
- `completeClaimRequest`
- `getAdminAnalytics`
- `adminReviewClaim`

### Firestore triggers present in the repository

- `onTrustLogCreated`
- `onClaimStatusUpdated`
- `onClaimCreated`
- `onItemCreated`
- `onChatMessageCreated`
- `onUserCreated`
- `onUserUpdated`

These functions support trust updates, analytics, notification side effects, claim automation, admin workflows, suspicious account handling, and role synchronization.

## 9. Admin Web Portal

The `admin-web/` folder contains a standalone Firebase-backed admin interface. It is served through Firebase Hosting according to [`firebase.json`](/c:/Users/user/Desktop/vs/firebase.json).

Documented admin capabilities include:

- Admin login gate
- Metrics dashboard
- Pending claims review
- Auto-refresh on Firestore changes
- Audit trail display
- Role promotion and demotion
- Bulk role operations with rollback
- Recent items and recent accounts tables

The admin web app uses the same Firebase project and database as the mobile app.

## 10. Configuration and Environment

### Firebase

The repository already contains Firebase wiring files:

- [`lib/firebase_options.dart`](/c:/Users/user/Desktop/vs/lib/firebase_options.dart)
- [`android/app/google-services.json`](/c:/Users/user/Desktop/vs/android/app/google-services.json)
- iOS Firebase identifiers referenced through the generated FlutterFire options

### Cloudinary

Image upload supports runtime configuration through Dart defines:

- `CLOUDINARY_CLOUD_NAME`
- `CLOUDINARY_UPLOAD_PRESET`
- `CLOUDINARY_UPLOAD_FOLDER`

The code also includes default Cloudinary values in [`lib/app/app_actions.dart`](/c:/Users/user/Desktop/vs/lib/app/app_actions.dart), so overrides are optional but recommended for environment-specific deployments.

### Matching fallback toggle

Client-side matching fallback is enabled by default through the `ENABLE_CLIENT_MATCH_FALLBACK` compile-time flag in the matching service.

## 11. Running the Project

### Mobile app

```powershell
flutter pub get
flutter run
```

### Mobile app with Cloudinary overrides

```powershell
flutter run `
  --dart-define=CLOUDINARY_CLOUD_NAME=your_cloud_name `
  --dart-define=CLOUDINARY_UPLOAD_PRESET=your_unsigned_preset `
  --dart-define=CLOUDINARY_UPLOAD_FOLDER=find_it/reports
```

### Admin portal locally

```powershell
cd admin-web
python -m http.server 8080
```

### Functions dependencies

```powershell
cd functions
npm install
```

## 12. Testing

### Flutter tests

```powershell
flutter test
```

Current tests include coverage for:

- Smart match scoring and summary generation
- Trust score logic
- Privacy helper behavior

### Integration tests

```powershell
flutter test integration_test
```

### Firestore rules tests

```powershell
cd functions
npm run test:rules
```

The functions package runs Firestore rules tests using the Firebase emulator.

## 13. Deployment

### Hosting

```powershell
firebase deploy --only hosting
```

This deploys the admin portal from `admin-web/`.

### Functions

```powershell
firebase deploy --only functions
```

### Full Firebase configuration

`firebase.json` defines:

- Firestore rules path
- Storage rules path
- Functions source directory
- Firestore emulator port
- Hosting public directory and SPA rewrite
- Generated FlutterFire platform mappings

## 14. Architecture Notes for Maintainers

- The app uses Riverpod for dependency wiring rather than a large service locator or Bloc setup.
- Business logic is split across repositories, use cases, app actions, and Cloud Functions; some flows still have both client-side and backend implementations for compatibility or fallback.
- The current codebase appears to be evolving from a simpler prototype into a more layered architecture, so some responsibilities overlap between legacy and newer paths.
- Documentation and onboarding should treat privacy, trust, and anti-fraud logic as core architecture concerns, not just feature details.

## 15. Recommended Onboarding Path

For a new contributor, the fastest way to understand the system is:

1. Read [`lib/main.dart`](/c:/Users/user/Desktop/vs/lib/main.dart) and [`lib/app/app.dart`](/c:/Users/user/Desktop/vs/lib/app/app.dart).
2. Read [`lib/app/providers.dart`](/c:/Users/user/Desktop/vs/lib/app/providers.dart) to understand dependency wiring.
3. Read [`lib/app/app_actions.dart`](/c:/Users/user/Desktop/vs/lib/app/app_actions.dart) for end-to-end user actions.
4. Review the item, claim, matching, notification, and trust feature folders.
5. Review [`functions/index.js`](/c:/Users/user/Desktop/vs/functions/index.js) and [`firestore.rules`](/c:/Users/user/Desktop/vs/firestore.rules) before changing backend behavior.

## 16. Documentation Scope

This document was generated from the repository structure and source code currently present in the project. It is intended to serve as a practical maintainer guide rather than a formal API contract, so collection fields and flows should still be validated against the latest running Firebase data when making production changes.
