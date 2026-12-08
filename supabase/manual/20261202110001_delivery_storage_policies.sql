-- Run in the Supabase SQL Editor as supabase_admin, which can assume the
-- supabase_storage_admin owner role. Supabase Storage already enables RLS here.
SET ROLE supabase_storage_admin;

DROP POLICY IF EXISTS "PickApp public avatar reads" ON storage.objects;
CREATE POLICY "PickApp public avatar reads"
  ON storage.objects FOR SELECT TO anon, authenticated
  USING (bucket_id = 'avatars');

DROP POLICY IF EXISTS "PickApp users manage own avatars" ON storage.objects;
CREATE POLICY "PickApp users manage own avatars"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::TEXT
  );

DROP POLICY IF EXISTS "PickApp users update own avatars" ON storage.objects;
CREATE POLICY "PickApp users update own avatars"
  ON storage.objects FOR UPDATE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::TEXT
  )
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::TEXT
  );

DROP POLICY IF EXISTS "PickApp users delete own avatars" ON storage.objects;
CREATE POLICY "PickApp users delete own avatars"
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::TEXT
  );

DROP POLICY IF EXISTS "PickApp public store banner reads" ON storage.objects;
CREATE POLICY "PickApp public store banner reads"
  ON storage.objects FOR SELECT TO anon, authenticated
  USING (bucket_id = 'store-banners');

DROP POLICY IF EXISTS "PickApp vendors upload store banners" ON storage.objects;
CREATE POLICY "PickApp vendors upload store banners"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'store-banners'
    AND EXISTS (
      SELECT 1
      FROM public.vendors v
      WHERE v.owner_id = auth.uid()
        AND (
          v.id::TEXT = (storage.foldername(name))[1]
          OR v.owner_id::TEXT = (storage.foldername(name))[1]
        )
    )
  );

DROP POLICY IF EXISTS "PickApp vendors update store banners" ON storage.objects;
CREATE POLICY "PickApp vendors update store banners"
  ON storage.objects FOR UPDATE TO authenticated
  USING (
    bucket_id = 'store-banners'
    AND EXISTS (
      SELECT 1
      FROM public.vendors v
      WHERE v.owner_id = auth.uid()
        AND (
          v.id::TEXT = (storage.foldername(name))[1]
          OR v.owner_id::TEXT = (storage.foldername(name))[1]
        )
    )
  )
  WITH CHECK (
    bucket_id = 'store-banners'
    AND EXISTS (
      SELECT 1
      FROM public.vendors v
      WHERE v.owner_id = auth.uid()
        AND (
          v.id::TEXT = (storage.foldername(name))[1]
          OR v.owner_id::TEXT = (storage.foldername(name))[1]
        )
    )
  );

DROP POLICY IF EXISTS "PickApp vendors delete store banners" ON storage.objects;
CREATE POLICY "PickApp vendors delete store banners"
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'store-banners'
    AND EXISTS (
      SELECT 1
      FROM public.vendors v
      WHERE v.owner_id = auth.uid()
        AND (
          v.id::TEXT = (storage.foldername(name))[1]
          OR v.owner_id::TEXT = (storage.foldername(name))[1]
        )
    )
  );

DROP POLICY IF EXISTS "PickApp assigned riders upload delivery proofs"
  ON storage.objects;
CREATE POLICY "PickApp assigned riders upload delivery proofs"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'delivery-proofs'
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.id = public.storage_order_id(objects.name)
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
      WHERE o.id = public.storage_order_id(objects.name)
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
      WHERE o.id = public.storage_order_id(objects.name)
        AND o.rider_id = auth.uid()
        AND o.status <> 'CANCELLED'
        AND o.delivery_status IN ('picking_up', 'in_transit')
    )
  );

DROP POLICY IF EXISTS "PickApp assigned riders delete delivery proofs"
  ON storage.objects;
CREATE POLICY "PickApp assigned riders delete delivery proofs"
  ON storage.objects FOR DELETE TO authenticated
  USING (
    bucket_id = 'delivery-proofs'
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.id = public.storage_order_id(objects.name)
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
      WHERE o.id = public.storage_order_id(objects.name)
        AND (
          o.customer_id = auth.uid()
          OR o.rider_id = auth.uid()
          OR v.owner_id = auth.uid()
        )
    )
  );

RESET ROLE;
