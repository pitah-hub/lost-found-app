# Copilot Instructions for Find It Project

## Project Overview
This project is a trust-based campus lost and found application built using Flutter. It integrates various Firebase services for authentication, data storage, and messaging.

## Architecture
- **Main Components**: The project is structured around features, with each feature encapsulated in its own directory under `lib/features/`. Key features include authentication, item management, and chat functionality.
- **State Management**: The project uses `flutter_riverpod` for state management, allowing for a reactive programming model.
- **Data Flow**: Data is primarily managed through Firestore, with repositories defined for each feature to abstract data access.

## Developer Workflows
- **Building the Project**: Use the following command to build the project:
  ```bash
  flutter build
  ```
- **Running Tests**: To run tests, use:
  ```bash
  flutter test
  ```
- **Debugging**: Use the following command to start debugging:
  ```bash
  flutter run --debug
  ```

## Project Conventions
- **File Structure**: Each feature has its own directory under `lib/features/`, containing subdirectories for presentation, data, and domain layers.
- **Naming Conventions**: Use camelCase for variable and method names, and PascalCase for class names.

## Integration Points
- **Firebase Services**: The project integrates with Firebase for authentication, Firestore for data storage, and Cloud Functions for backend logic. Ensure that the Firebase project is correctly configured in `firebase.json`.
- **External Dependencies**: Key dependencies include:
  - `firebase_auth`
  - `cloud_firestore`
  - `firebase_messaging`

## Communication Patterns
- **Cross-Component Communication**: Components communicate through Riverpod providers, allowing for a decoupled architecture. For example, the `firestoreProvider` is used to access Firestore instances across different widgets.

## Example Patterns
- **Using Providers**: To access Firestore in a widget:
  ```dart
  final firestore = ref.read(firestoreProvider);
  ```
- **FutureBuilder for Async Data**: Use `FutureBuilder` to handle asynchronous data loading in the UI:
  ```dart
  FutureBuilder<DataType>(
    future: fetchData(),
    builder: (context, snapshot) {
      // Handle loading and error states
    },
  );
  ```

## Conclusion
These instructions should help AI agents understand the structure and workflows of the Find It project, enabling them to assist effectively in development tasks.