# Firebase Setup Guide for Island AidHub

## Overview

The app uses a storage abstraction that automatically selects Firestore (if Firebase is configured) or falls back to SharedPreferences. To enable Firestore persistence, follow these steps.

## Android Setup

### 1. Download google-services.json

- Go to [Firebase Console](https://console.firebase.google.com/)
- Select your project
- Go to Project Settings → Android apps
- Download `google-services.json`
- Place it in `android/app/google-services.json`

### 2. Add Google Services Plugin

**Project-level** `android/build.gradle.kts`:

```kotlin
buildscript {
    dependencies {
        classpath("com.google.gms:google-services:4.3.15") // use latest stable
    }
}
```

**App-level** `android/app/build.gradle.kts`:

At the **bottom** of the file, after the `flutter` block, add:

```kotlin
apply plugin: 'com.google.gms.google-services'
```

Or in Kotlin DSL (preferred):

```kotlin
plugins {
    id("com.google.gms.google-services")
}
```

### 3. Rebuild

```powershell
flutter clean
flutter pub get
flutter run -d <device-id>
```

## iOS Setup (Optional)

- Download `GoogleService-Info.plist` from Firebase Console
- Add to Xcode project under `ios/Runner/`
- Follow Firebase iOS setup docs if targeting iOS

## Testing Firestore

1. Submit an application in the Apply tab
2. Go to Track tab and verify it appears
3. If Firebase is configured, data should appear in Firestore Console > applications collection
4. If not configured, data is stored locally in SharedPreferences (no server persistence)

## API Keys (.env)

Add to `.env` (create if missing; copy from `.env.example`):

```
OPENAI_API_KEY=<your-key>
GOOGLE_AI_KEY=<your-key>
```

These are loaded at startup and optional—the app works without them (uses canned AI replies).
