-- PickApp delivery proof gates, product variants, profile/store presentation,
-- and private delivery proof storage.

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS pickup_photo_url TEXT,
  ADD COLUMN IF NOT EXISTS pickup_photo_uploaded_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS pickup_confirmation_status TEXT NOT NULL DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS pickup_confirmed_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS pickup_rejection_reason TEXT,
  ADD COLUMN IF NOT EXISTS dropoff_photo_url TEXT,
  ADD COLUMN IF NOT EXISTS dropoff_photo_uploaded_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS dropoff_lat DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS dropoff_lng DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS delivery_confirmed_at TIMESTAMPTZ;

UPDATE public.orders
SET pickup_confirmation_status = 'pending'
WHERE pickup_confirmation_status IS NULL;

ALTER TABLE public.orders
  ALTER COLUMN pickup_confirmation_status SET DEFAULT 'pending',
  ALTER COLUMN pickup_confirmation_status SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.orders'::regclass
      AND conname = 'orders_pickup_confirmation_status_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_pickup_confirmation_status_check
      CHECK (pickup_confirmation_status IN (
        'pending', 'awaiting_client', 'confirmed', 'rejected'
      ));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.orders'::regclass
      AND conname = 'orders_dropoff_coordinates_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_dropoff_coordinates_check
      CHECK (
        (dropoff_lat IS NULL) = (dropoff_lng IS NULL)
        AND (dropoff_lat IS NULL OR dropoff_lat BETWEEN -90 AND 90)
        AND (dropoff_lng IS NULL OR dropoff_lng BETWEEN -180 AND 180)
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.orders'::regclass
      AND conname = 'orders_pickup_photo_not_empty_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_pickup_photo_not_empty_check
      CHECK (pickup_photo_url IS NULL OR length(btrim(pickup_photo_url)) > 0);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.orders'::regclass
      AND conname = 'orders_dropoff_photo_not_empty_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_dropoff_photo_not_empty_check
      CHECK (dropoff_photo_url IS NULL OR length(btrim(dropoff_photo_url)) > 0);
  END IF;
END;
$$;

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS category TEXT NOT NULL DEFAULT 'General',
  ADD COLUMN IF NOT EXISTS variant_schema JSONB NOT NULL DEFAULT '{}'::JSONB;

UPDATE public.products
SET category = 'General'
WHERE category IS NULL OR length(btrim(category)) = 0;

UPDATE public.products
SET variant_schema = '{}'::JSONB
WHERE variant_schema IS NULL OR jsonb_typeof(variant_schema) <> 'object';

ALTER TABLE public.products
  ALTER COLUMN category SET DEFAULT 'General',
  ALTER COLUMN category SET NOT NULL,
  ALTER COLUMN variant_schema SET DEFAULT '{}'::JSONB,
  ALTER COLUMN variant_schema SET NOT NULL;

ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS selected_options JSONB NOT NULL DEFAULT '{}'::JSONB;

UPDATE public.order_items
SET selected_options = '{}'::JSONB
WHERE selected_options IS NULL
   OR jsonb_typeof(selected_options) <> 'object';

ALTER TABLE public.order_items
  ALTER COLUMN selected_options SET DEFAULT '{}'::JSONB,
  ALTER COLUMN selected_options SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.products'::regclass
      AND conname = 'products_variant_schema_object_check'
  ) THEN
    ALTER TABLE public.products
      ADD CONSTRAINT products_variant_schema_object_check
      CHECK (jsonb_typeof(variant_schema) = 'object');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.order_items'::regclass
      AND conname = 'order_items_selected_options_object_check'
  ) THEN
    ALTER TABLE public.order_items
      ADD CONSTRAINT order_items_selected_options_object_check
      CHECK (jsonb_typeof(selected_options) = 'object');
  END IF;
END;
$$;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS avatar_url TEXT;

