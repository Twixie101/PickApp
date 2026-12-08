ALTER TABLE public.order_payouts
  ADD COLUMN IF NOT EXISTS gross_amount_zmw NUMERIC(12, 2),
  ADD COLUMN IF NOT EXISTS platform_cut_zmw NUMERIC(12, 2),
  ADD COLUMN IF NOT EXISTS net_amount_zmw NUMERIC(12, 2),
  ADD COLUMN IF NOT EXISTS settled_at TIMESTAMPTZ;

ALTER TABLE public.order_payouts
  DROP CONSTRAINT IF EXISTS order_payouts_status_check;
ALTER TABLE public.order_payouts
  ADD CONSTRAINT order_payouts_status_check
  CHECK (
    status IN (
      'accrued', 'queued', 'processing', 'settled', 'paid',
      'failed', 'cancelled', 'refunded'
    )
  );

UPDATE public.order_payouts p
SET gross_amount_zmw = COALESCE(o.delivery_fee_zmw, p.amount_zmw),
    platform_cut_zmw = COALESCE(o.platform_delivery_cut_zmw, 0),
    net_amount_zmw = COALESCE(o.rider_payout_zmw, p.amount_zmw),
    amount_zmw = COALESCE(o.rider_payout_zmw, p.amount_zmw),
    status = CASE
      WHEN p.status IN ('accrued', 'queued', 'processing') THEN 'settled'
      ELSE p.status
    END,
    settled_at = COALESCE(p.settled_at, o.delivery_confirmed_at)
FROM public.orders o
WHERE p.order_id = o.id
  AND p.payee_type = 'rider'
  AND o.delivery_status = 'delivered'
  AND o.delivery_confirmed_at IS NOT NULL;

UPDATE public.order_payouts p
SET gross_amount_zmw = COALESCE(o.subtotal_zmw, o.total_zmw),
    platform_cut_zmw = COALESCE(o.platform_store_commission_zmw, 0),
    net_amount_zmw = COALESCE(o.vendor_payout_zmw, p.amount_zmw)
FROM public.orders o
WHERE p.order_id = o.id
  AND p.payee_type = 'vendor';

INSERT INTO public.order_payouts (
  order_id, payee_type, payee_id, account_key, amount_zmw, status,
  idempotency_key, gross_amount_zmw, platform_cut_zmw, net_amount_zmw,
  settled_at
)
SELECT
  o.id,
  'platform',
  NULL,
  'pickapp',
  o.platform_commission_total_zmw,
  'settled',
  'order:' || o.id::TEXT || ':platform',
  COALESCE(o.subtotal_zmw, 0) + COALESCE(o.delivery_fee_zmw, 0),
  o.platform_commission_total_zmw,
  o.platform_commission_total_zmw,
  o.delivery_confirmed_at
FROM public.orders o
WHERE o.delivery_status = 'delivered'
  AND o.delivery_confirmed_at IS NOT NULL
ON CONFLICT (order_id, payee_type) DO UPDATE
SET amount_zmw = EXCLUDED.amount_zmw,
    gross_amount_zmw = EXCLUDED.gross_amount_zmw,
    platform_cut_zmw = EXCLUDED.platform_cut_zmw,
    net_amount_zmw = EXCLUDED.net_amount_zmw,
    status = CASE
      WHEN public.order_payouts.status IN ('accrued', 'queued', 'processing')
        THEN 'settled'
      ELSE public.order_payouts.status
    END,
    settled_at = COALESCE(public.order_payouts.settled_at, EXCLUDED.settled_at);

