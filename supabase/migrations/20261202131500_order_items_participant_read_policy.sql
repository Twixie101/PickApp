DROP POLICY IF EXISTS "Participants read order items"
  ON public.order_items;

CREATE POLICY "Participants read order items"
  ON public.order_items
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.orders o
      LEFT JOIN public.vendors v ON v.id = o.vendor_id
      WHERE o.id = order_items.order_id
        AND (
          o.customer_id = auth.uid()
          OR o.rider_id = auth.uid()
          OR v.owner_id = auth.uid()
        )
    )
  );