ALTER TABLE public.vendors
  ADD COLUMN IF NOT EXISTS logo_url TEXT,
  ADD COLUMN IF NOT EXISTS banner_url TEXT,
  ADD COLUMN IF NOT EXISTS tagline TEXT,
  ADD COLUMN IF NOT EXISTS primary_category TEXT,
  ADD COLUMN IF NOT EXISTS is_open BOOLEAN NOT NULL DEFAULT TRUE;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'vendors'
      AND column_name = 'image_url'
  ) THEN
    EXECUTE '
      UPDATE public.vendors
      SET logo_url = COALESCE(logo_url, image_url)
    ';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'vendors'
      AND column_name = 'is_active'
  ) THEN
    EXECUTE '
      UPDATE public.vendors
      SET is_open = FALSE
      WHERE is_active = FALSE
        AND is_open = TRUE
    ';
  END IF;
END;
$$;

DO $$
DECLARE
  v_table TEXT;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['riders', 'rider_presence', 'stores'] LOOP
    IF to_regclass(format('public.%I', v_table)) IS NOT NULL THEN
      EXECUTE format(
        'ALTER TABLE public.%I ADD COLUMN IF NOT EXISTS %I TEXT',
        v_table,
        CASE WHEN v_table = 'stores' THEN 'logo_url' ELSE 'avatar_url' END
      );
      IF v_table = 'stores' THEN
        EXECUTE 'ALTER TABLE public.stores ADD COLUMN IF NOT EXISTS banner_url TEXT';
        EXECUTE 'ALTER TABLE public.stores ADD COLUMN IF NOT EXISTS tagline TEXT';
        EXECUTE 'ALTER TABLE public.stores ADD COLUMN IF NOT EXISTS primary_category TEXT';
        EXECUTE 'ALTER TABLE public.stores ADD COLUMN IF NOT EXISTS is_open BOOLEAN NOT NULL DEFAULT TRUE';
      END IF;
    END IF;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION public.enforce_order_delivery_proofs()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_delivery_transition BOOLEAN;
  v_order_transition BOOLEAN;
  v_pickup_proof_changed BOOLEAN;
  v_pickup_response_changed BOOLEAN;
  v_dropoff_proof_changed BOOLEAN;
  v_delivery_confirmation_changed BOOLEAN;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_delivery_transition := TRUE;
    v_order_transition := TRUE;
    v_pickup_proof_changed :=
      NEW.pickup_photo_url IS NOT NULL
      OR NEW.pickup_photo_uploaded_at IS NOT NULL
      OR NEW.pickup_confirmation_status = 'awaiting_client';
    v_pickup_response_changed :=
      NEW.pickup_confirmed_at IS NOT NULL
      OR NEW.pickup_rejection_reason IS NOT NULL
      OR NEW.pickup_confirmation_status IN ('confirmed', 'rejected');
    v_dropoff_proof_changed :=
      NEW.dropoff_photo_url IS NOT NULL
      OR NEW.dropoff_photo_uploaded_at IS NOT NULL
      OR NEW.dropoff_lat IS NOT NULL
      OR NEW.dropoff_lng IS NOT NULL;
    v_delivery_confirmation_changed := NEW.delivery_confirmed_at IS NOT NULL;
  ELSE
    v_delivery_transition :=
      OLD.delivery_status IS DISTINCT FROM NEW.delivery_status;
    v_order_transition := OLD.status IS DISTINCT FROM NEW.status;
    v_pickup_proof_changed :=
      OLD.pickup_photo_url IS DISTINCT FROM NEW.pickup_photo_url
      OR OLD.pickup_photo_uploaded_at IS DISTINCT FROM NEW.pickup_photo_uploaded_at
      OR (
        OLD.pickup_confirmation_status IS DISTINCT FROM NEW.pickup_confirmation_status
        AND NEW.pickup_confirmation_status = 'awaiting_client'
      );
    v_pickup_response_changed :=
      (
        OLD.pickup_confirmation_status IS DISTINCT FROM NEW.pickup_confirmation_status
        AND NEW.pickup_confirmation_status <> 'awaiting_client'
      )
      OR (
        NEW.pickup_confirmation_status <> 'awaiting_client'
        AND (
          OLD.pickup_confirmed_at IS DISTINCT FROM NEW.pickup_confirmed_at
          OR OLD.pickup_rejection_reason IS DISTINCT FROM NEW.pickup_rejection_reason
        )
      );
    v_dropoff_proof_changed :=
      OLD.dropoff_photo_url IS DISTINCT FROM NEW.dropoff_photo_url
      OR OLD.dropoff_photo_uploaded_at IS DISTINCT FROM NEW.dropoff_photo_uploaded_at
      OR OLD.dropoff_lat IS DISTINCT FROM NEW.dropoff_lat
      OR OLD.dropoff_lng IS DISTINCT FROM NEW.dropoff_lng;
    v_delivery_confirmation_changed :=
      OLD.delivery_confirmed_at IS DISTINCT FROM NEW.delivery_confirmed_at;
  END IF;

  IF TG_OP = 'INSERT'
     AND (
       v_pickup_proof_changed
       OR v_pickup_response_changed
       OR v_dropoff_proof_changed
       OR v_delivery_confirmation_changed
     ) THEN
    RAISE EXCEPTION 'Delivery proof must be submitted after order creation';
  END IF;

  IF v_pickup_proof_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.rider_id
       OR NEW.delivery_status <> 'picking_up'
       OR NEW.pickup_photo_url IS NULL
       OR length(btrim(NEW.pickup_photo_url)) = 0
       OR NEW.pickup_photo_uploaded_at IS NULL
       OR NEW.pickup_confirmation_status <> 'awaiting_client' THEN
      RAISE EXCEPTION 'Only the assigned rider can submit pickup proof while collecting the order';
    END IF;
  END IF;

  IF v_pickup_response_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.customer_id
       OR OLD.pickup_confirmation_status IS DISTINCT FROM 'awaiting_client'
       OR NEW.pickup_confirmation_status NOT IN ('confirmed', 'rejected') THEN
      RAISE EXCEPTION 'Only the customer can respond to submitted pickup proof';
    END IF;
    IF NEW.pickup_confirmation_status = 'confirmed'
       AND (
         NEW.pickup_photo_url IS NULL
         OR length(btrim(NEW.pickup_photo_url)) = 0
         OR NEW.pickup_confirmed_at IS NULL
       ) THEN
      RAISE EXCEPTION 'Pickup proof must be present before it can be confirmed';
    END IF;
    IF NEW.pickup_confirmation_status = 'rejected'
       AND (
         NEW.pickup_confirmed_at IS NOT NULL
         OR NEW.pickup_rejection_reason IS NULL
         OR length(btrim(NEW.pickup_rejection_reason)) = 0
       ) THEN
      RAISE EXCEPTION 'A rejected pickup proof requires a reason';
    END IF;
  END IF;

  IF v_dropoff_proof_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.rider_id
       OR NEW.delivery_status <> 'in_transit'
       OR NEW.pickup_confirmation_status <> 'confirmed'
       OR NEW.pickup_confirmed_at IS NULL
       OR NEW.dropoff_photo_url IS NULL
       OR length(btrim(NEW.dropoff_photo_url)) = 0
       OR NEW.dropoff_photo_uploaded_at IS NULL THEN
      RAISE EXCEPTION 'Only the assigned rider can submit drop-off proof during an active delivery';
    END IF;
  END IF;

  IF v_delivery_confirmation_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.customer_id
       OR NEW.delivery_status <> 'delivered'
       OR NEW.pickup_confirmation_status <> 'confirmed'
       OR NEW.pickup_confirmed_at IS NULL
       OR NEW.dropoff_photo_url IS NULL
       OR length(btrim(NEW.dropoff_photo_url)) = 0
       OR NEW.dropoff_photo_uploaded_at IS NULL
       OR NEW.delivery_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'Only the customer can confirm delivery after drop-off proof is submitted';
    END IF;
  END IF;

  IF (
       v_delivery_transition
       AND NEW.delivery_status IN ('in_transit', 'picked_up', 'transit')
     )
     OR (
       v_order_transition
       AND NEW.status::TEXT = 'PICKED_UP_VERIFIED'
     ) THEN
    IF NEW.pickup_photo_url IS NULL
       OR length(btrim(NEW.pickup_photo_url)) = 0
       OR NEW.pickup_confirmation_status <> 'confirmed'
       OR NEW.pickup_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'Pickup photo must be confirmed by the customer before transit';
    END IF;
  END IF;

  IF (
       v_delivery_transition AND NEW.delivery_status = 'delivered'
     )
     OR (
       v_order_transition
       AND NEW.status::TEXT IN ('DELIVERED_VERIFIED', 'RELEASED_TO_VENDOR')
     ) THEN
    IF NEW.dropoff_photo_url IS NULL
       OR length(btrim(NEW.dropoff_photo_url)) = 0
       OR NEW.delivery_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'Customer-confirmed drop-off proof is required before delivery completion';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS orders_enforce_delivery_proofs ON public.orders;
