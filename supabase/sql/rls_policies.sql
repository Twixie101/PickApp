-- Additional RLS policies and security functions for PickApp
-- Run after 001_initial_schema.sql

-- Security definer function to avoid RLS recursion
CREATE OR REPLACE FUNCTION is_vendor_owner(vendor_uuid UUID) RETURNS BOOLEAN AS $$
  SELECT EXISTS (
    SELECT 1 FROM vendors WHERE id = vendor_uuid AND owner_id = auth.uid()
  );
$$ LANGUAGE SQL STABLE SECURITY DEFINER;

CREATE OR REPLACE FUNCTION is_order_participant(order_uuid UUID) RETURNS BOOLEAN AS $$
  SELECT EXISTS (
    SELECT 1 FROM orders o
    WHERE o.id = order_uuid
    AND (o.customer_id = auth.uid() OR o.rider_id = auth.uid() OR is_vendor_owner(o.vendor_id))
  );
$$ LANGUAGE SQL STABLE SECURITY DEFINER;

-- Storage buckets policies
-- Assume buckets: vendor-images, delivery-verifications, product-images
-- These would be created via Supabase dashboard or migration

-- Add indexes for performance
CREATE INDEX IF NOT EXISTS idx_orders_status_created ON orders(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_escrow_status ON escrow_transactions(status);
CREATE INDEX IF NOT EXISTS idx_delivery_verifications_timestamp ON delivery_verifications(timestamp DESC);

-- PostGIS spatial index for proximity queries
CREATE INDEX IF NOT EXISTS idx_orders_delivery_location ON orders USING GIST (delivery_location);
