ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS vendor_amount_zmw NUMERIC(12, 2) NOT NULL DEFAULT 0
    CHECK (vendor_amount_zmw >= 0),
  ADD COLUMN IF NOT EXISTS estimated_route_km NUMERIC(8, 2) NOT NULL DEFAULT 0
    CHECK (estimated_route_km >= 0),
  ADD COLUMN IF NOT EXISTS rider_commission_zmw NUMERIC(12, 2) NOT NULL DEFAULT 0
    CHECK (rider_commission_zmw >= 0),
  ADD COLUMN IF NOT EXISTS rider_net_payout_zmw NUMERIC(12, 2) NOT NULL DEFAULT 0
    CHECK (rider_net_payout_zmw >= 0);

UPDATE public.orders
SET vendor_amount_zmw = GREATEST(total_amount - delivery_fee, 0),
    total_amount = GREATEST(total_amount - delivery_fee, 0);

CREATE TABLE IF NOT EXISTS public.rider_delivery_transactions (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_batch_id UUID NOT NULL UNIQUE,
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  customer_id UUID NOT NULL REFERENCES public.profiles(id),
  rider_id UUID NOT NULL REFERENCES public.profiles(id),
  delivery_fee_zmw NUMERIC(12, 2) NOT NULL CHECK (delivery_fee_zmw >= 0),
  estimated_route_km NUMERIC(8, 2) NOT NULL CHECK (estimated_route_km >= 0),
  commission_rate NUMERIC(5, 4) NOT NULL
    CHECK (commission_rate >= 0 AND commission_rate <= 1),
  rider_commission_zmw NUMERIC(12, 2) NOT NULL
    CHECK (rider_commission_zmw >= 0),
  rider_net_payout_zmw NUMERIC(12, 2) NOT NULL
    CHECK (rider_net_payout_zmw >= 0),
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'paid', 'cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT rider_delivery_split_matches_fee
    CHECK (rider_commission_zmw + rider_net_payout_zmw = delivery_fee_zmw)
);

ALTER TABLE public.rider_delivery_transactions ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.rider_delivery_transactions TO authenticated;

DROP POLICY IF EXISTS "Participants read rider delivery transactions"
  ON public.rider_delivery_transactions;
CREATE POLICY "Participants read rider delivery transactions"
  ON public.rider_delivery_transactions
  FOR SELECT TO authenticated
  USING (
    customer_id = auth.uid()
    OR rider_id = auth.uid()
    OR public.current_user_role() = 'admin'::public.user_role
  );

CREATE OR REPLACE FUNCTION public.cancel_rider_delivery_transaction()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.status = 'CANCELLED' AND OLD.status IS DISTINCT FROM NEW.status THEN
    UPDATE public.rider_delivery_transactions
    SET status = 'cancelled', updated_at = NOW()
    WHERE order_batch_id = NEW.order_batch_id
      AND status = 'pending';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS cancel_rider_delivery_transaction
  ON public.orders;
CREATE TRIGGER cancel_rider_delivery_transaction
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.cancel_rider_delivery_transaction();

CREATE OR REPLACE FUNCTION public.get_vendor_pickup_locations(
  p_product_ids UUID[]
)
RETURNS TABLE (
  vendor_id UUID,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  is_fallback BOOLEAN
)
LANGUAGE SQL
STABLE
SECURITY INVOKER
SET search_path = public, pg_temp
AS $$
  SELECT DISTINCT
    v.id,
    COALESCE(ST_Y(v.location::GEOMETRY), -15.3875)::DOUBLE PRECISION,
    COALESCE(ST_X(v.location::GEOMETRY), 28.3228)::DOUBLE PRECISION,
    v.location IS NULL
  FROM public.products p
  JOIN public.vendors v ON v.id = p.vendor_id
  WHERE p.id = ANY(p_product_ids)
    AND v.is_active = TRUE
  ORDER BY v.id;
$$;

REVOKE ALL ON FUNCTION public.get_vendor_pickup_locations(UUID[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_vendor_pickup_locations(UUID[])
  TO authenticated;

DROP FUNCTION IF EXISTS public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT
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
  p_rider_net_payout_zmw NUMERIC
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
  v_straight_line_km DOUBLE PRECISION;
  v_expected_route_km NUMERIC(8, 2);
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
  IF p_estimated_route_km IS NULL OR p_estimated_route_km < 0 THEN
    RAISE EXCEPTION 'Estimated route distance is invalid';
  END IF;
  IF p_delivery_fee IS NULL
     OR p_rider_commission_zmw IS NULL
     OR p_rider_net_payout_zmw IS NULL THEN
    RAISE EXCEPTION 'Delivery price split is required';
  END IF;
  IF p_payment_method IS NULL
     OR p_payment_method NOT IN ('airtel_money', 'mtn_momo', 'card') THEN
    RAISE EXCEPTION 'Unsupported payment method';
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

  SELECT MAX(
    2 * 6371.0088 * ASIN(
      SQRT(
        LEAST(
          1.0,
          POWER(
            SIN(
              RADIANS(
                COALESCE(ST_Y(v.location::GEOMETRY), -15.3875)
                - p_delivery_latitude
              ) / 2
            ),
            2
          )
          + COS(RADIANS(COALESCE(ST_Y(v.location::GEOMETRY), -15.3875)))
          * COS(RADIANS(p_delivery_latitude))
          * POWER(
            SIN(
              RADIANS(
                COALESCE(ST_X(v.location::GEOMETRY), 28.3228)
                - p_delivery_longitude
              ) / 2
            ),
            2
          )
        )
      )
    )
  )
  INTO v_straight_line_km
  FROM public.orders o
  JOIN public.vendors v ON v.id = o.vendor_id
  WHERE o.order_batch_id = v_batch_id;

  IF v_straight_line_km IS NULL OR v_straight_line_km > 3 THEN
    RAISE EXCEPTION 'Outside our 3 km CMA delivery zone';
  END IF;

  v_expected_route_km := round((v_straight_line_km * 1.25)::NUMERIC, 2);
  IF abs(p_estimated_route_km - v_expected_route_km) > 0.03 THEN
    RAISE EXCEPTION 'Estimated route distance does not match pickup locations';
  END IF;

  v_expected_delivery_fee := round(
    LEAST(
      30::NUMERIC,
      GREATEST(
        12::NUMERIC,
        10::NUMERIC + GREATEST(0::NUMERIC, v_expected_route_km - 0.5) * 4.5
      )
    ),
    0
  );
  v_expected_commission := round(v_expected_delivery_fee * 0.15, 2);
  v_expected_net_payout :=
    v_expected_delivery_fee - v_expected_commission;

  IF p_delivery_fee <> v_expected_delivery_fee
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
      estimated_route_km = v_expected_route_km,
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
    rider_net_payout_zmw
  )
  VALUES (
    v_batch_id,
    v_order_id,
    v_customer_id,
    v_rider_id,
    v_expected_delivery_fee,
    v_expected_route_km,
    0.15,
    v_expected_commission,
    v_expected_net_payout
  );

  RETURN QUERY SELECT unnest(v_order_ids);
END;
$$;

REVOKE ALL ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT,
  NUMERIC, NUMERIC, NUMERIC
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT,
  NUMERIC, NUMERIC, NUMERIC
) TO authenticated;
