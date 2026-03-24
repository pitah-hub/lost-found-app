<<<<<<< HEAD
# find_it

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Cloudinary Image Upload Setup

Image upload for report photos now uses Cloudinary unsigned upload.

Required Cloudinary settings:
- `CLOUDINARY_CLOUD_NAME`
- `CLOUDINARY_UPLOAD_PRESET` (unsigned preset)
- Optional: `CLOUDINARY_UPLOAD_FOLDER`

Run locally with defines:

```powershell
flutter run `
  --dart-define=CLOUDINARY_CLOUD_NAME=your_cloud_name `
  --dart-define=CLOUDINARY_UPLOAD_PRESET=your_unsigned_preset `
  --dart-define=CLOUDINARY_UPLOAD_FOLDER=find_it/reports
```

Build APK with defines:

```powershell
flutter build apk `
  --dart-define=CLOUDINARY_CLOUD_NAME=your_cloud_name `
  --dart-define=CLOUDINARY_UPLOAD_PRESET=your_unsigned_preset `
  --dart-define=CLOUDINARY_UPLOAD_FOLDER=find_it/reports
```

=======
# lost-found-app
A trust based mobile app for tracking lost and found items in university
>>>>>>> 90152caae819cde212ca804d3004c11889b9e4b6
