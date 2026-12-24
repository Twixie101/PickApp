CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;

-- Add external_merchant and peer_to_peer order modes (minimal foundation).

DO $$
BEGIN
  CREATE TYPE public.order_type AS ENUM (
    'catalog',
    'external_merchant',
    'peer_to_peer'
  );
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;


ALTER TABLE public.orders
  ALTER COLUMN vendor_id DROP NOT NULL,
  ADD COLUMN IF NOT EXISTS order_type public.order_type NOT NULL DEFAULT 'catalog',
  ADD COLUMN IF NOT EXISTS pickup_geom extensions.geography(Point, 4326),
  ADD COLUMN IF NOT EXISTS pickup_instructions TEXT,
  ADD COLUMN IF NOT EXISTS dropoff_instructions TEXT,
  ADD COLUMN IF NOT EXISTS declared_value_zmw NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS recipient_phone TEXT,
  ADD COLUMN IF NOT EXISTS handoff_otp TEXT,
  ADD COLUMN IF NOT EXISTS receipt_photo_url TEXT;

DO $$
BEGIN
  ALTER TABLE public.orders
    DROP CONSTRAINT IF EXISTS orders_delivery_status_check;

  ALTER TABLE public.orders
    ADD CONSTRAINT orders_delivery_status_check
      CHECK (delivery_status IN (
        'pending',
        'accepted',
        'picking_up',
        'at_pickup',
        'receipt_submitted',
        'picked_up',
        'in_transit',
        'delivered'
      ));

  ALTER TABLE public.orders
    DROP CONSTRAINT IF EXISTS orders_declared_value_zmw_check;
  ALTER TABLE public.orders
    ADD CONSTRAINT orders_declared_value_zmw_check
      CHECK (declared_value_zmw IS NULL OR declared_value_zmw >= 0);

  ALTER TABLE public.orders
    DROP CONSTRAINT IF EXISTS orders_handoff_otp_check;
  ALTER TABLE public.orders
    ADD CONSTRAINT orders_handoff_otp_check
      CHECK (handoff_otp IS NULL OR handoff_otp ~ '^[0-9]{4}$');

  ALTER TABLE public.orders
    DROP CONSTRAINT IF EXISTS orders_catalog_vendor_required_check;
  ALTER TABLE public.orders
    ADD CONSTRAINT orders_catalog_vendor_required_check
      CHECK (order_type <> 'catalog' OR vendor_id IS NOT NULL);
END $$;

CREATE INDEX IF NOT EXISTS idx_orders_order_type
  ON public.orders(order_type, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_orders_pickup_geom
  ON public.orders USING GIST (pickup_geom)
  WHERE pickup_geom IS NOT NULL;