CREATE OR REPLACE FUNCTION public.queue_confirmed_order_payouts()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
  IF NEW.delivery_confirmed_at IS NULL
     OR LOWER(NEW.delivery_status::TEXT) <> 'delivered' THEN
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

  IF NEW.rider_id IS NOT NULL AND NEW.rider_payout_zmw > 0 THEN
    INSERT INTO public.order_payouts (
      order_id, payee_type, payee_id, account_key, amount_zmw, status,
      idempotency_key, gross_amount_zmw, platform_cut_zmw, net_amount_zmw,
      settled_at
    )
    VALUES (
      NEW.id, 'rider', NEW.rider_id, NULL, NEW.rider_payout_zmw,
      'settled', 'order:' || NEW.id::TEXT || ':rider',
      NEW.delivery_fee_zmw, NEW.platform_delivery_cut_zmw,
      NEW.rider_payout_zmw, NEW.delivery_confirmed_at
    )
    ON CONFLICT (order_id, payee_type) DO UPDATE
    SET amount_zmw = EXCLUDED.amount_zmw,
        gross_amount_zmw = EXCLUDED.gross_amount_zmw,
        platform_cut_zmw = EXCLUDED.platform_cut_zmw,
        net_amount_zmw = EXCLUDED.net_amount_zmw,
        status = CASE
          WHEN public.order_payouts.status IN ('accrued', 'queued', 'processing')
            THEN 'settled'
          ELSE public.order_payouts.status
        END,
        settled_at = COALESCE(
          public.order_payouts.settled_at,
          EXCLUDED.settled_at
        );
  END IF;

  INSERT INTO public.order_payouts (
    order_id, payee_type, payee_id, account_key, amount_zmw, status,
    idempotency_key, gross_amount_zmw, platform_cut_zmw, net_amount_zmw,
    settled_at
  )
  VALUES (
    NEW.id, 'platform', NULL, 'pickapp',
    NEW.platform_commission_total_zmw, 'settled',
    'order:' || NEW.id::TEXT || ':platform',
    COALESCE(NEW.subtotal_zmw, 0) + COALESCE(NEW.delivery_fee_zmw, 0),
    NEW.platform_commission_total_zmw,
    NEW.platform_commission_total_zmw,
    NEW.delivery_confirmed_at
  )
  ON CONFLICT (order_id, payee_type) DO UPDATE
  SET amount_zmw = EXCLUDED.amount_zmw,
      gross_amount_zmw = EXCLUDED.gross_amount_zmw,
      platform_cut_zmw = EXCLUDED.platform_cut_zmw,
      net_amount_zmw = EXCLUDED.net_amount_zmw,
      status = CASE
        WHEN public.order_payouts.status IN ('accrued', 'queued', 'processing')
          THEN 'settled'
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
  SELECT CASE
    WHEN COUNT(*) FILTER (
      WHERE payee_type IN ('vendor', 'rider') AND status = 'failed'
    ) > 0 THEN 'failed'
    WHEN COUNT(*) FILTER (
      WHERE payee_type IN ('vendor', 'rider')
        AND status NOT IN ('paid', 'settled')
    ) = 0 THEN 'paid'
    WHEN COUNT(*) FILTER (
      WHERE payee_type IN ('vendor', 'rider') AND status IN ('paid', 'settled')
    ) > 0 THEN 'partial'
    WHEN COUNT(*) FILTER (
      WHERE payee_type IN ('vendor', 'rider') AND status = 'processing'
    ) > 0 THEN 'processing'
    ELSE 'queued'
  END
  INTO v_status
  FROM public.order_payouts
  WHERE order_id = NEW.order_id;

  UPDATE public.orders
  SET payout_status = v_status
  WHERE id = NEW.order_id
    AND payout_status IS DISTINCT FROM v_status;
  RETURN NEW;
END;
$$;

COMMENT ON TABLE public.order_payouts IS
  'Idempotent per-order split ledger. Rider and PickApp joint-account settlement is recorded at customer delivery confirmation; this is bookkeeping and does not initiate an external transfer.';
COMMENT ON COLUMN public.order_payouts.gross_amount_zmw IS
  'Gross amount attributable to this payee before PickApp commission.';
COMMENT ON COLUMN public.order_payouts.platform_cut_zmw IS
  'PickApp commission deducted from the payee gross amount.';
COMMENT ON COLUMN public.order_payouts.net_amount_zmw IS
  'Net amount attributable to this payee after PickApp commission.';
COMMENT ON COLUMN public.order_payouts.settled_at IS
  'Time the joint-account settlement was recorded, idempotently linked to delivery confirmation.';
