DO $$
DECLARE
  v_subtotal_expression TEXT;
  v_delivery_fee_expression TEXT;
  v_total_expression TEXT;
  v_pickup_zone_expression TEXT;
  v_market_zone_expression TEXT;
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'subtotal_zmw'
  ) THEN
    v_subtotal_expression := 'o.subtotal_zmw';
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'vendor_amount_zmw'
  ) THEN
    v_subtotal_expression := 'o.vendor_amount_zmw';
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'total_amount'
  ) THEN
    v_subtotal_expression := 'o.total_amount';
  ELSE
    RAISE EXCEPTION 'No supported order subtotal column exists';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'delivery_fee_zmw'
  ) THEN
    v_delivery_fee_expression := 'o.delivery_fee_zmw';
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'delivery_fee'
  ) THEN
    v_delivery_fee_expression := 'o.delivery_fee';
  ELSE
    v_delivery_fee_expression := '0::NUMERIC';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'total_zmw'
  ) THEN
    v_total_expression := 'o.total_zmw';
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'total_amount'
  ) THEN
    v_total_expression := FORMAT(
      'COALESCE(o.total_amount, 0) + COALESCE(%s, 0)',
      v_delivery_fee_expression
    );
  ELSE
    RAISE EXCEPTION 'No supported order total column exists';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'orders'
      AND column_name = 'pickup_zone'
  ) THEN
    v_pickup_zone_expression := 'o.pickup_zone::TEXT';
  ELSE
    v_pickup_zone_expression := 'NULL::TEXT';
  END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'vendors'
      AND column_name = 'market_zone'
  ) THEN
    v_market_zone_expression := 'v.market_zone::TEXT';
  ELSIF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'vendors'
      AND column_name = 'zone'
  ) THEN
    v_market_zone_expression := 'v.zone::TEXT';
  ELSE
    v_market_zone_expression := 'NULL::TEXT';
  END IF;

  EXECUTE FORMAT(
    'CREATE OR REPLACE VIEW public.admin_cooperative_earnings_orders AS
      SELECT
        o.id,
        o.vendor_id,
        %1$s::NUMERIC AS subtotal_zmw,
        COALESCE(%2$s, 0)::NUMERIC AS delivery_fee_zmw,
        COALESCE(%3$s, 0)::NUMERIC AS total_zmw,
        %4$s AS pickup_zone,
        %5$s AS market_zone,
        v.name::TEXT AS vendor_name,
        NULL::TEXT AS escrow_status,
        o.delivery_status::TEXT AS delivery_status,
        o.delivery_confirmed_at,
        o.coop_store_commission_zmw,
        o.coop_delivery_cut_zmw,
        o.coop_store_payout_zmw,
        o.coop_rider_payout_zmw
      FROM public.orders o
      LEFT JOIN public.vendors v ON v.id = o.vendor_id',
    v_subtotal_expression,
    v_delivery_fee_expression,
    v_total_expression,
    v_pickup_zone_expression,
    v_market_zone_expression
  );
  REVOKE ALL ON public.admin_cooperative_earnings_orders
    FROM PUBLIC, anon, authenticated;
END;
$$;

DO $$
BEGIN
  IF to_regprocedure(
    'public.admin_cooperative_earnings_legacy(text)'
  ) IS NULL THEN
    ALTER FUNCTION public.admin_cooperative_earnings(TEXT)
      RENAME TO admin_cooperative_earnings_legacy;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_cooperative_earnings_legacy(TEXT)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_cooperative_earnings(p_range TEXT)
RETURNS JSONB
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_now_local TIMESTAMP WITHOUT TIME ZONE :=
    NOW() AT TIME ZONE 'Africa/Lusaka';
  v_start_local TIMESTAMP WITHOUT TIME ZONE;
  v_report JSONB;
  v_payout_summary JSONB;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE = '42501';
  END IF;

  IF p_range IS NULL OR p_range NOT IN ('today', '7d', '30d', 'all') THEN
    RAISE EXCEPTION 'Range must be today, 7d, 30d, or all';
  END IF;

  v_start_local := CASE p_range
    WHEN 'today' THEN DATE_TRUNC('day', v_now_local)
    WHEN '7d' THEN DATE_TRUNC('day', v_now_local) - INTERVAL '6 days'
    WHEN '30d' THEN DATE_TRUNC('day', v_now_local) - INTERVAL '29 days'
    ELSE NULL
  END;

  v_report := public.admin_cooperative_earnings_legacy(p_range);

  WITH completed AS (
    SELECT o.id
    FROM public.orders o
    WHERE LOWER(o.delivery_status::TEXT) = 'delivered'
      AND o.delivery_confirmed_at IS NOT NULL
      AND (
        v_start_local IS NULL
        OR o.delivery_confirmed_at AT TIME ZONE 'Africa/Lusaka'
          >= v_start_local
      )
      AND o.delivery_confirmed_at AT TIME ZONE 'Africa/Lusaka'
        <= v_now_local
  ),
  relevant_payouts AS (
    SELECT p.order_id, p.amount_zmw, p.status
    FROM public.order_payouts p
    JOIN completed c ON c.id = p.order_id
    WHERE p.payee_type IN ('vendor', 'rider')
  ),
  payout_totals AS (
    SELECT
      COALESCE(
        SUM(amount_zmw) FILTER (
          WHERE status IN ('accrued', 'queued', 'processing', 'failed')
        ),
        0
      ) AS pending_payables,
      COALESCE(SUM(amount_zmw) FILTER (WHERE status = 'paid'), 0)
        AS settled_payouts
    FROM relevant_payouts
  ),
  order_totals AS (
    SELECT
      COUNT(*) FILTER (WHERE has_pending)::INTEGER AS pending_order_count,
      COUNT(*) FILTER (WHERE fully_settled)::INTEGER AS settled_order_count
    FROM (
      SELECT
        order_id,
        BOOL_OR(status IN ('accrued', 'queued', 'processing', 'failed'))
          AS has_pending,
        BOOL_AND(status = 'paid') AS fully_settled
      FROM relevant_payouts
      GROUP BY order_id
    ) per_order
  )
  SELECT JSONB_BUILD_OBJECT(
    'pending_payables', payout_totals.pending_payables,
    'settled_payouts', payout_totals.settled_payouts,
    'pending_order_count', order_totals.pending_order_count,
    'settled_order_count', order_totals.settled_order_count
  )
  INTO v_payout_summary
  FROM payout_totals, order_totals;

  RETURN JSONB_SET(
    v_report,
    '{summary}',
    COALESCE(v_report -> 'summary', '{}'::JSONB) || v_payout_summary,
    TRUE
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_cooperative_earnings(TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cooperative_earnings(TEXT)
  TO authenticated, service_role;
