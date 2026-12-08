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
        POWER(SIN(RADIANS(p_to_latitude - p_from_latitude) / 2), 2)
        + COS(RADIANS(p_from_latitude))
        * COS(RADIANS(p_to_latitude))
        * POWER(SIN(RADIANS(p_to_longitude - p_from_longitude) / 2), 2)
      )
    )
  );
$$;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS order_batch_id UUID;

UPDATE public.orders
SET batch_id = COALESCE(batch_id, id),
    order_batch_id = COALESCE(order_batch_id, batch_id, id);

ALTER TABLE public.orders
  ALTER COLUMN order_batch_id SET NOT NULL;

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_payment_method_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_payment_method_check
  CHECK (payment_method IN ('mtn_momo', 'airtel_money', 'cash', 'card'));

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_status_check;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_status_check
  CHECK (status IN (
    'pending', 'accepted', 'picking_up', 'in_transit', 'delivered', 'cancelled',
    'PENDING_PAYMENT', 'IN_ESCROW', 'PICKED_UP_VERIFIED',
    'DELIVERED_VERIFIED', 'RELEASED_TO_VENDOR', 'DISPUTED', 'CANCELLED'
  ));

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE OR REPLACE FUNCTION public.sync_order_batch_ids()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SET search_path = pg_catalog, public
AS $$
BEGIN
  IF NEW.batch_id IS NULL AND NEW.order_batch_id IS NULL THEN
    NEW.batch_id := gen_random_uuid();
    NEW.order_batch_id := NEW.batch_id;
  ELSIF NEW.batch_id IS NULL THEN
    NEW.batch_id := NEW.order_batch_id;
  ELSIF NEW.order_batch_id IS NULL THEN
    NEW.order_batch_id := NEW.batch_id;
  ELSIF NEW.batch_id IS DISTINCT FROM NEW.order_batch_id THEN
    RAISE EXCEPTION 'Order batch identifiers must match';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS sync_order_batch_ids ON public.orders;
CREATE TRIGGER sync_order_batch_ids
  BEFORE INSERT OR UPDATE OF batch_id, order_batch_id ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.sync_order_batch_ids();

CREATE OR REPLACE FUNCTION public.create_customer_orders(
  p_items JSONB,
  p_delivery_address TEXT,
  p_requested_rider UUID,
  p_delivery_latitude DOUBLE PRECISION DEFAULT NULL,
  p_delivery_longitude DOUBLE PRECISION DEFAULT NULL
)
RETURNS SETOF UUID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_customer_id UUID := auth.uid();
  v_vendor RECORD;
  v_order_id UUID;
  v_batch_id UUID := gen_random_uuid();
  v_rider_available BOOLEAN;
