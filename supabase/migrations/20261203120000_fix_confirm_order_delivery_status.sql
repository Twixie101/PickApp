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
    AND lower(o.status) <> 'cancelled'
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
      status = 'delivered',
      updated_at = NOW()
  WHERE id = p_order_id
    AND customer_id = auth.uid()
    AND delivery_status = 'in_transit'
    AND lower(status) <> 'cancelled'
    AND delivery_confirmed_at IS NULL;

  IF v_rider_id IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE o.rider_id = v_rider_id
      AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
      AND lower(o.status) <> 'cancelled'
  ) THEN
    UPDATE public.rider_presence
    SET is_available = TRUE, updated_at = NOW()
    WHERE rider_id = v_rider_id;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_order_delivery(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.confirm_order_delivery(UUID) TO authenticated;
