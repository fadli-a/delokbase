# DelokBase app

Aplikasi inspeksi visual untuk objek dan material apa pun (bangunan, struktur, peralatan, pipa, tangki), di Flutter Web dan iOS. Alurnya dari foto sampai laporan terverifikasi, mengikuti
[docs/architecture.html](../docs/architecture.html). Komponen UI diambil dari [docs/brandkit.html](../docs/brandkit.html).

## Menjalankan

SDK dipasang lewat FVM (Flutter 3.50.0, lihat `../.fvmrc`).

```powershell
fvm flutter run -d chrome                                   # mode demo (default), tanpa backend
fvm flutter run -d chrome --dart-define=DELOK_BACKEND=firebase
fvm flutter test
```

Mode **demo** memakai backend in-memory dan mesin AI deterministik. Aturan yang diterapkannya sama dengan Cloud
Functions: rate limit, upload create-only, dan lease deteksi. Tombol **Use sample photo** menggambar foto beton sintetis
supaya alur bisa dicoba tanpa kamera.

Mode **firebase** butuh tiga hal:

1. `flutterfire configure --project=delokbase --platforms=web,android,ios --android-package-name=com.delokbase.app --ios-bundle-id=com.delokbase.app`
2. Deploy backend di [../firebase](../firebase) (`firebase deploy`)
3. Untuk web rilis: `--dart-define=DELOK_RECAPTCHA_SITE_KEY=…`. Saat debug dipakai App Check debug provider.

Opsi tambahan: `DELOK_GEMINI_MODEL` (default `gemini-2.5-flash`) dan `DELOK_FUNCTIONS_REGION` (default
`asia-southeast2`).

## Struktur

| Path | Isi |
|---|---|
| `lib/core/design/` | Design system dari brandkit: token (warna, tipe, spasi, radius, elevasi, motion), ikon, komponen atom/molekul/organisme |
| `lib/domain/` | Model, port (`InspectionBackend`, `AiEngine`, `GuidanceRetriever`), kalkulator biaya |
| `lib/data/demo/` | Backend dan AI demo |
| `lib/data/firebase/` | Adapter Firestore/Storage/Functions, Gemini cloud (Firebase AI Logic), bootstrap App Check + Crashlytics |
| `lib/data/ai/` | Routing hybrid: Gemini Nano (Chrome Prompt API) dan Apple Foundation Models di perangkat, fallback ke cloud |
| `lib/data/rag/` | Retrieval lokal atas `assets/kb/repair_guidance.json` |
| `lib/features/` | Layar: beranda, inspeksi baru (01–05), detail (05–10), tinjau & ukur (07), PDF (09) |

## Peta langkah arsitektur

| # | Langkah | Di mana |
|---|---|---|
| 01 | Ambil foto | `features/capture/new_inspection_screen.dart` |
| 02 | Cek rate limit | `beginInspection` (functions) / `DemoBackend.beginInspection` |
| 03 | Unggah foto | `uploadPhoto` + `storage.rules` |
| 04 | Antrekan deteksi | `onInspectionObject` (functions) |
| 05 | Deteksi kerusakan | `InspectionPipeline.detect`: `claimDetection` → model → `completeDetection` |
| 06 | Panduan perbaikan | `LocalGuidanceRetriever` → model teks → `saveGuidance` |
| 07 | Tinjau & ukur | `features/review/` (outline + skala terkalibrasi → m², atau ukuran lapangan) |
| 08 | Estimasi biaya | `prepareReport` + rate card (`functions/src/costing.ts`) |
| 09 | Buat PDF | `features/report/pdf_report.dart` |
| 10 | Simpan & bagikan | `report.pdf` → `onInspectionObject` → `reported`; bagikan via `printing` |

## Catatan

- Rate card (`assets/rate_cards/`) dan korpus panduan (`assets/kb/`) masih **data contoh**. Ganti dengan harga satuan
  dan pedoman resmi sebelum dipakai. Salinan rate card di server ada di `firebase/functions/src/rate_cards/` dan
  harus sama isinya.
- Auth masih anonymous (`TODO(auth)` di `firebase_bootstrap.dart`).
