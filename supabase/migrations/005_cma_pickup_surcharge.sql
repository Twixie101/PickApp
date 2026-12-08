CREATE OR REPLACE FUNCTION public.haversine_distance_km(
  p_from_latitude DOUBLE PRECISION,
  p_from_longitude DOUBLE PRECISION,
  p_to_latitude DOUBLE PRECISION,
  p_to_longitude DOUBLE PRECISION
)
RETURNS DOUBLE PRECISION
LANGUAGE SQL
IMMUTABLE
STRICT
PARALLEL SAFE
SET search_path = pg_catalog
AS $$
  SELECT 2 * 6371.0088 * ASIN(
    SQRT(
      LEAST(
        1.0,
        POWER(
          SIN(RADIANS(p_to_latitude - p_from_latitude) / 2),
          2
        )
        + COS(RADIANS(p_from_latitude))
        * COS(RADIANS(p_to_latitude))
        * POWER(
          SIN(RADIANS(p_to_longitude - p_from_longitude) / 2),
          2
        )
      )
    )
  );
$$;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS base_delivery_fee_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0 CHECK (base_delivery_fee_zmw >= 0),
  ADD COLUMN IF NOT EXISTS out_of_zone_pickup_fee_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0 CHECK (out_of_zone_pickup_fee_zmw >= 0),
  ADD COLUMN IF NOT EXISTS delivery_distance_km NUMERIC(8, 2)
    NOT NULL DEFAULT 0 CHECK (delivery_distance_km >= 0),
  ADD COLUMN IF NOT EXISTS pickup_distance_from_cma_km NUMERIC(8, 2)
    NOT NULL DEFAULT 0 CHECK (pickup_distance_from_cma_km >= 0),
  ADD COLUMN IF NOT EXISTS out_of_zone_pickup_km NUMERIC(8, 2)
    NOT NULL DEFAULT 0 CHECK (out_of_zone_pickup_km >= 0);

UPDATE public.orders
SET base_delivery_fee_zmw = delivery_fee,
    delivery_distance_km = estimated_route_km;

ALTER TABLE public.orders
  ADD CONSTRAINT orders_delivery_fee_breakdown_matches_total
  CHECK (base_delivery_fee_zmw + out_of_zone_pickup_fee_zmw = delivery_fee);

ALTER TABLE public.rider_delivery_transactions
  ADD COLUMN IF NOT EXISTS base_delivery_fee_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0 CHECK (base_delivery_fee_zmw >= 0),
  ADD COLUMN IF NOT EXISTS out_of_zone_pickup_fee_zmw NUMERIC(12, 2)
    NOT NULL DEFAULT 0 CHECK (out_of_zone_pickup_fee_zmw >= 0),
  ADD COLUMN IF NOT EXISTS delivery_distance_km NUMERIC(8, 2)
    NOT NULL DEFAULT 0 CHECK (delivery_distance_km >= 0),
  ADD COLUMN IF NOT EXISTS pickup_distance_from_cma_km NUMERIC(8, 2)
    NOT NULL DEFAULT 0 CHECK (pickup_distance_from_cma_km >= 0),
  ADD COLUMN IF NOT EXISTS out_of_zone_pickup_km NUMERIC(8, 2)
    NOT NULL DEFAULT 0 CHECK (out_of_zone_pickup_km >= 0);

UPDATE public.rider_delivery_transactions
SET base_delivery_fee_zmw = delivery_fee_zmw,
    delivery_distance_km = estimated_route_km;

ALTER TABLE public.rider_delivery_transactions
  ADD CONSTRAINT rider_delivery_fee_breakdown_matches_total
  CHECK (base_delivery_fee_zmw + out_of_zone_pickup_fee_zmw = delivery_fee_zmw);

DROP FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT,
  NUMERIC, NUMERIC, NUMERIC
);