BEGIN
  IF v_customer_id IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'customer'::public.user_role THEN
    RAISE EXCEPTION 'Only authenticated customers can create orders';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
    RAISE EXCEPTION 'Order items must be a JSON array';
  END IF;
  IF jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Order must contain at least one item';
  END IF;
  IF p_delivery_address IS NULL OR length(btrim(p_delivery_address)) = 0 THEN
    RAISE EXCEPTION 'Delivery address is required';
  END IF;
  IF (p_delivery_latitude IS NULL) <> (p_delivery_longitude IS NULL)
     OR p_delivery_latitude NOT BETWEEN -90 AND 90
     OR p_delivery_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Delivery coordinates are invalid';
  END IF;

  SELECT rp.is_available
  INTO v_rider_available
  FROM public.rider_presence rp
  JOIN public.profiles pr ON pr.id = rp.rider_id
  WHERE rp.rider_id = p_requested_rider
    AND pr.role = 'rider'
  FOR UPDATE OF rp;
  IF p_requested_rider IS NULL OR NOT FOUND OR NOT v_rider_available THEN
    RAISE EXCEPTION 'Select an available rider';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_to_recordset(p_items)
      AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
    WHERE item.product_id IS NULL
       OR item.quantity IS NULL
       OR item.quantity < 1
       OR item.quantity > 1000
       OR (item.selected_options IS NOT NULL
           AND jsonb_typeof(item.selected_options) <> 'object')
  ) THEN
    RAISE EXCEPTION 'Order item quantity or selected options are invalid';
  END IF;

  PERFORM p.id
  FROM public.products p
  JOIN (
    SELECT item.product_id
    FROM jsonb_to_recordset(p_items)
      AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
    GROUP BY item.product_id
  ) requested ON requested.product_id = p.id
  ORDER BY p.id
  FOR UPDATE OF p;

  IF EXISTS (
    SELECT 1
    FROM (
      SELECT item.product_id, sum(item.quantity)::INTEGER AS quantity
      FROM jsonb_to_recordset(p_items)
        AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
      GROUP BY item.product_id
    ) requested
    LEFT JOIN public.products p ON p.id = requested.product_id
    LEFT JOIN public.vendors v ON v.id = p.vendor_id
    WHERE p.id IS NULL
       OR NOT v.is_active
       OR NOT p.is_available
       OR p.stock < requested.quantity
  ) THEN
    RAISE EXCEPTION 'One or more products are unavailable or out of stock';
  END IF;

  FOR v_vendor IN
    SELECT
      p.vendor_id,
      COALESCE(v.zone, v.market_zone) AS pickup_zone,
      sum(p.price_zmw * item.quantity)::NUMERIC(12, 2) AS subtotal_zmw
    FROM jsonb_to_recordset(p_items)
      AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
    JOIN public.products p ON p.id = item.product_id
    JOIN public.vendors v ON v.id = p.vendor_id
    GROUP BY p.vendor_id, COALESCE(v.zone, v.market_zone)
    ORDER BY p.vendor_id
  LOOP
    INSERT INTO public.orders (
      customer_id,
      vendor_id,
      rider_id,
      status,
      delivery_status,
      subtotal_zmw,
      delivery_fee_zmw,
      total_zmw,
      pickup_zone,
      dropoff_address,
      dropoff_lat,
      dropoff_lng,
      payment_method,
      escrow_status,
      payment_status,
      batch_id,
      order_batch_id
    )
    VALUES (
      v_customer_id,
      v_vendor.vendor_id,
      p_requested_rider,
      'PENDING_PAYMENT',
      'pending',
      v_vendor.subtotal_zmw,
      0,
      v_vendor.subtotal_zmw,
      v_vendor.pickup_zone,
      btrim(p_delivery_address),
      p_delivery_latitude,
      p_delivery_longitude,
      'cash',
      'unpaid',
      'pending',
      v_batch_id,
      v_batch_id
    )
    RETURNING id INTO v_order_id;

    INSERT INTO public.order_items (
      order_id,
      product_id,
      product_name_snapshot,
      unit_price_zmw,
      quantity,
      selected_options
    )
    SELECT
      v_order_id,
      p.id,
      p.name,
      p.price_zmw,
      sum(item.quantity)::INTEGER,
      COALESCE(item.selected_options, '{}'::JSONB)
    FROM jsonb_to_recordset(p_items)
      AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
    JOIN public.products p ON p.id = item.product_id
    WHERE p.vendor_id = v_vendor.vendor_id
    GROUP BY p.id, p.name, p.price_zmw,
      COALESCE(item.selected_options, '{}'::JSONB);

    UPDATE public.products p
    SET stock = p.stock - requested.quantity,
        updated_at = NOW()
    FROM (
      SELECT item.product_id, sum(item.quantity)::INTEGER AS quantity
      FROM jsonb_to_recordset(p_items)
        AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
      JOIN public.products item_product ON item_product.id = item.product_id
      WHERE item_product.vendor_id = v_vendor.vendor_id
      GROUP BY item.product_id
    ) requested
    WHERE p.id = requested.product_id;

    RETURN NEXT v_order_id;
  END LOOP;

  UPDATE public.rider_presence
  SET is_available = FALSE, updated_at = NOW()
  WHERE rider_id = p_requested_rider;
END;
$$;

REVOKE ALL ON FUNCTION public.create_customer_orders(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION
) FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.rider_delivery_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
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
    CHECK (rider_commission_zmw + rider_net_payout_zmw = delivery_fee_zmw),
  base_delivery_fee_zmw NUMERIC(12, 2) NOT NULL DEFAULT 0
    CHECK (base_delivery_fee_zmw >= 0),
  out_of_zone_pickup_fee_zmw NUMERIC(12, 2) NOT NULL DEFAULT 0
    CHECK (out_of_zone_pickup_fee_zmw >= 0),
  delivery_distance_km NUMERIC(8, 2) NOT NULL DEFAULT 0
    CHECK (delivery_distance_km >= 0),
  pickup_distance_from_cma_km NUMERIC(8, 2) NOT NULL DEFAULT 0
    CHECK (pickup_distance_from_cma_km >= 0),
  out_of_zone_pickup_km NUMERIC(8, 2) NOT NULL DEFAULT 0
    CHECK (out_of_zone_pickup_km >= 0),
  CONSTRAINT rider_delivery_fee_breakdown_matches_total
    CHECK (base_delivery_fee_zmw + out_of_zone_pickup_fee_zmw = delivery_fee_zmw)
);

