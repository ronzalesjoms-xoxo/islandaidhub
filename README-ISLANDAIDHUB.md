Island AidHub — quick run & setup

What I changed

- Implemented Home, Application, Track, and Chat screens in `lib/main.dart`.
- Added a storage abstraction that uses Firestore when Firebase initializes, otherwise falls back to SharedPreferences.
- Added `.env.example` (copy to `.env` and fill keys if you plan to enable AI).
- Scaffolding for AI is under `lib/services/ai_service.dart` (currently returns canned replies).

Run locally (Windows)

1. Open PowerShell and change to the project folder:

```powershell
Set-Location -Path "C:\Users\user\flutter\island_aidhub"
flutter pub get
flutter devices
flutter run -d windows   # or flutter run -d <deviceId>
```

If you run on Android device

- Make sure USB debugging is enabled and the device is connected.
- Run `flutter devices` to find the device id, then `flutter run -d <device-id>`.

Firebase (optional — for Firestore persistence)

- Download `google-services.json` from your Firebase console and place it in `android/app/`.
- Add the Google services plugin to your project Gradle files (project-level and app-level) per Firebase docs.
- Rebuild: `flutter clean && flutter pub get && flutter run -d <device-id>`.

Notes about AI chat

- The app currently uses a keyword-based guard to restrict chat to humanitarian-aid topics.
- To enable real AI:
  1. Add an API key to `.env` (see `.env.example`).
  2. Implement or configure a provider in `lib/services/ai_service.dart`.

Assets / Logos

- The app currently shows a generated placeholder logo in the Home screen.
- To use real logos, add files under `assets/` (for example `assets/logo.png` and `assets/guimaras.png`) and add them to `pubspec.yaml` under `flutter:
assets:`. Then run `flutter pub get`.

If you want, I can:

- Add placeholder image files into `assets/` and update `pubspec.yaml`.
- Add Gradle plugin changes for Firebase (I can prepare the edits but I won’t add google-services.json).
- Wire AI service to call OpenAI/Google once you provide API keys.
