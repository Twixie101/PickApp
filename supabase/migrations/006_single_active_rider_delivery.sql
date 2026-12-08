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
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
    RAISE EXCEPTION 'Only riders can accept delivery orders';
  END IF;

  SELECT rp.updated_at
  INTO v_presence_updated_at
  FROM public.rider_presence rp
  WHERE rp.rider_id = auth.uid()
  FOR UPDATE;

  IF NOT FOUND OR v_presence_updated_at < NOW() - INTERVAL '2 minutes' THEN
    RAISE EXCEPTION 'Rider location is stale; refresh availability first';
  END IF;

  SELECT o.delivery_status, o.order_batch_id
  INTO v_delivery_status, v_batch_id
  FROM public.orders o
  WHERE o.id = p_order_id
    AND o.rider_id = auth.uid()
  FOR UPDATE;

  IF NOT FOUND OR v_delivery_status <> 'pending' THEN
    RAISE EXCEPTION 'Order is not available for acceptance';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.orders active_order
    WHERE active_order.rider_id = auth.uid()
      AND active_order.order_batch_id <> v_batch_id
      AND active_order.delivery_status IN (
        'accepted', 'picking_up', 'in_transit'
      )
  ) THEN
    RAISE EXCEPTION 'Complete your active delivery before accepting another';
  END IF;

  UPDATE public.rider_presence
  SET is_available = FALSE, updated_at = NOW()
  WHERE rider_id = auth.uid();

  UPDATE public.orders
  SET delivery_status = 'accepted', updated_at = NOW()
  WHERE order_batch_id = v_batch_id
    AND rider_id = auth.uid()
    AND delivery_status = 'pending';
END;
$$;

REVOKE ALL ON FUNCTION public.accept_delivery_order(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.accept_delivery_order(UUID) TO authenticated;
