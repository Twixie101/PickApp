# Mobile Money payout adapter

`POST /orders/:orderId/release` is an administrator-only action. It refuses to
transfer funds until the order is paid and delivered, then disburses the vendor
and rider net amounts recorded in `order_payouts`. Rider joint-account
settlement remains in the ledger; `paid` means the external transfer was
confirmed.

The backend uses one configured provider and mode per deployment:

- `PAYOUT_PROVIDER=mtn_momo` or `airtel_money`
- `PAYOUT_MODE=sandbox` or `live`
- The matching `*_PAYOUT_{SANDBOX|LIVE}_URL`,
  `*_PAYOUT_API_KEY`, and `*_PAYOUT_WEBHOOK_SECRET`

Provider endpoints are HTTPS adapter URLs. The adapter is responsible for
translating the normalized PickApp contract to the provider's current MTN MoMo
or Airtel Money API/authentication requirements; sandbox and production APIs
have different credentials and payloads, so do not point both modes at the
same endpoint.

## Transfer request and response

PickApp sends a bearer API key and `x-idempotency-key`, plus JSON containing
`orderId`, `payoutId`, `payeeType`, `amount`, `currency` (`ZMW`), `phone`, and
`idempotencyKey`. The adapter must preserve the idempotency key when forwarding
the transfer. It returns JSON with `status` (`PENDING`, `PROCESSING`,
`ACCEPTED`, `SUCCESS`, `SUCCESSFUL`, `COMPLETED`, `PAID`, `FAILED`,
`DECLINED`, or `REJECTED`) and an optional `reference` or `transactionId`.

The API uses the verified rider or vendor-owner phone from `profiles.phone`;
clients cannot substitute a recipient. Transfers with missing recipient data
are rejected before any payout is claimed.

## Payout callbacks

The adapter posts to `/webhooks/mtn-momo/payouts` or
`/webhooks/airtel-money/payouts`. The JSON body must include `eventId`,
`payoutId`, `idempotencyKey`, `status`, and may include `reference`. It signs
the exact `JSON.stringify(body)` bytes using HMAC-SHA256 and the configured
provider webhook secret, sending lowercase hexadecimal in `x-mtn-signature`
or `x-airtel-signature`. PickApp persists callback event IDs uniquely and
rejects callbacks that do not match the active payout attempt.

The payout migration must be applied before deploying this backend version.
Never commit `.env`, provider credentials, or signing secrets.
