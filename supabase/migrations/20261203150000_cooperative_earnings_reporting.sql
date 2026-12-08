ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS coop_store_commission_rate NUMERIC(5, 4)
    NOT NULL DEFAULT 0.1000,
  ADD COLUMN IF NOT EXISTS coop_store_commission_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS coop_delivery_cut_rate NUMERIC(5, 4)
    NOT NULL DEFAULT 0.1500,
  ADD COLUMN IF NOT EXISTS coop_delivery_cut_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS coop_store_payout_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS coop_rider_payout_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS coop_earnings_recorded_at TIMESTAMPTZ;

DO $$
DECLARE
  v_constraint RECORD;
BEGIN
  FOR v_constraint IN
    SELECT *
    FROM (
      VALUES
        (
          'orders_coop_store_commission_rate_check',
          'CHECK (coop_store_commission_rate BETWEEN 0 AND 1)'
        ),
        (
          'orders_coop_delivery_cut_rate_check',
          'CHECK (coop_delivery_cut_rate BETWEEN 0 AND 1)'
        ),
        (
          'orders_coop_store_commission_amount_check',
          'CHECK (coop_store_commission_zmw >= 0)'
        ),
        (
          'orders_coop_delivery_cut_amount_check',
          'CHECK (coop_delivery_cut_zmw >= 0)'
        ),
        (
          'orders_coop_store_payout_amount_check',
          'CHECK (coop_store_payout_zmw >= 0)'
        ),
        (
          'orders_coop_rider_payout_amount_check',
          'CHECK (coop_rider_payout_zmw >= 0)'
        )
    ) AS constraints_to_add(constraint_name, definition)
  LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM pg_constraint
      WHERE conrelid = 'public.orders'::REGCLASS
        AND conname = v_constraint.constraint_name
    ) THEN
      EXECUTE format(
        'ALTER TABLE public.orders ADD CONSTRAINT %I %s',
        v_constraint.constraint_name,
        v_constraint.definition
      );
    END IF;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.calculate_cooperative_order_earnings()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_order_json JSONB := TO_JSONB(NEW);
  v_subtotal NUMERIC := COALESCE(
    NULLIF(v_order_json ->> 'subtotal_zmw', '')::NUMERIC,
    NULLIF(v_order_json ->> 'vendor_amount_zmw', '')::NUMERIC,
    NULLIF(v_order_json ->> 'total_amount', '')::NUMERIC,
    0
  );
  v_delivery_fee NUMERIC := COALESCE(
    NULLIF(v_order_json ->> 'delivery_fee_zmw', '')::NUMERIC,
    NULLIF(v_order_json ->> 'delivery_fee', '')::NUMERIC,
    0
  );
BEGIN
  NEW.coop_store_commission_rate := 0.1000;
  NEW.coop_store_commission_zmw :=
    ROUND(v_subtotal * NEW.coop_store_commission_rate, 2);
  NEW.coop_delivery_cut_rate := 0.1500;
  NEW.coop_delivery_cut_zmw :=
    ROUND(v_delivery_fee * NEW.coop_delivery_cut_rate, 2);
  NEW.coop_store_payout_zmw := GREATEST(
    0,
    v_subtotal - NEW.coop_store_commission_zmw
  );
  NEW.coop_rider_payout_zmw := GREATEST(
    0,
    v_delivery_fee - NEW.coop_delivery_cut_zmw
  );
  NEW.coop_earnings_recorded_at :=
    COALESCE(NEW.coop_earnings_recorded_at, NOW());
  RETURN NEW;
END;
$$;