CREATE FUNCTION public.create_customer_orders_with_payment(
  p_items JSONB,
  p_delivery_address TEXT,
  p_requested_rider UUID,
  p_delivery_latitude DOUBLE PRECISION,
  p_delivery_longitude DOUBLE PRECISION,
  p_delivery_fee NUMERIC,
  p_payment_method TEXT,
  p_estimated_route_km NUMERIC,
  p_rider_commission_zmw NUMERIC,
  p_rider_net_payout_zmw NUMERIC,
  p_base_delivery_fee_zmw NUMERIC,
  p_out_of_zone_pickup_fee_zmw NUMERIC,
  p_pickup_distance_from_cma_km NUMERIC,
  p_out_of_zone_pickup_km NUMERIC
)
RETURNS SETOF UUID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order_ids UUID[];
  v_order_id UUID;
  v_batch_id UUID;
  v_customer_id UUID;
  v_rider_id UUID;
  v_delivery_straight_line_km DOUBLE PRECISION;
  v_pickup_distance_from_cma_raw DOUBLE PRECISION;
  v_out_of_zone_pickup_km_raw DOUBLE PRECISION;
  v_pickup_distance_from_cma_km NUMERIC(8, 2);
  v_out_of_zone_pickup_km NUMERIC(8, 2);
  v_delivery_distance_km NUMERIC(8, 2);
  v_base_delivery_fee_zmw NUMERIC(12, 2);
  v_out_of_zone_pickup_fee_zmw NUMERIC(12, 2);
  v_expected_delivery_fee NUMERIC(12, 2);
  v_expected_commission NUMERIC(12, 2);
  v_expected_net_payout NUMERIC(12, 2);
