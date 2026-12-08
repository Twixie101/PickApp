-- Customer-to-rider delivery, live location, and chat support.
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS category TEXT NOT NULL DEFAULT 'General';

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS delivery_status TEXT NOT NULL DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS order_batch_id UUID NOT NULL DEFAULT uuid_generate_v4(),
  ADD COLUMN IF NOT EXISTS delivery_latitude DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS delivery_longitude DOUBLE PRECISION;

ALTER TABLE public.orders
  ADD CONSTRAINT orders_delivery_status_check
    CHECK (delivery_status IN (
      'pending', 'accepted', 'picking_up', 'in_transit', 'delivered'
    )),
  ADD CONSTRAINT orders_delivery_coordinates_check
    CHECK (
      (delivery_latitude IS NULL) = (delivery_longitude IS NULL)
      AND (delivery_latitude IS NULL OR delivery_latitude BETWEEN -90 AND 90)
      AND (delivery_longitude IS NULL OR delivery_longitude BETWEEN -180 AND 180)
    );

CREATE TABLE IF NOT EXISTS public.rider_presence (
  rider_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL DEFAULT 'Rider',
  is_available BOOLEAN NOT NULL DEFAULT FALSE,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT rider_presence_coordinates_check CHECK (
    (latitude IS NULL) = (longitude IS NULL)
    AND (latitude IS NULL OR latitude BETWEEN -90 AND 90)
    AND (longitude IS NULL OR longitude BETWEEN -180 AND 180)
  )
);

CREATE TABLE IF NOT EXISTS public.order_messages (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.profiles(id),
  message_type TEXT NOT NULL DEFAULT 'text'
    CHECK (message_type IN ('text', 'verification_photo')),
  body TEXT,
  photo_path TEXT,
  verification_type public.verification_type,
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  captured_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT order_message_content_check CHECK (
    (message_type = 'text' AND body IS NOT NULL AND length(trim(body)) > 0)
    OR (
      message_type = 'verification_photo'
      AND photo_path IS NOT NULL
      AND verification_type IS NOT NULL
      AND lat IS NOT NULL
      AND lng IS NOT NULL
      AND lat BETWEEN -90 AND 90
      AND lng BETWEEN -180 AND 180
      AND captured_at IS NOT NULL
    )
  )
);

CREATE INDEX IF NOT EXISTS idx_orders_delivery_status
  ON public.orders(delivery_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_requested_rider
  ON public.orders(rider_id, delivery_status);
CREATE INDEX IF NOT EXISTS idx_rider_presence_available
  ON public.rider_presence(is_available, updated_at DESC);
CREATE INDEX IF NOT EXISTS idx_order_messages_order_created
  ON public.order_messages(order_id, created_at);

CREATE OR REPLACE FUNCTION public.can_access_order(p_order_id UUID)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.orders o
    LEFT JOIN public.vendors v ON v.id = o.vendor_id
    WHERE o.id = p_order_id
      AND (
        o.customer_id = auth.uid()
        OR o.rider_id = auth.uid()
        OR v.owner_id = auth.uid()
      )
  );
$$;

CREATE OR REPLACE FUNCTION public.storage_order_id(p_object_name TEXT)
RETURNS UUID
LANGUAGE SQL
IMMUTABLE
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN p_object_name ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
      THEN split_part(p_object_name, '/', 1)::UUID
    ELSE NULL
  END;