UPDATE public.orders
SET coop_store_commission_rate = 0.1000,
    coop_store_commission_zmw = ROUND(
      COALESCE(
        NULLIF(TO_JSONB(orders) ->> 'subtotal_zmw', '')::NUMERIC,
        NULLIF(TO_JSONB(orders) ->> 'vendor_amount_zmw', '')::NUMERIC,
        NULLIF(TO_JSONB(orders) ->> 'total_amount', '')::NUMERIC,
        0
      ) * 0.1000,
      2
    ),
    coop_delivery_cut_rate = 0.1500,
    coop_delivery_cut_zmw = ROUND(
      COALESCE(
        NULLIF(TO_JSONB(orders) ->> 'delivery_fee_zmw', '')::NUMERIC,
        NULLIF(TO_JSONB(orders) ->> 'delivery_fee', '')::NUMERIC,
        0
      ) * 0.1500,
      2
    ),
    coop_store_payout_zmw = GREATEST(
      0,
      COALESCE(
        NULLIF(TO_JSONB(orders) ->> 'subtotal_zmw', '')::NUMERIC,
        NULLIF(TO_JSONB(orders) ->> 'vendor_amount_zmw', '')::NUMERIC,
        NULLIF(TO_JSONB(orders) ->> 'total_amount', '')::NUMERIC,
        0
      )
      -
      ROUND(
        COALESCE(
          NULLIF(TO_JSONB(orders) ->> 'subtotal_zmw', '')::NUMERIC,
          NULLIF(TO_JSONB(orders) ->> 'vendor_amount_zmw', '')::NUMERIC,
          NULLIF(TO_JSONB(orders) ->> 'total_amount', '')::NUMERIC,
          0
        ) * 0.1000,
        2
      )
    ),
    coop_rider_payout_zmw = GREATEST(
      0,
      COALESCE(
        NULLIF(TO_JSONB(orders) ->> 'delivery_fee_zmw', '')::NUMERIC,
        NULLIF(TO_JSONB(orders) ->> 'delivery_fee', '')::NUMERIC,
        0
      )
      -
      ROUND(
        COALESCE(
          NULLIF(TO_JSONB(orders) ->> 'delivery_fee_zmw', '')::NUMERIC,
          NULLIF(TO_JSONB(orders) ->> 'delivery_fee', '')::NUMERIC,
          0
        ) * 0.1500,
        2
      )
    ),
    coop_earnings_recorded_at = COALESCE(
      NULLIF(TO_JSONB(orders) ->> 'delivery_confirmed_at', '')::TIMESTAMPTZ,
      NULLIF(TO_JSONB(orders) ->> 'created_at', '')::TIMESTAMPTZ,
      NOW()
    )
WHERE coop_earnings_recorded_at IS NULL;

DROP TRIGGER IF EXISTS orders_calculate_cooperative_earnings
  ON public.orders;
