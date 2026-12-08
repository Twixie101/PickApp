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
  v_rider_id UUID := auth.uid();
  v_current_status TEXT;
  v_batch_id UUID;
  v_batch_column TEXT;
  v_batch_filter TEXT;
  v_batch_filter_id UUID;
  v_missing_pickup_proof BOOLEAN;
BEGIN
  IF v_rider_id IS NULL OR NOT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = v_rider_id
      AND p.role::TEXT = 'rider'
  ) THEN
    RAISE EXCEPTION 'Only riders can update delivery status';
  END IF;

  IF p_next_status NOT IN ('picking_up', 'in_transit', 'delivered') THEN
    RAISE EXCEPTION 'Invalid delivery status: %', p_next_status;
  END IF;

  SELECT c.column_name
  INTO v_batch_column
  FROM information_schema.columns c
  WHERE c.table_schema = 'public'
    AND c.table_name = 'orders'
    AND c.column_name IN ('batch_id', 'order_batch_id')
  ORDER BY CASE c.column_name WHEN 'batch_id' THEN 0 ELSE 1 END
  LIMIT 1;

  IF v_batch_column IS NULL THEN
    RAISE EXCEPTION 'Orders batch identifier column is unavailable';
  END IF;

  EXECUTE format(
    'SELECT o.delivery_status::TEXT, o.%1$I
     FROM public.orders o
     WHERE o.id = $1
       AND o.rider_id = $2
       AND o.status::TEXT <> ''CANCELLED''
     FOR UPDATE',
    v_batch_column
  )
  INTO v_current_status, v_batch_id
  USING p_order_id, v_rider_id;

  IF v_current_status IS NULL THEN
    RAISE EXCEPTION 'Order is not assigned to this rider';
  END IF;

  IF v_batch_id IS NULL THEN
    v_batch_filter := 'o.id = $1';
    v_batch_filter_id := p_order_id;
  ELSE
    v_batch_filter := format('o.%I = $1', v_batch_column);
    v_batch_filter_id := v_batch_id;
  END IF;

  IF v_current_status = 'accepted' AND p_next_status = 'picking_up' THEN
    EXECUTE format(
      'UPDATE public.orders o
       SET delivery_status = $3, updated_at = NOW()
       WHERE %1$s
         AND o.rider_id = $2
         AND o.delivery_status::TEXT = $4',
      v_batch_filter
    )
    USING v_batch_filter_id, v_rider_id, p_next_status, v_current_status;
    RETURN;
  END IF;

  IF v_current_status = 'picking_up' AND p_next_status = 'in_transit' THEN
    EXECUTE format(
      'SELECT EXISTS (
         SELECT 1
         FROM public.orders o
         WHERE %1$s
           AND o.rider_id = $2
           AND (
             o.pickup_photo_url IS NULL
             OR length(btrim(o.pickup_photo_url)) = 0
             OR o.pickup_confirmation_status IS DISTINCT FROM ''confirmed''
             OR o.pickup_confirmed_at IS NULL
           )
       )',
      v_batch_filter
    )
    INTO v_missing_pickup_proof
    USING v_batch_filter_id, v_rider_id;

    IF v_missing_pickup_proof THEN
      RAISE EXCEPTION
        'Each pickup photo must be confirmed by the customer before transit';
    END IF;

    EXECUTE format(
      'UPDATE public.orders o
       SET delivery_status = $3, updated_at = NOW()
       WHERE %1$s
         AND o.rider_id = $2
         AND o.delivery_status::TEXT = $4',
      v_batch_filter
    )
    USING v_batch_filter_id, v_rider_id, p_next_status, v_current_status;
    RETURN;
  END IF;

  IF v_current_status = 'in_transit' AND p_next_status = 'delivered' THEN
    RAISE EXCEPTION
      'The customer must confirm drop-off proof to complete delivery';
  END IF;

  RAISE EXCEPTION 'Invalid delivery status transition: % to %',
    v_current_status, p_next_status;
END;
$$;

REVOKE ALL ON FUNCTION public.advance_delivery_status(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.advance_delivery_status(UUID, TEXT)
  TO authenticated;