BEGIN
  IF p_delivery_latitude IS NULL OR p_delivery_longitude IS NULL THEN
    RAISE EXCEPTION 'Delivery coordinates are required for distance pricing';
  END IF;
  IF p_delivery_latitude NOT BETWEEN -90 AND 90
     OR p_delivery_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Delivery coordinates are invalid';
  END IF;
  IF p_payment_method IS NULL
     OR p_payment_method NOT IN ('airtel_money', 'mtn_momo', 'card') THEN
    RAISE EXCEPTION 'Unsupported payment method';
  END IF;
  IF p_delivery_fee IS NULL
     OR p_estimated_route_km IS NULL
     OR p_rider_commission_zmw IS NULL
     OR p_rider_net_payout_zmw IS NULL
     OR p_base_delivery_fee_zmw IS NULL
     OR p_out_of_zone_pickup_fee_zmw IS NULL
     OR p_pickup_distance_from_cma_km IS NULL
     OR p_out_of_zone_pickup_km IS NULL THEN
    RAISE EXCEPTION 'Delivery quote and payout split are required';
  END IF;

  SELECT array_agg(created.order_id ORDER BY created.order_id)
  INTO v_order_ids
  FROM public.create_customer_orders(
    p_items,
    p_delivery_address,
    p_requested_rider,
    p_delivery_latitude,
    p_delivery_longitude
  ) AS created(order_id);

  IF v_order_ids IS NULL OR cardinality(v_order_ids) = 0 THEN
    RAISE EXCEPTION 'Order creation returned no orders';
  END IF;

  v_order_id := v_order_ids[1];
  SELECT o.order_batch_id, o.customer_id, o.rider_id
  INTO v_batch_id, v_customer_id, v_rider_id
  FROM public.orders o
  WHERE o.id = v_order_id;

  SELECT
    MAX(
      public.haversine_distance_km(
        COALESCE(ST_Y(v.location::GEOMETRY), -15.3875),
        COALESCE(ST_X(v.location::GEOMETRY), 28.3228),
        p_delivery_latitude,
        p_delivery_longitude
      )
    ),
    MAX(
      public.haversine_distance_km(
        -15.4167,
        28.2833,
        COALESCE(ST_Y(v.location::GEOMETRY), -15.3875),
        COALESCE(ST_X(v.location::GEOMETRY), 28.3228)
      )
    )
  INTO v_delivery_straight_line_km, v_pickup_distance_from_cma_raw
  FROM public.orders o
  JOIN public.vendors v ON v.id = o.vendor_id
  WHERE o.order_batch_id = v_batch_id;

  IF v_delivery_straight_line_km IS NULL
     OR v_pickup_distance_from_cma_raw IS NULL THEN
    RAISE EXCEPTION 'Could not calculate vendor pickup distance';
  END IF;

  v_delivery_distance_km :=
    round((v_delivery_straight_line_km * 1.25)::NUMERIC, 2);
  v_out_of_zone_pickup_km_raw :=
    GREATEST(0, v_pickup_distance_from_cma_raw - 3);
  v_pickup_distance_from_cma_km :=
    round(v_pickup_distance_from_cma_raw::NUMERIC, 2);
  v_out_of_zone_pickup_km := round(
    v_out_of_zone_pickup_km_raw::NUMERIC,
    2
  );
  v_base_delivery_fee_zmw := round(
    GREATEST(
      12::NUMERIC,
      10::NUMERIC + GREATEST(0::NUMERIC, v_delivery_distance_km - 0.5) * 4.5
    ),
    0
  );
  v_out_of_zone_pickup_fee_zmw := CASE
    WHEN v_pickup_distance_from_cma_raw > 3 THEN round(
      (10 + v_out_of_zone_pickup_km_raw * 5)::NUMERIC,
      0
    )
    ELSE 0
  END;
  v_expected_delivery_fee :=
    v_base_delivery_fee_zmw + v_out_of_zone_pickup_fee_zmw;
  v_expected_commission := round(v_expected_delivery_fee * 0.15, 2);
  v_expected_net_payout := v_expected_delivery_fee - v_expected_commission;

  IF abs(p_estimated_route_km - v_delivery_distance_km) > 0.03
     OR abs(p_pickup_distance_from_cma_km - v_pickup_distance_from_cma_raw) > 0.03
     OR abs(p_out_of_zone_pickup_km - v_out_of_zone_pickup_km_raw) > 0.03 THEN
    RAISE EXCEPTION 'Delivery distances do not match vendor pickup locations';
  END IF;
  IF p_base_delivery_fee_zmw <> v_base_delivery_fee_zmw
     OR p_out_of_zone_pickup_fee_zmw <> v_out_of_zone_pickup_fee_zmw
     OR p_delivery_fee <> v_expected_delivery_fee
     OR p_rider_commission_zmw <> v_expected_commission
     OR p_rider_net_payout_zmw <> v_expected_net_payout THEN
    RAISE EXCEPTION 'Delivery fee or rider payout split is invalid';
  END IF;

  UPDATE public.orders
  SET vendor_amount_zmw = total_amount,
      updated_at = NOW()
  WHERE order_batch_id = v_batch_id;

  UPDATE public.orders
  SET delivery_fee = v_expected_delivery_fee,
      base_delivery_fee_zmw = v_base_delivery_fee_zmw,
      out_of_zone_pickup_fee_zmw = v_out_of_zone_pickup_fee_zmw,
      estimated_route_km = v_delivery_distance_km,
      delivery_distance_km = v_delivery_distance_km,
      pickup_distance_from_cma_km = v_pickup_distance_from_cma_km,
      out_of_zone_pickup_km = v_out_of_zone_pickup_km,
      rider_commission_zmw = v_expected_commission,
      rider_net_payout_zmw = v_expected_net_payout,
      updated_at = NOW()
  WHERE id = v_order_id;

  INSERT INTO public.rider_delivery_transactions (
    order_batch_id,
    order_id,
    customer_id,
    rider_id,
    delivery_fee_zmw,
    estimated_route_km,
    commission_rate,
    rider_commission_zmw,
    rider_net_payout_zmw,
    base_delivery_fee_zmw,
    out_of_zone_pickup_fee_zmw,
    delivery_distance_km,
    pickup_distance_from_cma_km,
    out_of_zone_pickup_km
  )
  VALUES (
    v_batch_id,
    v_order_id,
    v_customer_id,
    v_rider_id,
    v_expected_delivery_fee,
    v_delivery_distance_km,
    0.15,
    v_expected_commission,
    v_expected_net_payout,
    v_base_delivery_fee_zmw,
    v_out_of_zone_pickup_fee_zmw,
    v_delivery_distance_km,
    v_pickup_distance_from_cma_km,
    v_out_of_zone_pickup_km
  );

  RETURN QUERY SELECT unnest(v_order_ids);
END;
$$;

REVOKE ALL ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT,
  NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT,
  NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC
) TO authenticated;
