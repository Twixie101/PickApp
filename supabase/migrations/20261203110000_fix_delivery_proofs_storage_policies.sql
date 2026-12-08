DROP POLICY IF EXISTS "PickApp assigned riders upload delivery proofs"
  ON storage.objects;
CREATE POLICY "PickApp assigned riders upload delivery proofs"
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
  );

DROP POLICY IF EXISTS "PickApp assigned riders update delivery proofs"
  ON storage.objects;
CREATE POLICY "PickApp assigned riders update delivery proofs"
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
  );

DROP POLICY IF EXISTS "PickApp order participants read delivery proofs"
  ON storage.objects;
CREATE POLICY "PickApp order participants read delivery proofs"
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
  );
