CREATE OR REPLACE FUNCTION public.can_access_order(p_order_id UUID)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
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

REVOKE ALL ON FUNCTION public.can_access_order(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_access_order(UUID) TO authenticated;

ALTER TABLE public.order_messages ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT ON public.order_messages TO authenticated;

DROP POLICY IF EXISTS "Order participants read messages"
  ON public.order_messages;
CREATE POLICY "Order participants read messages"
  ON public.order_messages
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.id = order_messages.order_id
        AND (o.customer_id = auth.uid() OR o.rider_id = auth.uid())
    )
  );

DROP POLICY IF EXISTS "Order participants send messages"
  ON public.order_messages;
CREATE POLICY "Order participants send messages"
  ON public.order_messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.id = order_messages.order_id
        AND (o.customer_id = auth.uid() OR o.rider_id = auth.uid())
    )
    AND (
      message_type = 'text'
      OR (
        message_type = 'verification_photo'
        AND public.current_user_role() = 'rider'
        AND EXISTS (
          SELECT 1
          FROM public.orders o
          WHERE o.id = order_messages.order_id
            AND o.rider_id = auth.uid()
            AND (
              (order_messages.verification_type = 'pickup'
               AND o.delivery_status = 'picking_up')
              OR
              (order_messages.verification_type = 'dropoff'
               AND o.delivery_status = 'in_transit')
            )
        )
      )
    )
  );
