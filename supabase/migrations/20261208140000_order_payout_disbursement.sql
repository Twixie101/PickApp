ALTER TABLE public.order_payouts
  ADD COLUMN IF NOT EXISTS disbursement_provider TEXT,
  ADD COLUMN IF NOT EXISTS provider_idempotency_key TEXT,
  ADD COLUMN IF NOT EXISTS disbursement_attempt INTEGER NOT NULL DEFAULT 0;

ALTER TABLE public.order_payouts
  DROP CONSTRAINT IF EXISTS order_payouts_disbursement_provider_check;
ALTER TABLE public.order_payouts
  ADD CONSTRAINT order_payouts_disbursement_provider_check
  CHECK (
    disbursement_provider IS NULL
    OR disbursement_provider IN ('mtn_momo', 'airtel_money')
  );
ALTER TABLE public.order_payouts
  DROP CONSTRAINT IF EXISTS order_payouts_disbursement_attempt_check;
ALTER TABLE public.order_payouts
  ADD CONSTRAINT order_payouts_disbursement_attempt_check
  CHECK (disbursement_attempt >= 0);

CREATE UNIQUE INDEX IF NOT EXISTS order_payouts_provider_idempotency_key_uq
  ON public.order_payouts(disbursement_provider, provider_idempotency_key)
  WHERE provider_idempotency_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.order_payout_webhook_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  provider TEXT NOT NULL
    CHECK (provider IN ('mtn_momo', 'airtel_money')),
  provider_event_id TEXT NOT NULL,
  payout_id UUID NOT NULL REFERENCES public.order_payouts(id) ON DELETE CASCADE,
  payload JSONB NOT NULL DEFAULT '{}'::JSONB,
  processed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (provider, provider_event_id)
);

ALTER TABLE public.order_payout_webhook_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_payout_webhook_events FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.order_payout_webhook_events TO service_role;

CREATE OR REPLACE FUNCTION public.claim_order_payout(
  p_payout_id UUID,
  p_provider TEXT
)
RETURNS public.order_payouts
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_payout public.order_payouts%ROWTYPE;
  v_order public.orders%ROWTYPE;
  v_attempt INTEGER;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Payout claims are restricted to the payout service'
      USING ERRCODE = '42501';
  END IF;
  IF p_provider IS NOT NULL
     AND p_provider NOT IN ('mtn_momo', 'airtel_money') THEN
    RAISE EXCEPTION 'Unsupported payout provider';
  END IF;

  SELECT * INTO v_payout
  FROM public.order_payouts
  WHERE id = p_payout_id
  FOR UPDATE;
  IF NOT FOUND OR v_payout.payee_type NOT IN ('rider', 'vendor') THEN
    RAISE EXCEPTION 'Payout was not found or is not transferable';
  END IF;
  IF v_payout.status = 'paid' THEN
    RETURN v_payout;
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = v_payout.order_id
  FOR UPDATE;
  IF NOT FOUND
     OR LOWER(v_order.payment_status) <> 'paid'
     OR LOWER(v_order.delivery_status::TEXT) <> 'delivered' THEN
    RAISE EXCEPTION 'Payout order is not releasable';
  END IF;

  IF COALESCE(v_payout.net_amount_zmw, v_payout.amount_zmw) = 0 THEN
    UPDATE public.order_payouts
    SET status = 'paid',
        completed_at = COALESCE(completed_at, NOW()),
        updated_at = NOW()
    WHERE id = p_payout_id
    RETURNING * INTO v_payout;
    RETURN v_payout;
  END IF;
  IF p_provider IS NULL THEN
    RAISE EXCEPTION 'A provider is required for a positive payout';
  END IF;

  IF v_payout.status = 'processing' THEN
    IF v_payout.disbursement_provider IS DISTINCT FROM p_provider
       OR v_payout.provider_idempotency_key IS NULL THEN
      RAISE EXCEPTION 'A payout attempt is already active with another provider';
    END IF;
    RETURN v_payout;
  END IF;
  IF v_payout.status NOT IN ('queued', 'settled', 'failed') THEN
    RAISE EXCEPTION 'Payout is not in a transferable state';
  END IF;

  v_attempt := COALESCE(v_payout.disbursement_attempt, 0) + 1;
  UPDATE public.order_payouts
  SET status = 'processing',
      disbursement_provider = p_provider,
      provider_idempotency_key =
        'pickapp:payout:' || p_payout_id::TEXT || ':attempt:' || v_attempt::TEXT,
      disbursement_attempt = v_attempt,
      provider_reference = NULL,
      completed_at = NULL,
      updated_at = NOW()
  WHERE id = p_payout_id
  RETURNING * INTO v_payout;
  RETURN v_payout;
END;
$$;

