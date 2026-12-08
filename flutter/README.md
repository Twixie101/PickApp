# PickApp

PickApp is a Lusaka-focused hyperlocal delivery marketplace built with Flutter
and Supabase.

## Run

```bash
cd flutter
flutter pub get
flutter run
```

Configure the Supabase project URL and publishable key in `lib/main.dart`.

## Backend

```bash
cd backend
npm install
SUPABASE_URL=https://your-project.supabase.co \
SUPABASE_SERVICE_ROLE_KEY=your-service-role-key \
npm start
```

Configure provider webhook secrets and collection/disbursement endpoints in the
backend environment. Never expose the service-role key to the Flutter app.

## Database

Apply `supabase/migrations/001_initial_schema.sql`, then review and apply
`supabase/sql/rls_policies.sql`.