$$;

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
  v_batch_id UUID := uuid_generate_v4();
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
  IF p_delivery_address IS NULL OR length(trim(p_delivery_address)) = 0 THEN
    RAISE EXCEPTION 'Delivery address is required';
  END IF;
  IF (p_delivery_latitude IS NULL) <> (p_delivery_longitude IS NULL)
     OR p_delivery_latitude NOT BETWEEN -90 AND 90
     OR p_delivery_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Delivery coordinates are invalid';
  END IF;
  SELECT rp.is_available INTO v_rider_available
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
    FROM jsonb_to_recordset(p_items) AS item(product_id UUID, quantity INTEGER)
    WHERE item.product_id IS NULL
       OR item.quantity IS NULL
       OR item.quantity < 1
       OR item.quantity > 1000
  ) THEN
    RAISE EXCEPTION 'Order item quantity is invalid';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM (
      SELECT item.product_id, sum(item.quantity)::INTEGER AS quantity
      FROM jsonb_to_recordset(p_items) AS item(product_id UUID, quantity INTEGER)
      GROUP BY item.product_id
    ) requested
    LEFT JOIN public.products p ON p.id = requested.product_id
    LEFT JOIN public.vendors v ON v.id = p.vendor_id
    WHERE p.id IS NULL OR NOT v.is_active OR p.stock < requested.quantity
  ) THEN
    RAISE EXCEPTION 'One or more products are unavailable or out of stock';
  END IF;

  PERFORM p.id
  FROM public.products p
  JOIN (
    SELECT item.product_id
    FROM jsonb_to_recordset(p_items) AS item(product_id UUID, quantity INTEGER)
    GROUP BY item.product_id
  ) requested ON requested.product_id = p.id
  ORDER BY p.id
  FOR UPDATE OF p;

  FOR v_vendor IN
    SELECT p.vendor_id, sum(p.price * item.quantity)::NUMERIC(12, 2) AS total
    FROM jsonb_to_recordset(p_items) AS item(product_id UUID, quantity INTEGER)
    JOIN public.products p ON p.id = item.product_id
    GROUP BY p.vendor_id
    ORDER BY p.vendor_id
  LOOP
    INSERT INTO public.orders (
      customer_id,
      vendor_id,
      rider_id,
      status,
      delivery_status,
      order_batch_id,
      total_amount,
      delivery_address,
      delivery_location,
      delivery_latitude,
      delivery_longitude
    )
    VALUES (
      v_customer_id,
      v_vendor.vendor_id,
      p_requested_rider,
      'PENDING_PAYMENT',
      'pending',
      v_batch_id,
      v_vendor.total,
      trim(p_delivery_address),
      CASE
        WHEN p_delivery_latitude IS NULL THEN NULL
        ELSE ST_SetSRID(
          ST_MakePoint(p_delivery_longitude, p_delivery_latitude),
          4326
        )::GEOGRAPHY
      END,
      p_delivery_latitude,
      p_delivery_longitude
    )
    RETURNING id INTO v_order_id;

    INSERT INTO public.order_items (order_id, product_id, quantity, unit_price)
    SELECT v_order_id, p.id, sum(item.quantity)::INTEGER, p.price
    FROM jsonb_to_recordset(p_items) AS item(product_id UUID, quantity INTEGER)
    JOIN public.products p ON p.id = item.product_id
    WHERE p.vendor_id = v_vendor.vendor_id
    GROUP BY p.id, p.price;

    UPDATE public.products p
    SET stock = p.stock - requested.quantity,
        updated_at = NOW()
    FROM (
      SELECT item.product_id, sum(item.quantity)::INTEGER AS quantity
      FROM jsonb_to_recordset(p_items) AS item(product_id UUID, quantity INTEGER)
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

CREATE OR REPLACE FUNCTION public.accept_delivery_order(p_order_id UUID)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_delivery_status TEXT;
  v_batch_id UUID;
  v_presence_updated_at TIMESTAMPTZ;
BEGIN
  IF auth.uid() IS NULL OR public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
    RAISE EXCEPTION 'Only riders can accept delivery orders';
  END IF;

  SELECT o.delivery_status, o.order_batch_id
  INTO v_delivery_status, v_batch_id
  FROM public.orders o
  WHERE o.id = p_order_id AND o.rider_id = auth.uid()
  FOR UPDATE;
  IF NOT FOUND OR v_delivery_status <> 'pending' THEN
    RAISE EXCEPTION 'Order is not available for acceptance';
  END IF;

  SELECT rp.updated_at INTO v_presence_updated_at
  FROM public.rider_presence rp
  WHERE rp.rider_id = auth.uid()
  FOR UPDATE;
  IF NOT FOUND OR v_presence_updated_at < NOW() - INTERVAL '2 minutes' THEN
    RAISE EXCEPTION 'Rider location is stale; refresh availability first';
  END IF;

  UPDATE public.rider_presence SET is_available = FALSE, updated_at = NOW()
  WHERE rider_id = auth.uid();
  UPDATE public.orders SET delivery_status = 'accepted', updated_at = NOW()
  WHERE order_batch_id = v_batch_id
    AND rider_id = auth.uid()
    AND delivery_status = 'pending';
END;
$$;

CREATE OR REPLACE FUNCTION public.advance_delivery_status(
  p_order_id UUID,
  p_next_status TEXT
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_current_status TEXT;
  v_batch_id UUID;
  v_required_verification public.verification_type;
BEGIN
  IF auth.uid() IS NULL OR public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
    RAISE EXCEPTION 'Only riders can update delivery status';
  END IF;

  SELECT o.delivery_status, o.order_batch_id
  INTO v_current_status, v_batch_id
  FROM public.orders o
  WHERE o.id = p_order_id AND o.rider_id = auth.uid()
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order is not assigned to this rider';
  END IF;

  IF NOT (
    (v_current_status = 'accepted' AND p_next_status = 'picking_up')
    OR (v_current_status = 'picking_up' AND p_next_status = 'in_transit')
    OR (v_current_status = 'in_transit' AND p_next_status = 'delivered')
  ) THEN
    RAISE EXCEPTION 'Invalid delivery status transition: % to %',
      v_current_status, p_next_status;
  END IF;

  IF p_next_status = 'in_transit' THEN
    v_required_verification := 'pickup';
  ELSIF p_next_status = 'delivered' THEN
    v_required_verification := 'dropoff';
  END IF;

  IF v_required_verification IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.order_messages m
    JOIN public.orders checked_order ON checked_order.id = m.order_id
    WHERE checked_order.order_batch_id = v_batch_id
      AND m.sender_id = auth.uid()
      AND m.message_type = 'verification_photo'
      AND m.verification_type = v_required_verification
  ) THEN
    RAISE EXCEPTION 'Required % photo verification is missing',
      v_required_verification;
  END IF;

  UPDATE public.orders SET delivery_status = p_next_status, updated_at = NOW()
  WHERE order_batch_id = v_batch_id
    AND rider_id = auth.uid()
    AND delivery_status = v_current_status;
  IF p_next_status = 'delivered' THEN
    UPDATE public.rider_presence SET is_available = TRUE, updated_at = NOW()
    WHERE rider_id = auth.uid();
  END IF;
END;
$$;

ALTER TABLE public.rider_presence ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Vendor update orders" ON public.orders;
DROP POLICY IF EXISTS "Customers create orders" ON public.orders;
DROP POLICY IF EXISTS "Customers create order items" ON public.order_items;

CREATE POLICY "Order participants read orders" ON public.orders
  FOR SELECT TO authenticated
  USING (public.can_access_order(id));

CREATE POLICY "Participants read order items" ON public.order_items
  FOR SELECT TO authenticated
  USING (public.can_access_order(order_id));

CREATE POLICY "Participants read rider location" ON public.rider_presence
  FOR SELECT TO authenticated
  USING (
    is_available
    OR rider_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.rider_id = rider_presence.rider_id
        AND public.can_access_order(o.id)
    )
  );