CREATE TRIGGER orders_calculate_cooperative_earnings
  BEFORE INSERT OR UPDATE ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.calculate_cooperative_order_earnings();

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
    v_total_expression := format(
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
  ELSE
    v_market_zone_expression := 'v.zone::TEXT';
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
        o.escrow_status::TEXT AS escrow_status,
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

CREATE INDEX IF NOT EXISTS idx_orders_completed_earnings
  ON public.orders(delivery_confirmed_at)
  WHERE delivery_status = 'delivered'
    AND delivery_confirmed_at IS NOT NULL;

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
  v_result JSONB;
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

  IF p_range = 'all' THEN
    SELECT MIN(o.delivery_confirmed_at AT TIME ZONE 'Africa/Lusaka')
    INTO v_start_local
    FROM public.admin_cooperative_earnings_orders o
    WHERE o.delivery_status = 'delivered'
      AND o.delivery_confirmed_at IS NOT NULL;
  END IF;

  WITH completed AS (
    SELECT
      o.id,
      o.vendor_id,
      o.pickup_zone,
      o.subtotal_zmw,
      o.delivery_fee_zmw,
      o.total_zmw,
      o.escrow_status,
      o.coop_store_commission_zmw,
      o.coop_delivery_cut_zmw,
      o.coop_store_payout_zmw,
      o.coop_rider_payout_zmw,
      o.delivery_confirmed_at AT TIME ZONE 'Africa/Lusaka' AS completed_local,
      o.vendor_name,
      o.market_zone
    FROM public.admin_cooperative_earnings_orders o
    WHERE o.delivery_status = 'delivered'
      AND o.delivery_confirmed_at IS NOT NULL
      AND (v_start_local IS NULL OR
           (o.delivery_confirmed_at AT TIME ZONE 'Africa/Lusaka')
             >= v_start_local)
      AND (o.delivery_confirmed_at AT TIME ZONE 'Africa/Lusaka')
            <= v_now_local
  ),
  summary AS (
    SELECT
      COALESCE(SUM(subtotal_zmw), 0) AS gross_order_subtotal,
      COALESCE(SUM(delivery_fee_zmw), 0) AS gross_delivery_fees,
      COALESCE(SUM(coop_store_commission_zmw), 0) AS store_commission_earned,
      COALESCE(SUM(coop_delivery_cut_zmw), 0) AS delivery_cut_earned,
      COALESCE(
        SUM(coop_store_commission_zmw + coop_delivery_cut_zmw),
        0
      ) AS cooperative_gross_take,
      COALESCE(
        SUM(total_zmw) FILTER (
          WHERE LOWER(escrow_status) IN ('held', 'pending', 'unpaid')
        ),
        0
      ) AS held_pending_escrow,
      COALESCE(
        SUM(coop_store_payout_zmw + coop_rider_payout_zmw) FILTER (
          WHERE LOWER(escrow_status) = 'released'
        ),
        0
      ) AS released_payouts,
      COUNT(*) FILTER (
        WHERE LOWER(escrow_status) IN ('held', 'pending', 'unpaid')
      ) AS held_order_count,
      COUNT(*) FILTER (
        WHERE LOWER(escrow_status) = 'released'
      ) AS released_order_count
    FROM completed
  ),
  bucket_span AS (
    SELECT series.bucket_local
    FROM GENERATE_SERIES(
      CASE
        WHEN p_range = 'today' THEN DATE_TRUNC('hour', v_start_local)
        ELSE DATE_TRUNC('day', v_start_local)
      END,
      CASE
        WHEN p_range = 'today' THEN DATE_TRUNC('hour', v_now_local)
        ELSE DATE_TRUNC('day', v_now_local)
      END,
      CASE
        WHEN p_range = 'today' THEN INTERVAL '1 hour'
        ELSE INTERVAL '1 day'
      END
    ) AS series(bucket_local)
    WHERE v_start_local IS NOT NULL
  ),
  bucket_totals AS (
    SELECT
      b.bucket_local,
      COUNT(c.id) AS order_count,
      COALESCE(SUM(c.coop_store_commission_zmw + c.coop_delivery_cut_zmw), 0)
        AS cooperative_take,
      COALESCE(SUM(c.coop_store_commission_zmw), 0) AS store_commission,
      COALESCE(SUM(c.coop_delivery_cut_zmw), 0) AS delivery_cut,
      COALESCE(SUM(c.coop_rider_payout_zmw), 0) AS rider_payout,
      COALESCE(SUM(c.coop_store_payout_zmw), 0) AS store_payout
    FROM bucket_span b
    LEFT JOIN completed c
      ON CASE
        WHEN p_range = 'today'
          THEN DATE_TRUNC('hour', c.completed_local)
        ELSE DATE_TRUNC('day', c.completed_local)
      END = b.bucket_local
    GROUP BY b.bucket_local
  ),
  vendor_totals AS (
    SELECT
      COALESCE(c.vendor_id::TEXT, '') AS vendor_id,
      COALESCE(NULLIF(BTRIM(c.vendor_name), ''), 'Unassigned store') AS label,
      COUNT(*) AS order_count,
      COALESCE(SUM(c.subtotal_zmw), 0) AS gross_subtotal,
      COALESCE(SUM(c.coop_store_commission_zmw), 0) AS store_commission,
      COALESCE(SUM(c.coop_delivery_cut_zmw), 0) AS delivery_cut,
      COALESCE(SUM(c.coop_store_commission_zmw + c.coop_delivery_cut_zmw), 0)
        AS cooperative_take,
      COALESCE(SUM(c.coop_store_payout_zmw), 0) AS store_payout,
      COALESCE(SUM(c.coop_rider_payout_zmw), 0) AS rider_payout
    FROM completed c
    GROUP BY c.vendor_id, c.vendor_name
  ),
  zone_totals AS (
    SELECT
      COALESCE(
        NULLIF(BTRIM(c.pickup_zone), ''),
        NULLIF(BTRIM(c.market_zone), ''),
        'Unspecified'
      ) AS label,
      COUNT(*) AS order_count,
      COALESCE(SUM(c.subtotal_zmw), 0) AS gross_subtotal,
      COALESCE(SUM(c.coop_store_commission_zmw), 0) AS store_commission,
      COALESCE(SUM(c.coop_delivery_cut_zmw), 0) AS delivery_cut,
      COALESCE(SUM(c.coop_store_commission_zmw + c.coop_delivery_cut_zmw), 0)
        AS cooperative_take,
      COALESCE(SUM(c.coop_store_payout_zmw), 0) AS store_payout,
      COALESCE(SUM(c.coop_rider_payout_zmw), 0) AS rider_payout
    FROM completed c
    GROUP BY 1
  ),
  series_json AS (
    SELECT COALESCE(
      JSONB_AGG(
        JSONB_BUILD_OBJECT(
          'label',
          CASE
            WHEN p_range = 'today' THEN TO_CHAR(bucket_local, 'HH24:00')
            ELSE TO_CHAR(bucket_local, 'YYYY-MM-DD')
          END,
          'order_count', order_count,
          'cooperative_take', cooperative_take,
          'store_commission', store_commission,
          'delivery_cut', delivery_cut,
          'rider_payout', rider_payout,
          'store_payout', store_payout
        )
        ORDER BY bucket_local
      ),
      '[]'::JSONB
    ) AS rows
    FROM bucket_totals
  ),
  vendors_json AS (
    SELECT COALESCE(
      JSONB_AGG(
        JSONB_BUILD_OBJECT(
          'label', label,
          'order_count', order_count,
          'gross_subtotal', gross_subtotal,
          'store_commission', store_commission,
          'delivery_cut', delivery_cut,
          'cooperative_take', cooperative_take,
          'store_payout', store_payout,
          'rider_payout', rider_payout
        )
        ORDER BY cooperative_take DESC
      ),
      '[]'::JSONB
    ) AS rows
    FROM vendor_totals
  ),
  zones_json AS (
    SELECT COALESCE(
      JSONB_AGG(
        JSONB_BUILD_OBJECT(
          'label', label,
          'order_count', order_count,
          'gross_subtotal', gross_subtotal,
          'store_commission', store_commission,
          'delivery_cut', delivery_cut,
          'cooperative_take', cooperative_take,
          'store_payout', store_payout,
          'rider_payout', rider_payout
        )
        ORDER BY cooperative_take DESC
      ),
      '[]'::JSONB
    ) AS rows
    FROM zone_totals
  )
  SELECT JSONB_BUILD_OBJECT(
    'range', p_range,
    'currency', 'ZMW',
    'summary', JSONB_BUILD_OBJECT(
      'gross_order_subtotal', summary.gross_order_subtotal,
      'gross_delivery_fees', summary.gross_delivery_fees,
      'store_commission_earned', summary.store_commission_earned,
      'delivery_cut_earned', summary.delivery_cut_earned,
      'cooperative_gross_take', summary.cooperative_gross_take,
      'held_pending_escrow', summary.held_pending_escrow,
      'released_payouts', summary.released_payouts,
      'held_order_count', summary.held_order_count,
      'released_order_count', summary.released_order_count
    ),
    'series', series_json.rows,
    'vendors', vendors_json.rows,
    'zones', zones_json.rows
  )
  INTO v_result
  FROM summary, series_json, vendors_json, zones_json;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_cooperative_earnings(TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cooperative_earnings(TEXT)
  TO authenticated;
