-- Persist checkout totals/payment preference and support safe customer cancel.
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS delivery_fee NUMERIC(12, 2) NOT NULL DEFAULT 0
    CHECK (delivery_fee >= 0),
  ADD COLUMN IF NOT EXISTS payment_method TEXT NOT NULL DEFAULT 'airtel_money'
    CHECK (payment_method IN ('airtel_money', 'mtn_momo', 'card'));

CREATE OR REPLACE FUNCTION public.create_customer_orders_with_payment(
  p_items JSONB,
  p_delivery_address TEXT,
  p_requested_rider UUID,
  p_delivery_latitude DOUBLE PRECISION,
  p_delivery_longitude DOUBLE PRECISION,
  p_delivery_fee NUMERIC,
  p_payment_method TEXT
)
RETURNS SETOF UUID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_order_ids UUID[];
  v_order_id UUID;
BEGIN
  IF p_delivery_fee IS NULL OR p_delivery_fee < 0 THEN
    RAISE EXCEPTION 'Delivery fee must be zero or more';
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
  UPDATE public.orders
  SET delivery_fee = p_delivery_fee,
      payment_method = p_payment_method,
      total_amount = total_amount + p_delivery_fee,
      updated_at = NOW()
  WHERE id = v_order_id;

  RETURN QUERY SELECT unnest(v_order_ids);
END;
$$;

CREATE OR REPLACE FUNCTION public.cancel_customer_order_batch(p_order_id UUID)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_batch_id UUID;
  v_customer_id UUID;
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'customer'::public.user_role THEN
    RAISE EXCEPTION 'Only authenticated customers can cancel an order';
  END IF;

  SELECT o.order_batch_id, o.customer_id
  INTO v_batch_id, v_customer_id
  FROM public.orders o
  WHERE o.id = p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_customer_id <> auth.uid() THEN
    RAISE EXCEPTION 'Order not found';
  END IF;

  PERFORM o.id
  FROM public.orders o
  WHERE o.order_batch_id = v_batch_id
  ORDER BY o.id
  FOR UPDATE;

  IF EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE o.order_batch_id = v_batch_id
      AND (
        o.status <> 'PENDING_PAYMENT'
        OR o.delivery_status <> 'pending'
      )
  ) THEN
    RAISE EXCEPTION 'Delivery can no longer be cancelled';
  END IF;

  UPDATE public.orders
  SET status = 'CANCELLED', updated_at = NOW()
  WHERE order_batch_id = v_batch_id
    AND customer_id = auth.uid()
    AND status = 'PENDING_PAYMENT'
    AND delivery_status = 'pending';

  UPDATE public.products p
  SET stock = p.stock + items.quantity,
      updated_at = NOW()
  FROM (
    SELECT oi.product_id, sum(oi.quantity)::INTEGER AS quantity
    FROM public.order_items oi
    JOIN public.orders o ON o.id = oi.order_id
    WHERE o.order_batch_id = v_batch_id
    GROUP BY oi.product_id
  ) items
  WHERE p.id = items.product_id;

  UPDATE public.rider_presence rp
  SET is_available = TRUE, updated_at = NOW()
  WHERE rp.rider_id IN (
    SELECT o.rider_id
    FROM public.orders o
    WHERE o.order_batch_id = v_batch_id
      AND o.rider_id IS NOT NULL
  )
  AND NOT EXISTS (
    SELECT 1
    FROM public.orders active_order
    WHERE active_order.rider_id = rp.rider_id
      AND active_order.status <> 'CANCELLED'
      AND active_order.delivery_status IN (
        'pending', 'accepted', 'picking_up', 'in_transit'
      )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT
) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.cancel_customer_order_batch(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_customer_orders_with_payment(
  JSONB, TEXT, UUID, DOUBLE PRECISION, DOUBLE PRECISION, NUMERIC, TEXT
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.cancel_customer_order_batch(UUID)
  TO authenticated;