CREATE TRIGGER orders_enforce_delivery_proofs
  BEFORE INSERT OR UPDATE ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_order_delivery_proofs();

CREATE OR REPLACE FUNCTION public.enforce_escrow_release_after_delivery()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_delivery_confirmed_at TIMESTAMPTZ;
BEGIN
  IF NEW.status = 'RELEASED'
     AND (
       TG_OP = 'INSERT'
       OR OLD.status IS DISTINCT FROM NEW.status
       OR OLD.order_id IS DISTINCT FROM NEW.order_id
     ) THEN
    SELECT o.delivery_confirmed_at
    INTO v_delivery_confirmed_at
    FROM public.orders o
    WHERE o.id = NEW.order_id
    FOR UPDATE;
    IF v_delivery_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'Escrow cannot be released before customer-confirmed delivery';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DO $$
BEGIN
  IF to_regclass('public.escrow_transactions') IS NOT NULL THEN
    EXECUTE '
      DROP TRIGGER IF EXISTS escrow_requires_confirmed_delivery
      ON public.escrow_transactions
    ';
    EXECUTE '
      CREATE TRIGGER escrow_requires_confirmed_delivery
      BEFORE INSERT OR UPDATE ON public.escrow_transactions
      FOR EACH ROW
      EXECUTE FUNCTION public.enforce_escrow_release_after_delivery()
    ';
  END IF;
