# Delokbase

![Delokbase — From photo to verified report](docs/thumbnail.jpg)

**From photo to verified report.** Visual inspection for buildings, structures, equipment, pipes, and tanks—combining **Firebase AI Logic Hybrid Inference** (on-device + automatic cloud fallback) with human-in-the-loop review, photo-calibrated measurement, deterministic server-side cost estimation, RAG repair plans, frozen PDF reports, and a report-grounded Q&A assistant.

Built with **Flutter** and **Firebase** for **Web (Chrome)**, **Android**, and **iOS** (plus macOS/Windows builds) for **#BuildHybridAI 2026**.

* **Live Web Demo:** [https://delokbase.web.app](https://delokbase.web.app)
* **Demo Video:** [https://www.youtube.com/watch?v=91uJjCAwN24](https://www.youtube.com/watch?v=91uJjCAwN24)
* **License:** [Apache License 2.0](LICENSE)

---

## Architecture

![Delokbase Architecture](docs/architecture.png)

Interactive diagrams and brand assets: [`docs/architecture.html`](docs/architecture.html) · [`docs/brandkit.html`](docs/brandkit.html)

---

## How Delokbase Uses Firebase AI Logic (Hybrid Inference)

[`delokbase_app/lib/data/ai/hybrid_ai_engine.dart`](delokbase_app/lib/data/ai/hybrid_ai_engine.dart) routes AI tasks on-device first for speed and privacy, and automatically falls back to Gemini in the cloud whenever local inference is unavailable or fails. Every result records which runtime served it and logs fallbacks to Analytics and Crashlytics.

| Platform | On-Device Runtime | Cloud Fallback | Implementation |
| :--- | :--- | :--- | :--- |
| **Web (Chrome)** | Gemini Nano via Firebase AI Logic JS SDK (`InferenceMode.ONLY_ON_DEVICE`) | Gemini via `firebase_ai` | [`delokbase_app/web/firebase_local_ai.js`](delokbase_app/web/firebase_local_ai.js) |
| **Android** | Gemini Nano via `firebase-ai` & `firebase-ai-ondevice` (`InferenceMode.ONLY_ON_DEVICE`) | Gemini via `firebase_ai` | [`delokbase_app/android/app/src/main/kotlin/com/delokbase/app/MainActivity.kt`](delokbase_app/android/app/src/main/kotlin/com/delokbase/app/MainActivity.kt) |
| **iOS** | Apple Foundation Models (`SystemLanguageModel`) + `FirebaseAILogic` (text tasks) | Gemini via `firebase_ai` (photos & fallback) | [`delokbase_app/ios/Runner/AppDelegate.swift`](delokbase_app/ios/Runner/AppDelegate.swift) |
| **Cloud / Desktop** | — | Gemini via `firebase_ai` (`useLimitedUseAppCheckTokens: true`) | [`delokbase_app/lib/data/firebase/gemini_cloud_engine.dart`](delokbase_app/lib/data/firebase/gemini_cloud_engine.dart) |

**AI Tasks:**
1. **Damage detection** from site photos (hybrid on-device / cloud) + close-up pixel-precise outline refinement.
2. **RAG-grounded repair & prevention plan** citing engineering references stored in Firestore (hybrid on-device / cloud).
3. **Report-only Q&A assistant** with contextual follow-up question suggestions grounded strictly in the open report (hybrid on-device / cloud).

All cost estimates are computed **deterministically on the server** in Cloud Functions ([`delokbase_app/functions/costing.js`](delokbase_app/functions/costing.js)) from sourced rate cards and custom inspector unit-rate overrides—AI never invents prices.

---

## Firebase Products Used

| Product | Purpose |
| :--- | :--- |
| **Firebase AI Logic** | On-device + cloud hybrid inference across Web, Android, and iOS |
| **Firebase App Check** | Attests AI Logic, Cloud Functions callables, Firestore, and Storage (reCAPTCHA Enterprise, Play Integrity, App Attest, debug provider) |
| **Authentication** | Email/Password (with verification & password reset) and Google Sign-In |
| **Cloud Firestore** | Inspections, versioned rate cards, custom rate overrides, damage catalog, repair guidance RAG corpus, FCM device tokens |
| **Cloud Storage** | Private, immutable inspection photos and frozen PDF reports (cross-service rules + JS `getBytes()` on web) |
| **Cloud Functions (v2)** | Rate-limited reservation, Storage finalization triggers, detection leases, Zod schema validation, deterministic costing, FCM notifications |
| **Cloud Messaging** | Push notifications when detection completes, a report is saved, or processing fails |
| **Analytics & Crashlytics** | Workflow/runtime telemetry and crash/fallback reporting |
| **Hosting** | Live web deployment at [delokbase.web.app](https://delokbase.web.app) |

---

## Quick Start

The Flutter app, Firebase rules, Cloud Functions, and seed scripts live in [`delokbase_app/`](delokbase_app/). Full setup, Firebase console checklist, and `--dart-define` options are documented in [`delokbase_app/README.md`](delokbase_app/README.md).

### Prerequisites
* [FVM](https://fvm.app/) (Flutter SDK pinned in [`.fvmrc`](.fvmrc))
* Node.js 22+ & Firebase CLI (for Cloud Functions and emulator tests)

### Run the App
```bash
cd delokbase_app
fvm flutter pub get

# Web (Chrome)
fvm flutter run -d chrome

# Android / iOS
fvm flutter run -d android
fvm flutter run -d ios
```

### Run Tests
```bash
# Flutter unit & widget tests
cd delokbase_app
fvm flutter test

# Firebase Emulator Suite integration tests (Auth, Firestore, Storage, Functions)
cd delokbase_app/functions
npm ci
npm test
```

### Build & Deploy Web
```bash
cd delokbase_app
fvm flutter build web --release --dart-define-from-file=dart_defines.json
firebase deploy --only firestore,storage,functions,hosting
```

---

## Repository Layout

```text
.
├── LICENSE                  # Apache License 2.0
├── README.md                # Project overview (this file)
├── docs/                    # Architecture diagrams & brandkit
└── delokbase_app/           # Flutter multi-platform app & Firebase backend
    ├── lib/                 # App code (domain, hybrid AI, Firebase, UI features)
    ├── web/                 # Chrome Gemini Nano JS bridge, Storage bridge, FCM SW
    ├── android/             # Android Gemini Nano MethodChannel (MainActivity.kt)
    ├── ios/                 # iOS Apple Foundation Models + FirebaseAILogic (AppDelegate.swift)
    ├── functions/           # Cloud Functions v2, Zod schemas, deterministic costing, emulator tests
    ├── seed/                # Validation & seeding scripts for rate cards and damage catalog
    ├── firestore.rules      # Per-user Firestore security rules
    └── storage.rules        # Cross-service Cloud Storage security rules
```

---

## License

Licensed under the [Apache License, Version 2.0](LICENSE).
