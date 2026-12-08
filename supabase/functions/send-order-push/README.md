# Order push notifications

The order event migration writes private notification rows and dispatches their IDs
to `send-order-push`. The Edge Function claims each event once, sends FCM HTTP v1
notifications, and retries transient failures through `pg_cron`. User/device tokens
and notification contents are not exposed to anonymous users.

## Configure FCM

1. Enable Firebase Cloud Messaging for PickApp's Firebase project.
2. Place the Android app's Firebase config at
   `flutter/android/app/google-services.json` (it is git-ignored).
   For iOS, add `GoogleService-Info.plist` to `flutter/ios/Runner/` and enable
   APNs for the Firebase app.
3. Store the Firebase service-account JSON in Supabase Edge Function secrets as
   `FCM_SERVICE_ACCOUNT_JSON`. Do not commit the file or paste it into source.
4. Generate a long random dispatch secret and set it both as the Supabase
   Edge Function secret `ORDER_PUSH_DISPATCH_SECRET` and as the Vault secret
   `order_push_dispatch_secret`:

   ```sql
   SELECT vault.create_secret(
     '<same-long-random-secret>',
     'order_push_dispatch_secret',
     'Authenticates database-to-edge push dispatch'
   );
   ```

   Do not commit or share the value. If the Vault entry already exists, update it
   through the Supabase Vault dashboard and update the Edge Function secret to
   match.
5. Deploy the function with `npx supabase functions deploy send-order-push`.
6. With native Firebase config present, the app requests notification permission
   and registers its device automatically. Use
   `--dart-define=FCM_ENABLED=false` to disable FCM. Without Firebase
   configuration, in-app realtime notifications and live order status continue
   to work, but system push is unavailable.

The function accepts notification IDs without a user JWT because `pg_net` invokes
it asynchronously. It can only dispatch IDs present in the protected outbox, and
the database atomically claims each ID before sending.
