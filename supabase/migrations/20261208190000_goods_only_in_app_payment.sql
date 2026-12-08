CREATE OR REPLACE FUNCTION public.begin_order_payment(
  p_order_id UUID,
  p_provider TEXT,
  p_idempotency_key TEXT,
  p_requested_amount_zmw NUMERIC
)
RETURNS JSONB
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_order JSONB;
  v_payment public.payment_transactions%ROWTYPE;
  v_order_batch_id UUID;
  v_subtotal NUMERIC;
  v_amount NUMERIC(12, 2);
  v_existing_id UUID;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Payment initiation is restricted to the payment service'
      USING ERRCODE = '42501';
  END IF;
  IF p_provider IS NULL
     OR p_provider NOT IN ('mtn_momo', 'airtel_money')
     OR NULLIF(BTRIM(p_idempotency_key), '') IS NULL
     OR LENGTH(p_idempotency_key) > 128 THEN
    RAISE EXCEPTION 'Payment provider or idempotency key is invalid';
  END IF;

  SELECT TO_JSONB(o)
  INTO v_order
  FROM public.orders o
  WHERE o.id = p_order_id;
  IF v_order IS NULL THEN
    RAISE EXCEPTION 'Order was not found';
  END IF;

  v_order_batch_id := COALESCE(
    NULLIF(v_order ->> 'order_batch_id', '')::UUID,
    p_order_id
  );
  PERFORM o.id
  FROM public.orders o
  WHERE COALESCE(o.order_batch_id, o.id) = v_order_batch_id
  ORDER BY o.id
  FOR UPDATE;

  SELECT COALESCE(SUM(COALESCE(
    NULLIF(TO_JSONB(o) ->> 'subtotal_zmw', '')::NUMERIC,
    NULLIF(TO_JSONB(o) ->> 'vendor_amount_zmw', '')::NUMERIC,
    NULLIF(TO_JSONB(o) ->> 'total_amount', '')::NUMERIC,
    0
  )), 0)
  INTO v_subtotal
  FROM public.orders o
  WHERE COALESCE(o.order_batch_id, o.id) = v_order_batch_id;
  v_amount := ROUND(v_subtotal, 2);
  IF v_amount <= 0 THEN
    RAISE EXCEPTION 'Goods total must be greater than zero';
  END IF;
  IF p_requested_amount_zmw IS NULL
     OR ROUND(p_requested_amount_zmw, 2) <> v_amount THEN
    RAISE EXCEPTION 'Payment amount does not match the goods total';
  END IF;

  SELECT id
  INTO v_existing_id
  FROM public.payment_transactions
  WHERE provider = p_provider
    AND idempotency_key = p_idempotency_key
  FOR UPDATE;
  IF v_existing_id IS NOT NULL THEN
    SELECT * INTO v_payment
    FROM public.payment_transactions
    WHERE id = v_existing_id;
    IF v_payment.order_id <> p_order_id
       OR v_payment.amount_zmw <> v_amount THEN
      RAISE EXCEPTION 'Idempotency key is already used for a different payment';
    END IF;
    IF v_payment.status = 'paid' THEN
      RAISE EXCEPTION 'Order payment is already complete';
    END IF;
    RETURN JSONB_BUILD_OBJECT(
      'payment_id', v_payment.id,
      'order_id', v_payment.order_id,
      'amount_zmw', v_payment.amount_zmw,
      'provider', v_payment.provider,
      'idempotency_key', v_payment.idempotency_key,
      'provider_reference', v_payment.provider_reference,
      'status', v_payment.status
    );
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE COALESCE(o.order_batch_id, o.id) = v_order_batch_id
      AND LOWER(COALESCE(TO_JSONB(o) ->> 'payment_status', 'pending')) = 'paid'
  ) THEN
    RAISE EXCEPTION 'Order payment is already complete';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE COALESCE(o.order_batch_id, o.id) = v_order_batch_id
      AND UPPER(COALESCE(o.status::TEXT, '')) NOT IN (
        'PENDING_PAYMENT', 'PENDING'
      )
  ) THEN
    RAISE EXCEPTION 'Order is not awaiting payment';
  END IF;

  SELECT id
  INTO v_existing_id
  FROM public.payment_transactions
  WHERE order_id = p_order_id
    AND provider = p_provider
    AND status = 'pending'
  ORDER BY created_at DESC
  LIMIT 1
  FOR UPDATE;
  IF v_existing_id IS NOT NULL THEN
    RAISE EXCEPTION 'Another payment attempt is still pending';
  END IF;

  INSERT INTO public.payment_transactions (
    order_id, provider, idempotency_key, amount_zmw, status
  )
  VALUES (
    p_order_id, p_provider, p_idempotency_key, v_amount, 'pending'
  )
  RETURNING * INTO v_payment;

  UPDATE public.orders
  SET payment_status = 'pending',
      payment_provider = p_provider,
      payout_status = 'not_ready'
  WHERE COALESCE(order_batch_id, id) = v_order_batch_id;

  RETURN JSONB_BUILD_OBJECT(
    'payment_id', v_payment.id,
    'order_id', v_payment.order_id,
    'amount_zmw', v_payment.amount_zmw,
    'provider', v_payment.provider,
    'idempotency_key', v_payment.idempotency_key,
    'provider_reference', v_payment.provider_reference,
    'status', v_payment.status
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.queue_confirmed_order_payouts()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
  IF NEW.delivery_confirmed_at IS NULL
     OR LOWER(NEW.delivery_status::TEXT) <> 'delivered'
     OR LOWER(NEW.payment_status) <> 'paid' THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.order_payouts (
    order_id, payee_type, payee_id, account_key, amount_zmw, status,
    idempotency_key, gross_amount_zmw, platform_cut_zmw, net_amount_zmw
  )
  VALUES (
    NEW.id, 'vendor', NEW.vendor_id, NULL, NEW.vendor_payout_zmw,
    'queued', 'order:' || NEW.id::TEXT || ':vendor',
    NEW.subtotal_zmw, NEW.platform_store_commission_zmw,
    NEW.vendor_payout_zmw
  )
  ON CONFLICT (order_id, payee_type) DO UPDATE
  SET amount_zmw = EXCLUDED.amount_zmw,
      gross_amount_zmw = EXCLUDED.gross_amount_zmw,
      platform_cut_zmw = EXCLUDED.platform_cut_zmw,
      net_amount_zmw = EXCLUDED.net_amount_zmw;

  INSERT INTO public.order_payouts (
    order_id, payee_type, payee_id, account_key, amount_zmw, status,
    idempotency_key, gross_amount_zmw, platform_cut_zmw, net_amount_zmw,
    settled_at
  )
  VALUES (
    NEW.id, 'platform', NULL, 'pickapp',
    NEW.platform_store_commission_zmw, 'settled',
    'order:' || NEW.id::TEXT || ':platform',
    NEW.subtotal_zmw, NEW.platform_store_commission_zmw,
    NEW.platform_store_commission_zmw, NEW.delivery_confirmed_at
  )
  ON CONFLICT (order_id, payee_type) DO UPDATE
  SET amount_zmw = EXCLUDED.amount_zmw,
      gross_amount_zmw = EXCLUDED.gross_amount_zmw,
      platform_cut_zmw = EXCLUDED.platform_cut_zmw,
      net_amount_zmw = EXCLUDED.net_amount_zmw,
      status = CASE
        WHEN public.order_payouts.status IN ('accrued', 'queued', 'processing')
          THEN EXCLUDED.status
        ELSE public.order_payouts.status
      END,
      settled_at = COALESCE(
        public.order_payouts.settled_at,
        EXCLUDED.settled_at
      );

  UPDATE public.orders
  SET payout_status = 'queued'
  WHERE id = NEW.id
    AND payout_status = 'not_ready';
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.sync_order_payout_status()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_status TEXT;
BEGIN
  IF NEW.payee_type <> 'vendor' THEN
    RETURN NEW;
  END IF;

  SELECT CASE
    WHEN COUNT(*) FILTER (WHERE status = 'failed') > 0 THEN 'failed'
    WHEN COUNT(*) FILTER (WHERE status NOT IN ('paid', 'settled')) = 0
      THEN 'paid'
    WHEN COUNT(*) FILTER (WHERE status IN ('paid', 'settled')) > 0
      THEN 'partial'
    WHEN COUNT(*) FILTER (WHERE status = 'processing') > 0
      THEN 'processing'
    ELSE 'queued'
  END
  INTO v_status
  FROM public.order_payouts
  WHERE order_id = NEW.order_id
    AND payee_type = 'vendor';

  UPDATE public.orders
  SET payout_status = v_status
  WHERE id = NEW.order_id
    AND payout_status IS DISTINCT FROM v_status;
  RETURN NEW;
END;
$$;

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
  IF NOT FOUND OR v_payout.payee_type <> 'vendor' THEN
    RAISE EXCEPTION 'Only vendor goods payouts can be transferred in-app';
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

CREATE OR REPLACE FUNCTION public.notify_paid_order_rider_assignment()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF OLD.payment_status IS DISTINCT FROM NEW.payment_status
     AND LOWER(NEW.payment_status) = 'paid'
     AND NEW.rider_id IS NOT NULL
     AND NEW.delivery_status = 'pending' THEN
    PERFORM public.enqueue_order_notification(
      COALESCE(NEW.order_batch_id, NEW.id)::TEXT || ':rider-assignment',
      NEW.rider_id,
      NEW.id,
      'New delivery request',
      'A customer has paid for the goods and requested a delivery. Open PickApp to review and accept.'
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS orders_notify_order_activity ON public.orders;
CREATE TRIGGER orders_notify_order_activity
  AFTER UPDATE OF
    rider_id,
    delivery_status,
    pickup_confirmation_status,
    dropoff_photo_url
  ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_order_activity();

DROP TRIGGER IF EXISTS orders_notify_paid_rider_assignment ON public.orders;
CREATE TRIGGER orders_notify_paid_rider_assignment
  AFTER UPDATE OF payment_status
  ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_paid_order_rider_assignment();

COMMENT ON FUNCTION public.begin_order_payment(UUID, TEXT, TEXT, NUMERIC) IS
  'Starts an in-app payment for the order batch goods subtotal only; delivery fee is paid separately to the rider outside PickApp.';
COMMENT ON TABLE public.rider_delivery_transactions IS
  'Stores quoted rider fees and distance details for off-app customer-to-rider payment; these amounts are excluded from payment_transactions and vendor payout disbursements.';
COMMENT ON FUNCTION public.claim_order_payout(UUID, TEXT) IS
  'Claims vendor goods proceeds for transfer; rider fees are settled separately outside PickApp.';
