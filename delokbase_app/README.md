# Delokbase app

Visual inspection for any object or material (buildings, structures, equipment, pipes, tanks): photo → AI damage
detection → repair guidance → review and measure → cost estimate → PDF report. Built with Flutter and Firebase for
web, Android and iOS, with macOS and Windows builds. The flow follows [docs/architecture.html](../docs/architecture.html)
and the UI follows [docs/brandkit.html](../docs/brandkit.html).

## How it uses Firebase AI Logic (hybrid inference)

`lib/data/ai/hybrid_ai_engine.dart` routes every AI task to the best runtime on the device and falls back to the cloud:

| Platform | On device | Cloud fallback |
|---|---|---|
| Web (Chrome) | Gemini Nano through Firebase AI Logic (`web/firebase_local_ai.js`, `InferenceMode.ONLY_ON_DEVICE`) | Gemini via `firebase_ai` |
| Android | Gemini Nano through Firebase AI Logic (`MainActivity.kt`) | Gemini via `firebase_ai` |
| iOS | Apple Foundation Models through Firebase AI Logic (`AppDelegate.swift`), text tasks | Gemini via `firebase_ai` (photos) |
| macOS, Windows | none | Gemini via `firebase_ai` |

Tasks: damage detection from photos, repair guidance grounded in catalog passages (RAG), and a report chat that
answers only from the open report. Each result records which runtime produced it, and fallbacks are logged to
Analytics and Crashlytics.

## Firebase products

| Product | Use |
|---|---|
| Authentication | Email and password (with verification email), Google sign-in, password reset |
| App Check | Protects callables and AI Logic (reCAPTCHA Enterprise, Play Integrity, App Attest; debug provider in debug builds) |
| Cloud Firestore | Inspections, rate cards, repair guidance catalog, device tokens |
| Cloud Storage | Private photos and the frozen PDF report |
| Cloud Functions | Rate-limited start, upload queueing, detection lease, pricing, push notifications (`functions/index.js`) |
| Cloud Messaging | Push when detection finishes, a report is saved, or processing fails |
| Analytics | Sign-in, inspection, detection runtime, guidance, estimate, report and chat events; screen views |
| Crashlytics | Fatal and non-fatal errors on Android, iOS and macOS |
| Hosting | Web build (`firebase.json` → `build/web`) |

Platform support: Analytics on web, Android, iOS and macOS; Crashlytics, App Check and push on Android, iOS and
macOS (push also on web with a VAPID key). The Windows inspection flow requires an integration for callable
Functions and App Check. macOS builds with Keychain Sharing and push entitlements require an Apple Development
signing identity and a team with the app's capabilities enabled.

## Run

The SDK comes from FVM (see `../.fvmrc`).

```powershell
fvm flutter run -d chrome
fvm flutter run -d android
fvm flutter test
```

Debug builds use the App Check debug provider: register the token printed in the console with
`firebase appcheck:debugtokens:create <token> --project delokbase --app <app id>`.

Build options (`--dart-define`):

| Name | Purpose |
|---|---|
| `DELOK_RECAPTCHA_SITE_KEY` | reCAPTCHA Enterprise key for web App Check in release builds |
| `DELOK_APP_CHECK_DEBUG=true` | Use the debug provider in a release build (testing only) |
| `DELOK_VAPID_KEY` | Web push certificate key; without it the web build skips push |
| `DELOK_GEMINI_MODEL` | Cloud model name |
| `DELOK_USE_AGENT_PLATFORM=true` | Use the Agent Platform Gemini API (formerly Vertex AI) for cloud inference. Enable the provider for your Firebase project before distributing this build. |
| `DELOK_AGENT_PLATFORM_LOCATION` | Region for the Agent Platform Gemini API (default `global`). |
| `DELOK_FUNCTIONS_REGION` | Functions region (default `asia-southeast2`) |
| `DELOK_FIREBASE_EMULATOR_HOST` | Use the local emulators (debug builds) |

With Node.js 22, run `npm ci` and `npm test` in `functions/` for the backend integration tests. The suite starts
Auth, Firestore, Storage and Functions in the isolated `demo-delokbase` project. It verifies the
callable and upload paths, including the Storage event that updates the inspection state.

Deploy the backend and the web app from this folder:

```powershell
fvm flutter build web --release --dart-define-from-file=dart_defines.json
firebase deploy --only firestore,storage,functions,hosting
```

`dart_defines.json` holds the public web keys (reCAPTCHA site key; add `DELOK_VAPID_KEY` for web push).
The live web app is at https://delokbase.web.app.

## Firebase console checklist

1. **Authentication → Sign-in method:** enable Email/Password and Google.
2. **Google sign-in on mobile:** add the Android SHA-1 and SHA-256 fingerprints, then run `flutterfire configure`
   again so `google-services.json` and `GoogleService-Info.plist` carry the OAuth client IDs. Add the
   `REVERSED_CLIENT_ID` from `GoogleService-Info.plist` as a URL scheme in `ios/Runner/Info.plist` (and macOS).
3. **Cloud Messaging:** create a Web Push certificate (VAPID key) and upload an APNs auth key for iOS and macOS.
4. **App Check:** register reCAPTCHA Enterprise (web), Play Integrity (Android) and App Attest (Apple), and enforce it
   for Firestore, Storage and Firebase AI Logic.
5. **Firestore:** enter a real repair quote in the app's inspection catalog to estimate costs. The project owner
   can also publish shared price schedules. Use JSON files shaped like the Firestore rate cards with a unique
   version, currency, items, severity factors, fees, and a `source` identifying the actual quote or price schedule.
   Install the Functions dependencies, then validate the files with
   `node seed/seed_rate_cards.js /path/to/quotes --dry-run`. To publish, set `GCLOUD_PROJECT` and Google Application
   Default Credentials, then run the same command without `--dry-run`. A new price schedule needs a new version.
   Inspectors can also set their own unit rate while approving damages: for one damage name on one element, for a
   damage type on an element, or for the type everywhere. It is saved in `users/{uid}/rateOverrides`, reused, and
   the most specific one wins over the rate card (in the app and in `prepareReport`).
6. **Damage catalog:** publish the common damage per element (`seed/damage_catalog.json`) with
   `node seed/seed_damage_catalog.js` (same credentials; `--dry-run` validates). Inspectors add their own damage
   names from the area editor; they are saved in `users/{uid}/damageCatalog` and offered again.

## Structure

| Path | Contents |
|---|---|
| `lib/core/design/` | Design system from the brandkit: tokens, icons, components |
| `lib/core/telemetry.dart` | Analytics and Crashlytics wrapper |
| `lib/domain/` | Models, ports (`InspectionBackend`, `AiEngine`, `GuidanceRetriever`), cost calculator |
| `lib/data/firebase/` | Auth, push, Firestore/Storage/Functions backend, Gemini cloud engine, bootstrap |
| `lib/data/ai/` | Hybrid routing and the on-device engines |
| `lib/data/catalog/`, `lib/data/rag/` | Firestore catalog (rate cards, guidance) and retrieval |
| `lib/features/` | Screens: sign-in, home, new inspection, processing, detail, review, report |
| `functions/` | Cloud Functions, schema validation and costing |

## Architecture step map

| # | Step | Where |
|---|---|---|
| 01 | Take photos | `features/capture/new_inspection_screen.dart` |
| 02 | Rate limit | `beginInspection` (functions) |
| 03 | Upload photos | `uploadPhoto` + `storage.rules` |
| 04 | Queue detection | `inspectionFileFinalized` (functions) |
| 05 | Detect damage | `InspectionPipeline.detect`: `claimDetection` → model → pixel refinement → `completeDetection` |
| 06 | Correct damage areas | `features/inspection/edit_damage_screen.dart` (add, redraw, rename from the damage catalog) → `reviseFindings` |
| 07 | Approve and measure | `features/review/approve_screen.dart`: photo scale → area or length per polygon, or field measurement |
| 08 | Cost estimate | `prepareReport`: one line per approved damage, rate card or the inspector's own rates (`functions/costing.js`) |
| 08b | Repair and prevention plan | `InspectionPipeline.plan`: catalog references → hybrid AI (`writePlan`) → `savePlan` |
| 09 | Build PDF | `features/report/pdf_report.dart` |
| 10 | Save and share | `report.pdf` → `inspectionFileFinalized` → `reported` → push via `notifyInspectionStatus` |
