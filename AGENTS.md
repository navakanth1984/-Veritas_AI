# AGENTS.md — Veritas_AI

> AI-powered verification application — Dart / Flutter

---

## Project Overview

Veritas_AI is a Dart/Flutter application for AI-assisted verification and validation.
Given the repo name ("Veritas" = truth/accuracy in Latin) and the Dart stack, this is
likely a mobile or cross-platform app that uses AI for fact-checking, content
verification, or authenticity assessment.

---

## Tech Stack

- **Language**: Dart
- **Framework**: Flutter (cross-platform — Android, iOS, Web, Desktop)
- **Package manager**: `pub` (dart pub / flutter pub)
- **Build**: `pubspec.yaml` (Flutter project root)

---

## Project Conventions

### Flutter Structure (standard)

```
lib/              Main Dart source code
  main.dart       App entry point
  screens/        Screen-level widgets
  widgets/        Reusable UI widgets
  services/       API, AI, and data services
  models/         Data models
  utils/          Utilities and helpers
  providers/      State management (Provider / Riverpod / Bloc)
assets/           Images, fonts, local data
test/             Unit and widget tests
android/          Android platform config
ios/              iOS platform config
web/              Web platform config
pubspec.yaml      Dependencies and assets declaration
```

---

## Dart / Flutter Rules

### Code Style
- Follow official Dart style guide and `dart format` conventions.
- All files formatted with `dart format .` before commit.
- Use `analysis_options.yaml` linting rules — zero lint warnings on PR.
- Prefer `const` constructors wherever possible (performance critical in Flutter).
- Widget build methods should be pure — no side effects inside `build()`.

### State Management
- Identify state management approach from existing code before adding new state.
- Do NOT mix state management patterns (e.g., Riverpod + Bloc in same feature).
- Keep business logic OUT of widgets — use services or providers.

### AI Integration
- AI service calls go in `lib/services/` — never call AI APIs directly from widgets.
- Model responses must be typed with Dart classes — no `dynamic` or `Map<String, dynamic>` 
  leaking into UI code.
- Handle loading, success, and error states explicitly for all AI operations.

### Assets
- All new assets (images, fonts) must be declared in `pubspec.yaml` under `flutter: assets:`.
- Use `AssetImage` or `Image.asset()` — never hardcode asset paths as strings in widgets.

---

## Build & Run

```bash
# Get dependencies
flutter pub get

# Run on connected device / emulator
flutter run

# Run tests
flutter test

# Build APK (Android)
flutter build apk --release

# Build iOS
flutter build ios --release

# Format code
dart format .

# Analyze (lint)
flutter analyze
```

---

## Testing

- Widget tests in `test/` for all screen-level widgets.
- Unit tests for all service and model logic.
- Run `flutter test` before every PR.
- AI service calls should be mocked in tests — no live API calls in test suite.

---

## Jules-Specific Guidance

- Run `flutter pub get` before any code changes to ensure dependencies are resolved.
- Always run `dart format .` and `flutter analyze` — fix all warnings before submitting PR.
- If `pubspec.yaml` is changed (new dependency), run `flutter pub get` and commit `pubspec.lock`.
- The app name is `Veritas_AI` — preserve this in `pubspec.yaml` and app config files.
- Do not add platform-specific code (Android/iOS native) without checking if a Flutter
  plugin already handles it.
- For AI-related features: typed service layer in `lib/services/`, typed models in
  `lib/models/` — this is non-negotiable.
- Since this is an AI verification app, accuracy and transparency of AI outputs is
  a product requirement — never suppress confidence scores or uncertainty signals in the UI.