ALTER TABLE public.rider_delivery_transactions
  ADD COLUMN IF NOT EXISTS base_delivery_fee_zmw NUMERIC(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS out_of_zone_pickup_fee_zmw NUMERIC(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS delivery_distance_km NUMERIC(8, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS pickup_distance_from_cma_km NUMERIC(8, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS out_of_zone_pickup_km NUMERIC(8, 2) NOT NULL DEFAULT 0;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.rider_delivery_transactions'::regclass
      AND conname = 'rider_delivery_fee_breakdown_matches_total'
  ) THEN
    ALTER TABLE public.rider_delivery_transactions
      ADD CONSTRAINT rider_delivery_fee_breakdown_matches_total
      CHECK (base_delivery_fee_zmw + out_of_zone_pickup_fee_zmw = delivery_fee_zmw);
  END IF;
END;
$$;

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

DROP TRIGGER IF EXISTS cancel_rider_delivery_transaction ON public.orders;
CREATE TRIGGER cancel_rider_delivery_transaction
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.cancel_rider_delivery_transaction();

CREATE OR REPLACE FUNCTION public.create_customer_orders_with_payment(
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
  v_delivery_cut_bps INTEGER;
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
     OR p_payment_method NOT IN ('airtel_money', 'mtn_momo', 'card', 'cash') THEN
    RAISE EXCEPTION 'Unsupported payment method';
  END IF;
  IF p_delivery_fee IS NULL
     OR p_estimated_route_km IS NULL
     OR p_base_delivery_fee_zmw IS NULL
     OR p_out_of_zone_pickup_fee_zmw IS NULL
     OR p_pickup_distance_from_cma_km IS NULL
     OR p_out_of_zone_pickup_km IS NULL THEN
    RAISE EXCEPTION 'Delivery quote is required';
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
  SELECT
    o.order_batch_id,
    o.customer_id,
    o.rider_id,
    ROUND(o.coop_delivery_cut_rate * 10000)::INTEGER
  INTO v_batch_id, v_customer_id, v_rider_id, v_delivery_cut_bps
  FROM public.orders o
  WHERE o.id = v_order_id;

  SELECT
    MAX(public.haversine_distance_km(
      COALESCE(v.latitude, -15.4167),
      COALESCE(v.longitude, 28.2833),
      p_delivery_latitude,
      p_delivery_longitude
    )),
    MAX(public.haversine_distance_km(
      -15.4167,
      28.2833,
      COALESCE(v.latitude, -15.4167),
      COALESCE(v.longitude, 28.2833)
    ))
  INTO v_delivery_straight_line_km, v_pickup_distance_from_cma_raw
  FROM public.orders o
  JOIN public.vendors v ON v.id = o.vendor_id
  WHERE o.order_batch_id = v_batch_id;

  IF v_delivery_straight_line_km IS NULL
     OR v_pickup_distance_from_cma_raw IS NULL THEN
    RAISE EXCEPTION 'Could not calculate vendor pickup distance';
  END IF;

  v_delivery_distance_km :=
    ROUND((v_delivery_straight_line_km * 1.25)::NUMERIC, 2);
  v_out_of_zone_pickup_km_raw :=
    GREATEST(0, v_pickup_distance_from_cma_raw - 3);
  v_pickup_distance_from_cma_km :=
    ROUND(v_pickup_distance_from_cma_raw::NUMERIC, 2);
  v_out_of_zone_pickup_km :=
    ROUND(v_out_of_zone_pickup_km_raw::NUMERIC, 2);
  v_base_delivery_fee_zmw := ROUND(
    GREATEST(
      12::NUMERIC,
      10::NUMERIC + GREATEST(0::NUMERIC, v_delivery_distance_km - 0.5) * 4.5
    ),
    0
  );
  v_out_of_zone_pickup_fee_zmw := CASE
    WHEN v_pickup_distance_from_cma_raw > 3 THEN ROUND(
      (10 + v_out_of_zone_pickup_km_raw * 5)::NUMERIC,
      0
    )
    ELSE 0
  END;
  v_expected_delivery_fee :=
    v_base_delivery_fee_zmw + v_out_of_zone_pickup_fee_zmw;
  IF v_delivery_cut_bps IS NULL
     OR v_delivery_cut_bps NOT BETWEEN 0 AND 10000 THEN
    RAISE EXCEPTION 'Delivery commission settings are unavailable';
  END IF;
  v_expected_commission :=
    public.calculate_commission_zmw(v_expected_delivery_fee, v_delivery_cut_bps);
  v_expected_net_payout := v_expected_delivery_fee - v_expected_commission;

  IF ABS(p_estimated_route_km - v_delivery_distance_km) > 0.03
     OR ABS(p_pickup_distance_from_cma_km - v_pickup_distance_from_cma_raw) > 0.03
     OR ABS(p_out_of_zone_pickup_km - v_out_of_zone_pickup_km_raw) > 0.03 THEN
    RAISE EXCEPTION 'Delivery distances do not match vendor pickup locations';
  END IF;
  IF p_base_delivery_fee_zmw <> v_base_delivery_fee_zmw
     OR p_out_of_zone_pickup_fee_zmw <> v_out_of_zone_pickup_fee_zmw
     OR p_delivery_fee <> v_expected_delivery_fee THEN
    RAISE EXCEPTION 'Delivery fee is invalid';
  END IF;

  UPDATE public.orders
  SET delivery_fee_zmw = v_expected_delivery_fee,
      total_zmw = subtotal_zmw + v_expected_delivery_fee,
      payment_method = p_payment_method,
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
    v_delivery_cut_bps / 10000.0,
    v_expected_commission,
    v_expected_net_payout,
    v_base_delivery_fee_zmw,
    v_out_of_zone_pickup_fee_zmw,
    v_delivery_distance_km,
    v_pickup_distance_from_cma_km,
    v_out_of_zone_pickup_km
  );

  RETURN QUERY SELECT UNNEST(v_order_ids);
END;
$$;

REVOKE ALL ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT,
  NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT,
  NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC
) TO authenticated;