CREATE OR REPLACE FUNCTION public.apply_order_payout_result(
  p_payout_id UUID,
  p_provider TEXT,
  p_idempotency_key TEXT,
  p_status TEXT,
  p_reference TEXT
)
RETURNS public.order_payouts
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_payout public.order_payouts%ROWTYPE;
  v_status TEXT := LOWER(BTRIM(p_status));
  v_reference TEXT := NULLIF(BTRIM(p_reference), '');
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Payout updates are restricted to the payout service'
      USING ERRCODE = '42501';
  END IF;
  IF p_provider IS NULL
     OR p_provider NOT IN ('mtn_momo', 'airtel_money')
     OR p_status IS NULL
     OR v_status NOT IN ('processing', 'paid', 'failed')
     OR NULLIF(BTRIM(p_idempotency_key), '') IS NULL THEN
    RAISE EXCEPTION 'Payout result fields are invalid';
  END IF;

  SELECT * INTO v_payout
  FROM public.order_payouts
  WHERE id = p_payout_id
  FOR UPDATE;
  IF NOT FOUND
     OR v_payout.disbursement_provider IS DISTINCT FROM p_provider
     OR v_payout.provider_idempotency_key IS DISTINCT FROM p_idempotency_key THEN
    RAISE EXCEPTION 'Payout result does not match the active transfer';
  END IF;
  IF v_payout.status = 'paid'
     OR (v_payout.status = 'failed' AND v_status = 'processing') THEN
    RETURN v_payout;
  END IF;
  IF v_payout.provider_reference IS NOT NULL
     AND v_reference IS NOT NULL
     AND v_payout.provider_reference IS DISTINCT FROM v_reference THEN
    RAISE EXCEPTION 'Payout provider reference does not match';
  END IF;

  UPDATE public.order_payouts
  SET status = v_status,
      provider_reference = COALESCE(provider_reference, v_reference),
      completed_at = CASE
        WHEN v_status = 'paid' THEN COALESCE(completed_at, NOW())
        ELSE completed_at
      END,
      updated_at = NOW()
  WHERE id = p_payout_id
  RETURNING * INTO v_payout;
  RETURN v_payout;
END;
$$;

CREATE OR REPLACE FUNCTION public.process_order_payout_webhook(
  p_provider TEXT,
  p_provider_event_id TEXT,
  p_payout_id UUID,
  p_idempotency_key TEXT,
  p_status TEXT,
  p_reference TEXT,
  p_payload JSONB
)
RETURNS JSONB
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_event public.order_payout_webhook_events%ROWTYPE;
  v_payout public.order_payouts%ROWTYPE;
  v_status TEXT := LOWER(BTRIM(p_status));
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Payout callbacks are restricted to the payout service'
      USING ERRCODE = '42501';
  END IF;
  IF p_provider IS NULL
     OR p_provider NOT IN ('mtn_momo', 'airtel_money')
     OR NULLIF(BTRIM(p_provider_event_id), '') IS NULL
     OR LENGTH(p_provider_event_id) > 200
     OR p_payout_id IS NULL
     OR NULLIF(BTRIM(p_idempotency_key), '') IS NULL
     OR p_status IS NULL
     OR v_status NOT IN ('processing', 'paid', 'failed') THEN
    RAISE EXCEPTION 'Payout callback fields are invalid';
  END IF;

  INSERT INTO public.order_payout_webhook_events (
    provider, provider_event_id, payout_id, payload
  )
  VALUES (
    p_provider, BTRIM(p_provider_event_id), p_payout_id,
    COALESCE(p_payload, '{}'::JSONB)
  )
  ON CONFLICT (provider, provider_event_id) DO NOTHING;

  SELECT * INTO v_event
  FROM public.order_payout_webhook_events
  WHERE provider = p_provider
    AND provider_event_id = BTRIM(p_provider_event_id)
  FOR UPDATE;
  IF v_event.processed_at IS NOT NULL THEN
    RETURN JSONB_BUILD_OBJECT('received', TRUE, 'duplicate', TRUE);
  END IF;
  IF v_event.payout_id <> p_payout_id THEN
    RAISE EXCEPTION 'Payout callback event is already linked to another payout';
  END IF;

  SELECT * INTO v_payout
  FROM public.order_payouts
  WHERE id = p_payout_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payout callback target was not found';
  END IF;
  IF v_payout.disbursement_provider IS DISTINCT FROM p_provider
     OR v_payout.provider_idempotency_key IS DISTINCT FROM p_idempotency_key THEN
    UPDATE public.order_payout_webhook_events
    SET processed_at = NOW()
    WHERE id = v_event.id;
    RETURN JSONB_BUILD_OBJECT(
      'received', TRUE,
      'duplicate', FALSE,
      'ignored', TRUE,
      'status', v_payout.status
    );
  END IF;

  v_payout := public.apply_order_payout_result(
    p_payout_id,
    p_provider,
    p_idempotency_key,
    v_status,
    p_reference
  );
  UPDATE public.order_payout_webhook_events
  SET processed_at = NOW()
  WHERE id = v_event.id;

  RETURN JSONB_BUILD_OBJECT(
    'received', TRUE,
    'duplicate', FALSE,
    'status', v_payout.status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.claim_order_payout(UUID, TEXT)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.apply_order_payout_result(
  UUID, TEXT, TEXT, TEXT, TEXT
) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_order_payout_webhook(
  TEXT, TEXT, UUID, TEXT, TEXT, TEXT, JSONB
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_order_payout(UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.apply_order_payout_result(
  UUID, TEXT, TEXT, TEXT, TEXT
) TO service_role;
GRANT EXECUTE ON FUNCTION public.process_order_payout_webhook(
  TEXT, TEXT, UUID, TEXT, TEXT, TEXT, JSONB
) TO service_role;

COMMENT ON TABLE public.order_payout_webhook_events IS
  'Idempotent, signature-verified callback receipts for external vendor and rider transfers.';
COMMENT ON COLUMN public.order_payouts.provider_idempotency_key IS
  'Stable provider request key for the current disbursement attempt; changes only after an explicitly failed attempt is retried.';
COMMENT ON COLUMN public.order_payouts.disbursement_attempt IS
  'Number of distinct external transfer attempts made for this payout.';
