# PickApp Admin

Standalone private Flutter Android app for founder operations. The package ID is
`com.pickapp.admin`; there is no self-registration flow. Every restored or new
session must have `profiles.role = 'admin'` before the app opens.

## Configure and run

Pass the existing Supabase project URL and public anon/publishable key at build
time. Never put a service-role key in the app.

```sh
cd admin_app
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

`google_fonts` runtime fetching is disabled. Sora and Manrope font files and
their OFL license texts are bundled so the app renders offline.

## Production APK

```sh
flutter build apk --release --split-per-abi \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

APK outputs are under `build/app/outputs/flutter-apk/`.

## Admin database access

Apply the admin migration from the workspace root with:

```sh
npx supabase db push --remote
```

After confirming each founder's exact `profiles.id` UUID, promote only those
accounts in the Supabase SQL Editor. Replace the placeholders with verified
UUIDs; display names or initials are not safe account identifiers.

```sql
BEGIN;
ALTER TABLE public.profiles DISABLE TRIGGER profiles_admin_fields_guard;
UPDATE public.profiles
SET role = 'admin'
WHERE id IN ('<TAKONDWA_PROFILE_UUID>', '<NKANDU_PROFILE_UUID>');
ALTER TABLE public.profiles ENABLE TRIGGER profiles_admin_fields_guard;
COMMIT;
```

The database migration adds audited approval and escrow RPCs and the
`admin_action_log`. Escrow actions record PickApp state only; initiate the
corresponding transfer/refund with the payment provider separately.

Cooperative earnings use a 10% store commission (applied to historical orders
as requested) and the existing 15% delivery-fee cut. “Released payouts” reflects
the PickApp escrow status; it is not external payment-provider confirmation.
