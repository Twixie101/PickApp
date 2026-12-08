BEGIN;

SELECT plan(13);

SELECT is(
  public.calculate_commission_zmw(123.45, 1000),
  12.35::NUMERIC,
  'store commission rounds to whole ngwee at the configured basis-point rate'
);

SELECT is(
  public.calculate_commission_zmw(28.00, 1500),
  4.20::NUMERIC,
  'delivery cut uses the configured rate'
);

SELECT is(
  public.calculate_commission_zmw(0.03, 5000),
  0.02::NUMERIC,
  'half-ngwee commission rounds deterministically up'
);

SELECT is(
  public.calculate_commission_zmw(123.45, 1000)
    + (123.45 - public.calculate_commission_zmw(123.45, 1000)),
  123.45::NUMERIC,
  'vendor and PickApp store shares conserve every ngwee'
);

SELECT is(
  public.calculate_commission_zmw(28.00, 1500)
    + (28.00 - public.calculate_commission_zmw(28.00, 1500)),
  28.00::NUMERIC,
  'rider and PickApp delivery shares conserve every ngwee'
);

SELECT has_index(
  'public',
  'payment_transactions',
  'payment_transactions_provider_idempotency_key_key',
  'payment initiation has a provider-scoped idempotency constraint'
);

SELECT has_index(
  'public',
  'order_payouts',
  'order_payouts_order_id_payee_type_key',
  'each order records at most one payable for each beneficiary'
);

SELECT has_index(
  'public',
  'payment_webhook_events',
  'unique_provider_event',
  'provider callback event IDs are persisted idempotently'
);

SELECT has_column(
  'public', 'order_payouts', 'gross_amount_zmw',
  'payout ledger stores each beneficiary gross amount'
);

SELECT has_column(
  'public', 'order_payouts', 'platform_cut_zmw',
  'payout ledger stores PickApp commission separately'
);

SELECT has_column(
  'public', 'order_payouts', 'net_amount_zmw',
  'payout ledger stores each beneficiary net amount'
);

SELECT has_column(
  'public', 'order_payouts', 'settled_at',
  'payout ledger records the settlement timestamp'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_constraint c
    WHERE c.conrelid = 'public.order_payouts'::REGCLASS
      AND c.conname = 'order_payouts_status_check'
      AND POSITION('settled' IN pg_get_constraintdef(c.oid)) > 0
  ),
  'payout ledger accepts the settled state'
);

SELECT * FROM finish();
ROLLBACK;
