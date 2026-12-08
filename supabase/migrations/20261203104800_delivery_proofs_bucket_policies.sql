DO $$
BEGIN
  IF to_regclass('storage.buckets') IS NULL THEN
    RAISE NOTICE 'Skipping delivery-proofs bucket: storage.buckets does not exist';
    RETURN;
  END IF;

  EXECUTE $bucket$
    INSERT INTO storage.buckets (id, name, public)
    VALUES ('delivery-proofs', 'delivery-proofs', FALSE)
    ON CONFLICT (id) DO UPDATE
    SET name = EXCLUDED.name,
        public = FALSE
  $bucket$;
END;
$$;

DO $$
DECLARE
  v_owner NAME;
  v_is_superuser BOOLEAN;
BEGIN
  IF to_regclass('storage.objects') IS NULL THEN
    RAISE NOTICE 'Skipping delivery-proof policies: storage.objects does not exist';
    RETURN;
  END IF;

  SELECT r.rolname
  INTO v_owner
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  JOIN pg_roles r ON r.oid = c.relowner
  WHERE n.nspname = 'storage'
    AND c.relname = 'objects';

  SELECT r.rolsuper
  INTO v_is_superuser
  FROM pg_roles r
  WHERE r.rolname = current_user;

  IF current_user <> v_owner
     AND NOT COALESCE(v_is_superuser, FALSE)
     AND NOT pg_has_role(current_user, v_owner, 'member') THEN
    RAISE WARNING
      'Skipping delivery-proof policies: migration role cannot assume storage.objects owner %; run supabase/manual/20261202110001_delivery_storage_policies.sql as supabase_admin',
      v_owner;
    RETURN;
  END IF;

  EXECUTE format('SET ROLE %I', v_owner);

  EXECUTE 'DROP POLICY IF EXISTS "PickApp assigned riders upload delivery proofs" ON storage.objects';
  EXECUTE $policy$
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
      )
  $policy$;

  EXECUTE 'DROP POLICY IF EXISTS "PickApp assigned riders update delivery proofs" ON storage.objects';
  EXECUTE $policy$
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
      )
  $policy$;

  EXECUTE 'DROP POLICY IF EXISTS "PickApp assigned riders delete delivery proofs" ON storage.objects';
  EXECUTE $policy$
    CREATE POLICY "PickApp assigned riders delete delivery proofs"
      ON storage.objects FOR DELETE TO authenticated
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
  $policy$;

  EXECUTE 'DROP POLICY IF EXISTS "PickApp order participants read delivery proofs" ON storage.objects';
  EXECUTE $policy$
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
      )
  $policy$;

  EXECUTE 'RESET ROLE';
END;
$$;