END;
$$;

-- PostgreSQL cannot replace a function while changing its return type.
DROP FUNCTION IF EXISTS public.create_customer_orders(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION
);

CREATE FUNCTION public.create_customer_orders(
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
    FROM jsonb_to_recordset(p_items)
      AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
    WHERE item.product_id IS NULL
       OR item.quantity IS NULL
       OR item.quantity < 1
       OR item.quantity > 1000
       OR (
         item.selected_options IS NOT NULL
         AND jsonb_typeof(item.selected_options) <> 'object'
       )
  ) THEN
    RAISE EXCEPTION 'Order item quantity or selected options are invalid';
  END IF;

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
    WHERE p.id IS NULL OR NOT v.is_active OR p.stock < requested.quantity
  ) THEN
    RAISE EXCEPTION 'One or more products are unavailable or out of stock';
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

  FOR v_vendor IN
    SELECT p.vendor_id, sum(p.price * item.quantity)::NUMERIC(12, 2) AS total
    FROM jsonb_to_recordset(p_items)
      AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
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

    INSERT INTO public.order_items (
      order_id,
      product_id,
      quantity,
      unit_price,
      selected_options
    )
    SELECT
      v_order_id,
      p.id,
      sum(item.quantity)::INTEGER,
      p.price,
      COALESCE(item.selected_options, '{}'::JSONB)
    FROM jsonb_to_recordset(p_items)
      AS item(product_id UUID, quantity INTEGER, selected_options JSONB)
    JOIN public.products p ON p.id = item.product_id
    WHERE p.vendor_id = v_vendor.vendor_id
    GROUP BY p.id, p.price, COALESCE(item.selected_options, '{}'::JSONB);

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
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
    RAISE EXCEPTION 'Only riders can update delivery status';
  END IF;

  SELECT o.delivery_status, o.order_batch_id
  INTO v_current_status, v_batch_id
  FROM public.orders o
  WHERE o.id = p_order_id AND o.rider_id = auth.uid()
    AND o.status <> 'CANCELLED'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order is not assigned to this rider';
  END IF;

  IF v_current_status = 'accepted' AND p_next_status = 'picking_up' THEN
    UPDATE public.orders
    SET delivery_status = p_next_status, updated_at = NOW()
    WHERE order_batch_id = v_batch_id
      AND rider_id = auth.uid()
      AND delivery_status = v_current_status;
    RETURN;
  END IF;

  IF v_current_status = 'picking_up' AND p_next_status = 'in_transit' THEN
    IF EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.order_batch_id = v_batch_id
        AND o.rider_id = auth.uid()
        AND (
          o.pickup_photo_url IS NULL
          OR length(btrim(o.pickup_photo_url)) = 0
          OR o.pickup_confirmation_status <> 'confirmed'
          OR o.pickup_confirmed_at IS NULL
        )
    ) THEN
      RAISE EXCEPTION 'Each pickup photo must be confirmed by the customer before transit';
    END IF;

    UPDATE public.orders
    SET delivery_status = p_next_status, updated_at = NOW()
    WHERE order_batch_id = v_batch_id
      AND rider_id = auth.uid()
      AND delivery_status = v_current_status;
    RETURN;
  END IF;

  IF v_current_status = 'in_transit' AND p_next_status = 'delivered' THEN
    RAISE EXCEPTION 'The customer must confirm drop-off proof to complete delivery';
  END IF;

  RAISE EXCEPTION 'Invalid delivery status transition: % to %',
    v_current_status, p_next_status;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_pickup_proof(
  p_order_id UUID,
  p_photo_url TEXT
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
    RAISE EXCEPTION 'Only authenticated riders can submit pickup proof';
  END IF;
  IF p_photo_url IS NULL OR length(btrim(p_photo_url)) = 0 THEN
    RAISE EXCEPTION 'Pickup photo path is required';
  END IF;

  UPDATE public.orders
  SET pickup_photo_url = btrim(p_photo_url),
      pickup_photo_uploaded_at = NOW(),
      pickup_confirmation_status = 'awaiting_client',
      pickup_confirmed_at = NULL,
      pickup_rejection_reason = NULL,
      updated_at = NOW()
  WHERE id = p_order_id
    AND rider_id = auth.uid()
    AND delivery_status = 'picking_up'
    AND status <> 'CANCELLED';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order is not in pickup stage for this rider';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.respond_pickup_proof(
  p_order_id UUID,
  p_approved BOOLEAN,
  p_reason TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'customer'::public.user_role THEN
    RAISE EXCEPTION 'Only the customer can respond to pickup proof';
  END IF;
  IF p_approved IS NULL THEN
    RAISE EXCEPTION 'Pickup approval decision is required';
  END IF;

  UPDATE public.orders
  SET pickup_confirmation_status =
        CASE WHEN p_approved THEN 'confirmed' ELSE 'rejected' END,
      pickup_confirmed_at = CASE WHEN p_approved THEN NOW() ELSE NULL END,
      pickup_rejection_reason = CASE
        WHEN p_approved THEN NULL
        ELSE COALESCE(
          NULLIF(btrim(p_reason), ''),
          'Item mismatch reported by customer'
        )
      END,
      updated_at = NOW()
  WHERE id = p_order_id
    AND customer_id = auth.uid()
    AND delivery_status = 'picking_up'
    AND status <> 'CANCELLED'
    AND pickup_confirmation_status = 'awaiting_client'
    AND pickup_photo_url IS NOT NULL
    AND length(btrim(pickup_photo_url)) > 0;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No pickup proof is waiting for your response';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_dropoff_proof(
  p_order_id UUID,
  p_photo_url TEXT,
  p_lat DOUBLE PRECISION DEFAULT NULL,
  p_lng DOUBLE PRECISION DEFAULT NULL
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
    RAISE EXCEPTION 'Only authenticated riders can submit drop-off proof';
  END IF;
  IF p_photo_url IS NULL OR length(btrim(p_photo_url)) = 0 THEN
    RAISE EXCEPTION 'Drop-off photo path is required';
  END IF;
  IF (p_lat IS NULL) <> (p_lng IS NULL)
     OR p_lat NOT BETWEEN -90 AND 90
     OR p_lng NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Drop-off coordinates are invalid';
  END IF;

  UPDATE public.orders
  SET dropoff_photo_url = btrim(p_photo_url),
      dropoff_photo_uploaded_at = NOW(),
      dropoff_lat = p_lat,
      dropoff_lng = p_lng,
      updated_at = NOW()
  WHERE id = p_order_id
    AND rider_id = auth.uid()
    AND delivery_status = 'in_transit'
    AND pickup_confirmation_status = 'confirmed'
    AND pickup_confirmed_at IS NOT NULL
    AND status <> 'CANCELLED';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order is not in transit for this rider or pickup is not confirmed';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.confirm_order_delivery(
  p_order_id UUID
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_rider_id UUID;
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'customer'::public.user_role THEN
    RAISE EXCEPTION 'Only the customer can confirm delivery';
  END IF;

  SELECT o.rider_id INTO v_rider_id
  FROM public.orders o
  WHERE o.id = p_order_id
    AND o.customer_id = auth.uid()
    AND o.delivery_status = 'in_transit'
    AND o.status <> 'CANCELLED'
    AND o.pickup_confirmation_status = 'confirmed'
    AND o.dropoff_photo_url IS NOT NULL
    AND length(btrim(o.dropoff_photo_url)) > 0
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A valid drop-off proof is required before confirming delivery';
  END IF;

  UPDATE public.orders
  SET delivery_confirmed_at = NOW(),
      delivery_status = 'delivered',
      status = 'DELIVERED_VERIFIED',
      updated_at = NOW()
  WHERE id = p_order_id
    AND customer_id = auth.uid()
    AND delivery_status = 'in_transit'
    AND status <> 'CANCELLED'
    AND delivery_confirmed_at IS NULL;

  IF v_rider_id IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE o.rider_id = v_rider_id
      AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
      AND o.status <> 'CANCELLED'
  ) THEN
    UPDATE public.rider_presence
    SET is_available = TRUE, updated_at = NOW()
    WHERE rider_id = v_rider_id;
  END IF;
  -- Escrow intentionally remains IN_ESCROW; the payout service releases it separately.