CREATE POLICY "Riders create own presence" ON public.rider_presence
  FOR INSERT TO authenticated
  WITH CHECK (
    rider_id = auth.uid()
    AND public.current_user_role() = 'rider'
    AND (
      NOT is_available
      OR NOT EXISTS (
        SELECT 1 FROM public.orders o
        WHERE o.rider_id = auth.uid()
          AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
      )
    )
  );
CREATE POLICY "Riders update own presence" ON public.rider_presence
  FOR UPDATE TO authenticated
  USING (rider_id = auth.uid() AND public.current_user_role() = 'rider')
  WITH CHECK (
    rider_id = auth.uid()
    AND public.current_user_role() = 'rider'
    AND (
      NOT is_available
      OR NOT EXISTS (
        SELECT 1 FROM public.orders o
        WHERE o.rider_id = auth.uid()
          AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
      )
    )
  );

CREATE POLICY "Order participants read messages" ON public.order_messages
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_id
        AND (o.customer_id = auth.uid() OR o.rider_id = auth.uid())
    )
  );
CREATE POLICY "Order participants send messages" ON public.order_messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = order_id
        AND (o.customer_id = auth.uid() OR o.rider_id = auth.uid())
    )
    AND (
      message_type = 'text'
      OR (
        message_type = 'verification_photo'
        AND public.current_user_role() = 'rider'
        AND EXISTS (
          SELECT 1 FROM public.orders o
          WHERE o.id = order_id
            AND o.rider_id = auth.uid()
            AND (
              (verification_type = 'pickup' AND o.delivery_status = 'picking_up')
              OR (verification_type = 'dropoff' AND o.delivery_status = 'in_transit')
            )
        )
      )
    )
  );

INSERT INTO storage.buckets (id, name, public)
VALUES ('delivery-verifications', 'delivery-verifications', FALSE)
ON CONFLICT (id) DO UPDATE SET public = FALSE;

DROP POLICY IF EXISTS "Assigned riders upload order verification photos"
  ON storage.objects;
CREATE POLICY "Assigned riders upload order verification photos"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'delivery-verifications'
    AND EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = public.storage_order_id(name)
        AND o.rider_id = auth.uid()
        AND o.delivery_status IN ('picking_up', 'in_transit')
    )
  );

DROP POLICY IF EXISTS "Order participants read verification photos"
  ON storage.objects;
CREATE POLICY "Order participants read verification photos"
  ON storage.objects FOR SELECT TO authenticated
  USING (
    bucket_id = 'delivery-verifications'
    AND EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id = public.storage_order_id(name)
        AND (o.customer_id = auth.uid() OR o.rider_id = auth.uid())
    )
  );

REVOKE ALL ON FUNCTION public.can_access_order(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.storage_order_id(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.can_access_order(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.storage_order_id(TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.create_customer_orders(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.accept_delivery_order(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.advance_delivery_status(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_customer_orders(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accept_delivery_order(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.advance_delivery_status(UUID, TEXT) TO authenticated;

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.orders;
EXCEPTION WHEN duplicate_object THEN
  NULL;
WHEN undefined_object THEN
  RAISE NOTICE 'supabase_realtime publication is unavailable';
END;
$$;

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.rider_presence;
EXCEPTION WHEN duplicate_object THEN
  NULL;
WHEN undefined_object THEN
  RAISE NOTICE 'supabase_realtime publication is unavailable';
END;
$$;

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.order_messages;
EXCEPTION WHEN duplicate_object THEN
  NULL;
WHEN undefined_object THEN
  RAISE NOTICE 'supabase_realtime publication is unavailable';
END;
$$;
