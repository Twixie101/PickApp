CREATE OR REPLACE FUNCTION public.confirm_order_delivery(
  p_order_id UUID
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order_batch_id UUID;
  v_rider_id UUID;
  v_previous_release_flag TEXT;
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'customer'::public.user_role THEN
    RAISE EXCEPTION 'Only the customer can confirm delivery';
  END IF;

  SELECT COALESCE(o.order_batch_id, o.id), o.rider_id
  INTO v_order_batch_id, v_rider_id
  FROM public.orders o
  WHERE o.id = p_order_id
    AND o.customer_id = auth.uid()
    AND o.delivery_status = 'in_transit'
    AND LOWER(o.status::TEXT) <> 'cancelled'
    AND o.pickup_confirmation_status = 'confirmed'
    AND o.dropoff_photo_url IS NOT NULL
    AND LENGTH(BTRIM(o.dropoff_photo_url)) > 0;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A valid drop-off proof is required before confirming delivery';
  END IF;

  PERFORM o.id
  FROM public.orders o
  WHERE COALESCE(o.order_batch_id, o.id) = v_order_batch_id
    AND o.customer_id = auth.uid()
  ORDER BY o.id
  FOR UPDATE;

  SELECT o.rider_id
  INTO v_rider_id
  FROM public.orders o
  WHERE o.id = p_order_id
    AND o.customer_id = auth.uid()
    AND o.delivery_status = 'in_transit'
    AND LOWER(o.status::TEXT) <> 'cancelled'
    AND o.pickup_confirmation_status = 'confirmed'
    AND o.dropoff_photo_url IS NOT NULL
    AND LENGTH(BTRIM(o.dropoff_photo_url)) > 0;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A valid drop-off proof is required before confirming delivery';
  END IF;

  UPDATE public.orders
  SET delivery_confirmed_at = NOW(),
      delivery_status = 'delivered',
      status = 'delivered',
      updated_at = NOW()
  WHERE COALESCE(order_batch_id, id) = v_order_batch_id
    AND customer_id = auth.uid()
    AND delivery_status = 'in_transit'
    AND LOWER(status::TEXT) <> 'cancelled'
    AND delivery_confirmed_at IS NULL;

  IF v_rider_id IS NOT NULL
     AND EXISTS (
       SELECT 1
       FROM public.profiles p
       WHERE p.id = v_rider_id
         AND p.role::TEXT = 'rider'
         AND p.admin_status = 'approved'
     )
     AND NOT EXISTS (
       SELECT 1
       FROM public.orders o
       WHERE o.rider_id = v_rider_id
         AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
         AND LOWER(o.status::TEXT) <> 'cancelled'
     )
     AND EXISTS (
       SELECT 1
       FROM public.rider_presence rp
       WHERE rp.rider_id = v_rider_id
         AND rp.is_available IS DISTINCT FROM TRUE
     ) THEN
    v_previous_release_flag :=
      current_setting('pickapp.releasing_rider_on_delivery_confirm', true);
    PERFORM set_config(
      'pickapp.releasing_rider_on_delivery_confirm',
      'on',
      true
    );
    UPDATE public.rider_presence
    SET is_available = TRUE, updated_at = NOW()
    WHERE rider_id = v_rider_id
      AND is_available IS DISTINCT FROM TRUE;
    PERFORM set_config(
      'pickapp.releasing_rider_on_delivery_confirm',
      COALESCE(v_previous_release_flag, ''),
      true
    );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_order_delivery(UUID)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirm_order_delivery(UUID)
  TO authenticated;
