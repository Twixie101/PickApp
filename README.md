[pickapp_readme.md](https://github.com/user-attachments/files/36497617/pickapp_readme.md)
# PickApp

**Local finds, delivered with care.**

PickApp (`com.tktech.pickapp`) is a hyperlocal delivery marketplace built for Lusaka vendors, customers, riders, and shoppers. It combines a Flutter + Riverpod mobile client with Supabase authentication, real-time order workflows, escrow/mobile-money payment integration, and geo-tagged delivery verification.

---

## Features & Roles

PickApp supports four distinct user roles within a single application:

- **Customer:** Browse local vendors and products, configure product variants, manage cart and checkout, track deliveries, and confirm orders.
- **Vendor:** Manage storefront catalog, product pricing/variants, and incoming orders.
- **Rider:** View available and assigned deliveries, update presence/location, and submit geo-tagged delivery proof.
- **Shopper:** Fulfill in-store picking and local errand orders.

### Key Capabilities
- **Authentication:** Email/password sign-up & sign-in, Google Sign-In, and Apple Sign-In (iOS) backed by Supabase Auth with SHA-256 nonce verification and structured error diagnostics.
- **Sign-Up Draft Persistence:** Automatically saves and restores in-progress sign-up drafts (with expiry handling) via `SignupDraftStore`.
- **Responsive Dark & Light Themes:** Styled with `AppTheme.light` and `AppTheme.dark` featuring deep forest-green and emerald accents, keyboard-inset-aware scrolling, and large text-scale accessibility support.
- **Structured Error Handling:** Unified `AppFailure` mapping, `AppErrorNotice` banners, and structured JSON error logging for reliable debugging and Riverpod error state surfacing.

---

## Tech Stack

- **Frontend:** Flutter (Dart), Riverpod (`flutter_riverpod`)
- **Backend / Auth / Storage:** Supabase (`supabase_flutter`)
- **Local Persistence:** `shared_preferences`
- **Typography & Styling:** Google Fonts (bundled / offline-safe in tests), Material 3 (`AppTheme`)
- **Testing:** `flutter_test`, unit & widget tests

---

## Getting Started

### Prerequisites
- Flutter SDK (managed via FVM or global install)
- Android Studio / Android SDK & `adb` (for Android builds/debugging)
- Xcode (for iOS builds)
- A configured Supabase project and Google Cloud OAuth credentials

### Installation

```bash
cd flutter
flutter pub get
```

### Environment Variables (`--dart-define`)

PickApp expects the following compile-time definitions when building or running:

| Variable | Description |
| :--- | :--- |
| `PICKAPP_API_BASE_URL` | Base URL for the PickApp backend API |
| `SUPABASE_URL` | Supabase project URL |
| `SUPABASE_PUBLISHABLE_KEY` | Supabase anon/publishable client key |
| `GOOGLE_WEB_CLIENT_ID` | Google Cloud Web OAuth Client ID |

### Running & Building (Debug APK)

```bash
flutter build apk --debug \
  --dart-define=PICKAPP_API_BASE_URL=https://api-placeholder.pickapp.local \
  --dart-define=SUPABASE_URL=<YOUR_SUPABASE_URL> \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<YOUR_SUPABASE_PUBLISHABLE_KEY> \
  --dart-define=GOOGLE_WEB_CLIENT_ID=<YOUR_GOOGLE_WEB_CLIENT_ID>
```

Install onto a connected Android device:

```bash
adb uninstall com.tktech.pickapp
adb install build/app/outputs/flutter-apk/app-debug.apk
```

---

## Testing & Static Analysis

Run static analysis:

```bash
flutter analyze
```

Run the full test suite (or expanded output for a specific file):

```bash
flutter test
flutter test --reporter expanded test/login_screen_auth_test.dart
```

---

## Production & Release Checklist

- **Phase 1 — Auth & Core Stability:** ✅ Google/Apple ID-token nonce verification, structured diagnostic logging, and debug end-to-end verification complete.
- **Phase 2 — UX Polish & Testing:** ✅ Keyboard inset handling, draft restoration, error clearing on edit, duplicate-submit protection, and accessibility/overflow coverage.
- **Phase 3 — Supabase RLS & Storage Hardening:** Lock down Row-Level Security policies (`profiles`, `vendors`, `products`, `orders`, `order_messages`, `rider_presence`), block client-side role escalation, and harden Storage bucket prefixes.
- **Phase 4 — Release Signing & Live Payments:** Finalize `android/upload-keystore.jks` signing secrets, match release SHA-1 fingerprints in Google Cloud OAuth, replace placeholder API URLs, and verify MTN MoMo / Airtel Money escrow flows.

---

## License

Copyright © TKTech. All rights reserved.