END;
$$;

CREATE OR REPLACE FUNCTION public.get_order_customer_contact(
  p_order_id UUID
)
RETURNS TABLE(display_name TEXT, phone TEXT)
LANGUAGE PLPGSQL
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication is required';
  END IF;

  RETURN QUERY
  SELECT COALESCE(NULLIF(btrim(p.full_name), ''), 'Customer'), p.phone
  FROM public.orders o
  JOIN public.profiles p ON p.id = o.customer_id
  LEFT JOIN public.vendors v ON v.id = o.vendor_id
  WHERE o.id = p_order_id
    AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
    AND o.status <> 'CANCELLED'
    AND (
      o.rider_id = auth.uid()
      OR v.owner_id = auth.uid()
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active order not found or caller is not an order participant';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_order_delivery_proofs() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.enforce_escrow_release_after_delivery() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_customer_orders(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.advance_delivery_status(UUID, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.submit_pickup_proof(UUID, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.respond_pickup_proof(UUID, BOOLEAN, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.submit_dropoff_proof(
  UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.confirm_order_delivery(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_order_customer_contact(UUID) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.create_customer_orders(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.advance_delivery_status(UUID, TEXT)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_pickup_proof(UUID, TEXT)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.respond_pickup_proof(UUID, BOOLEAN, TEXT)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_dropoff_proof(
  UUID, TEXT, DOUBLE PRECISION, DOUBLE PRECISION
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_order_delivery(UUID)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_order_customer_contact(UUID)
  TO authenticated;

DO $$
DECLARE
  v_statement TEXT;
BEGIN
  IF to_regclass('storage.buckets') IS NOT NULL THEN
    EXECUTE $bucket$
      INSERT INTO storage.buckets (id, name, public)
      VALUES
        ('avatars', 'avatars', TRUE),
        ('store-banners', 'store-banners', TRUE),
        ('delivery-proofs', 'delivery-proofs', FALSE)
      ON CONFLICT (id) DO UPDATE
      SET name = EXCLUDED.name,
          public = EXCLUDED.public
    $bucket$;
  ELSE
    RAISE NOTICE 'Skipping storage buckets: storage.buckets does not exist';
  END IF;

  IF to_regclass('storage.objects') IS NOT NULL THEN
    IF EXISTS (
      SELECT 1
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      JOIN pg_roles owner_role ON owner_role.oid = c.relowner
      WHERE n.nspname = 'storage'
        AND c.relname = 'objects'
        AND (
          owner_role.rolname = current_user
          OR EXISTS (
            SELECT 1 FROM pg_roles
            WHERE rolname = current_user AND rolsuper
          )
        )
    ) THEN
      FOREACH v_statement IN ARRAY ARRAY[
        $policy$DROP POLICY IF EXISTS "PickApp public avatar reads" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp public avatar reads"
          ON storage.objects FOR SELECT TO anon, authenticated
          USING (bucket_id = 'avatars')$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp users manage own avatars" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp users manage own avatars"
          ON storage.objects FOR INSERT TO authenticated
          WITH CHECK (
            bucket_id = 'avatars'
            AND (storage.foldername(name))[1] = auth.uid()::TEXT
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp users update own avatars" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp users update own avatars"
          ON storage.objects FOR UPDATE TO authenticated
          USING (
            bucket_id = 'avatars'
            AND (storage.foldername(name))[1] = auth.uid()::TEXT
          )
          WITH CHECK (
            bucket_id = 'avatars'
            AND (storage.foldername(name))[1] = auth.uid()::TEXT
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp users delete own avatars" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp users delete own avatars"
          ON storage.objects FOR DELETE TO authenticated
          USING (
            bucket_id = 'avatars'
            AND (storage.foldername(name))[1] = auth.uid()::TEXT
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp public store banner reads" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp public store banner reads"
          ON storage.objects FOR SELECT TO anon, authenticated
          USING (bucket_id = 'store-banners')$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp vendors upload store banners" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp vendors upload store banners"
          ON storage.objects FOR INSERT TO authenticated
          WITH CHECK (
            bucket_id = 'store-banners'
            AND EXISTS (
              SELECT 1
              FROM public.vendors v
              WHERE v.owner_id = auth.uid()
                AND (
                  v.id::TEXT = (storage.foldername(name))[1]
                  OR v.owner_id::TEXT = (storage.foldername(name))[1]
                )
            )
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp vendors update store banners" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp vendors update store banners"
          ON storage.objects FOR UPDATE TO authenticated
          USING (
            bucket_id = 'store-banners'
            AND EXISTS (
              SELECT 1
              FROM public.vendors v
              WHERE v.owner_id = auth.uid()
                AND (
                  v.id::TEXT = (storage.foldername(name))[1]
                  OR v.owner_id::TEXT = (storage.foldername(name))[1]
                )
            )
          )
          WITH CHECK (
            bucket_id = 'store-banners'
            AND EXISTS (
              SELECT 1
              FROM public.vendors v
              WHERE v.owner_id = auth.uid()
                AND (
                  v.id::TEXT = (storage.foldername(name))[1]
                  OR v.owner_id::TEXT = (storage.foldername(name))[1]
                )
            )
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp vendors delete store banners" ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp vendors delete store banners"
          ON storage.objects FOR DELETE TO authenticated
          USING (
            bucket_id = 'store-banners'
            AND EXISTS (
              SELECT 1
              FROM public.vendors v
              WHERE v.owner_id = auth.uid()
                AND (
                  v.id::TEXT = (storage.foldername(name))[1]
                  OR v.owner_id::TEXT = (storage.foldername(name))[1]
                )
            )
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp assigned riders upload delivery proofs"
          ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp assigned riders upload delivery proofs"
          ON storage.objects FOR INSERT TO authenticated
          WITH CHECK (
            bucket_id = 'delivery-proofs'
            AND EXISTS (
              SELECT 1
              FROM public.orders o
              WHERE o.id = public.storage_order_id(name)
                AND o.rider_id = auth.uid()
                AND o.status <> 'CANCELLED'
                AND o.delivery_status IN ('picking_up', 'in_transit')
            )
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp assigned riders update delivery proofs"
          ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp assigned riders update delivery proofs"
          ON storage.objects FOR UPDATE TO authenticated
          USING (
            bucket_id = 'delivery-proofs'
            AND EXISTS (
              SELECT 1
              FROM public.orders o
              WHERE o.id = public.storage_order_id(name)
                AND o.rider_id = auth.uid()
                AND o.status <> 'CANCELLED'
                AND o.delivery_status IN ('picking_up', 'in_transit')
            )
          )
          WITH CHECK (
            bucket_id = 'delivery-proofs'
            AND EXISTS (
              SELECT 1
              FROM public.orders o
              WHERE o.id = public.storage_order_id(name)
                AND o.rider_id = auth.uid()
                AND o.status <> 'CANCELLED'
                AND o.delivery_status IN ('picking_up', 'in_transit')
            )
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp assigned riders delete delivery proofs"
          ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp assigned riders delete delivery proofs"
          ON storage.objects FOR DELETE TO authenticated
          USING (
            bucket_id = 'delivery-proofs'
            AND EXISTS (
              SELECT 1
              FROM public.orders o
              WHERE o.id = public.storage_order_id(name)
                AND o.rider_id = auth.uid()
                AND o.status <> 'CANCELLED'
                AND o.delivery_status IN ('picking_up', 'in_transit')
            )
          )$policy$,
        $policy$DROP POLICY IF EXISTS "PickApp order participants read delivery proofs"
          ON storage.objects$policy$,
        $policy$CREATE POLICY "PickApp order participants read delivery proofs"
          ON storage.objects FOR SELECT TO authenticated
          USING (
            bucket_id = 'delivery-proofs'
            AND EXISTS (
              SELECT 1
              FROM public.orders o
              LEFT JOIN public.vendors v ON v.id = o.vendor_id
              WHERE o.id = public.storage_order_id(name)
                AND (
                  o.customer_id = auth.uid()
                  OR o.rider_id = auth.uid()
                  OR v.owner_id = auth.uid()
                )
            )
          )$policy$
      ] LOOP
        EXECUTE v_statement;
      END LOOP;
    ELSE
      RAISE WARNING 'Skipping storage policies: migration role is not the storage.objects owner; run supabase/manual/20261202110001_delivery_storage_policies.sql in the SQL Editor as an administrator';
    END IF;
  ELSE
    RAISE WARNING 'Skipping storage policies: storage.objects does not exist';
  END IF;
END;
$$;
