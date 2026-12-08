CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.role::TEXT = 'admin'
  );
$$;

REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS admin_status TEXT;

UPDATE public.profiles
SET admin_status = 'approved'
WHERE admin_status IS NULL
   OR admin_status NOT IN ('pending', 'approved', 'suspended');

ALTER TABLE public.profiles
  ALTER COLUMN admin_status SET DEFAULT 'pending',
  ALTER COLUMN admin_status SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.profiles'::REGCLASS
      AND conname = 'profiles_admin_status_check'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_admin_status_check
      CHECK (admin_status IN ('pending', 'approved', 'suspended'));
  END IF;
END;
$$;

ALTER TABLE public.vendors
  ADD COLUMN IF NOT EXISTS approval_status TEXT;

UPDATE public.vendors
SET approval_status = CASE
  WHEN is_active THEN 'approved'
  ELSE 'suspended'
END
WHERE approval_status IS NULL
   OR approval_status NOT IN ('pending', 'approved', 'suspended');

ALTER TABLE public.vendors
  ALTER COLUMN approval_status SET DEFAULT 'pending',
  ALTER COLUMN approval_status SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.vendors'::REGCLASS
      AND conname = 'vendors_approval_status_check'
  ) THEN
    ALTER TABLE public.vendors
      ADD CONSTRAINT vendors_approval_status_check
      CHECK (approval_status IN ('pending', 'approved', 'suspended'));
  END IF;
END;
$$;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS escrow_status TEXT NOT NULL DEFAULT 'unpaid',
  ADD COLUMN IF NOT EXISTS admin_dispute_status TEXT NOT NULL DEFAULT 'none';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.orders'::REGCLASS
      AND conname = 'orders_admin_dispute_status_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_admin_dispute_status_check
      CHECK (
        admin_dispute_status IN (
          'none',
          'open',
          'resolved_release',
          'resolved_refund'
        )
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.orders'::REGCLASS
      AND conname = 'orders_admin_escrow_status_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_admin_escrow_status_check
      CHECK (escrow_status IN ('unpaid', 'held', 'released', 'refunded'));
  END IF;
END;
$$;

CREATE INDEX IF NOT EXISTS idx_profiles_admin_status
  ON public.profiles(role, admin_status);
CREATE INDEX IF NOT EXISTS idx_vendors_approval_status
  ON public.vendors(approval_status, is_active);
CREATE INDEX IF NOT EXISTS idx_orders_admin_review
  ON public.orders(escrow_status, admin_dispute_status, created_at DESC);

CREATE OR REPLACE FUNCTION public.guard_profile_admin_fields()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF public.is_admin() THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.role::TEXT = 'admin' THEN
      RAISE EXCEPTION 'Only an existing admin may create an admin profile'
        USING ERRCODE = '42501';
    END IF;
    NEW.admin_status := 'pending';
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.email IS DISTINCT FROM OLD.email
     OR NEW.role::TEXT IS DISTINCT FROM OLD.role::TEXT
     OR NEW.admin_status IS DISTINCT FROM OLD.admin_status THEN
    RAISE EXCEPTION 'Profile identity and admin status are protected'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_admin_fields_guard ON public.profiles;
CREATE TRIGGER profiles_admin_fields_guard
  BEFORE INSERT OR UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.guard_profile_admin_fields();

CREATE OR REPLACE FUNCTION public.guard_vendor_admin_fields()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF public.is_admin() THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.approval_status <> 'pending' THEN
      RAISE EXCEPTION 'New storefronts require admin approval'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.approval_status IS DISTINCT FROM OLD.approval_status
     OR NEW.is_active IS DISTINCT FROM OLD.is_active THEN
    RAISE EXCEPTION 'Storefront approval and suspension are admin-controlled'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS vendors_admin_fields_guard ON public.vendors;
CREATE TRIGGER vendors_admin_fields_guard
  BEFORE INSERT OR UPDATE ON public.vendors
  FOR EACH ROW
  EXECUTE FUNCTION public.guard_vendor_admin_fields();

CREATE OR REPLACE FUNCTION public.guard_rider_presence_approval()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_admin_status TEXT;
BEGIN
  IF public.is_admin() OR NOT NEW.is_available THEN
    RETURN NEW;
  END IF;

  SELECT p.admin_status
  INTO v_admin_status
  FROM public.profiles p
  WHERE p.id = NEW.rider_id
    AND p.role::TEXT = 'rider';

  IF v_admin_status IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION 'Rider account must be approved before going online'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

DO $$
BEGIN
  IF to_regclass('public.rider_presence') IS NOT NULL THEN
    EXECUTE 'UPDATE public.rider_presence rp
      SET is_available = FALSE
      FROM public.profiles p
      WHERE p.id = rp.rider_id
        AND (p.role::TEXT <> ''rider'' OR p.admin_status <> ''approved'')';
    EXECUTE 'DROP TRIGGER IF EXISTS rider_presence_approval_guard
      ON public.rider_presence';
    EXECUTE 'CREATE TRIGGER rider_presence_approval_guard
      BEFORE INSERT OR UPDATE OF is_available ON public.rider_presence
      FOR EACH ROW
      EXECUTE FUNCTION public.guard_rider_presence_approval()';
  END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS public.admin_action_log (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id UUID NOT NULL REFERENCES public.profiles(id),
  subject_type TEXT NOT NULL,
  subject_id UUID NOT NULL,
  action TEXT NOT NULL,
  reason TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  metadata JSONB NOT NULL DEFAULT '{}'::JSONB
);

ALTER TABLE public.admin_action_log ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON TABLE public.admin_action_log TO authenticated;

DROP POLICY IF EXISTS "PickApp admins read all profiles" ON public.profiles;
CREATE POLICY "PickApp admins read all profiles"
  ON public.profiles FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS "PickApp admins read all vendors" ON public.vendors;
CREATE POLICY "PickApp admins read all vendors"
  ON public.vendors FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS "Anyone can view active vendors" ON public.vendors;
DROP POLICY IF EXISTS "Anyone can read active vendors" ON public.vendors;
CREATE POLICY "PickApp approved storefronts are visible"
  ON public.vendors FOR SELECT TO anon, authenticated
  USING (is_active AND approval_status = 'approved');

DROP POLICY IF EXISTS "PickApp admins read all orders" ON public.orders;
CREATE POLICY "PickApp admins read all orders"
  ON public.orders FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS "PickApp admins read all order items" ON public.order_items;
CREATE POLICY "PickApp admins read all order items"
  ON public.order_items FOR SELECT TO authenticated
  USING (public.is_admin());

DO $$
BEGIN
  IF to_regclass('public.rider_presence') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS "PickApp admins read all rider presence"
      ON public.rider_presence';
    EXECUTE 'CREATE POLICY "PickApp admins read all rider presence"
      ON public.rider_presence FOR SELECT TO authenticated
      USING (public.is_admin())';
  END IF;

  IF to_regclass('public.escrow_transactions') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS "PickApp admins read all escrow transactions"
      ON public.escrow_transactions';
    EXECUTE 'CREATE POLICY "PickApp admins read all escrow transactions"
      ON public.escrow_transactions FOR SELECT TO authenticated
      USING (public.is_admin())';
  END IF;
END;
$$;

DROP POLICY IF EXISTS "PickApp admins read admin action log"
  ON public.admin_action_log;
CREATE POLICY "PickApp admins read admin action log"
  ON public.admin_action_log FOR SELECT TO authenticated
  USING (public.is_admin());

DO $$
BEGIN
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS "PickApp admins read delivery proofs"
      ON storage.objects';
    EXECUTE $policy$
      CREATE POLICY "PickApp admins read delivery proofs"
        ON storage.objects FOR SELECT TO authenticated
        USING (
          bucket_id = 'delivery-proofs'
          AND public.is_admin()
        )
    $policy$;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_ops_summary()
RETURNS JSONB
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_summary JSONB;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_build_object(
    'active_orders',
      (SELECT COUNT(*) FROM public.orders o
       WHERE lower(o.status::TEXT) NOT IN ('delivered', 'cancelled')),
    'delivered_today',
      (SELECT COUNT(*) FROM public.orders o
       WHERE o.delivery_status = 'delivered'
         AND o.delivery_confirmed_at IS NOT NULL
         AND (o.delivery_confirmed_at AT TIME ZONE 'Africa/Lusaka')::DATE =
             (NOW() AT TIME ZONE 'Africa/Lusaka')::DATE),
    'pending_approvals',
      (SELECT COUNT(*) FROM public.vendors v
       WHERE v.approval_status = 'pending')
      +
      (SELECT COUNT(*) FROM public.profiles p
       WHERE p.role::TEXT = 'rider'
         AND p.admin_status = 'pending'),
    'open_disputes',
      (SELECT COUNT(*) FROM public.orders o
       WHERE o.admin_dispute_status = 'open'
          OR o.pickup_confirmation_status = 'rejected')
  )
  INTO v_summary;

  RETURN v_summary;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_ops_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_ops_summary() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_vendor_status(
  p_vendor_id UUID,
  p_status TEXT,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_reason TEXT := NULLIF(BTRIM(p_reason), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE = '42501';
  END IF;
  IF p_status NOT IN ('approved', 'suspended') THEN
    RAISE EXCEPTION 'Vendor status must be approved or suspended';
  END IF;
  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'A reason is required for this admin action';
  END IF;

  UPDATE public.vendors
  SET approval_status = p_status,
      is_active = (p_status = 'approved')
  WHERE id = p_vendor_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Vendor was not found';
  END IF;

  INSERT INTO public.admin_action_log (
    actor_id, subject_type, subject_id, action, reason
  )
  VALUES (
    auth.uid(), 'vendor', p_vendor_id, p_status, v_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_vendor_status(UUID, TEXT, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_vendor_status(UUID, TEXT, TEXT)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_rider_status(
  p_rider_id UUID,
  p_status TEXT,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_reason TEXT := NULLIF(BTRIM(p_reason), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE = '42501';
  END IF;
  IF p_status NOT IN ('approved', 'suspended') THEN
    RAISE EXCEPTION 'Rider status must be approved or suspended';
  END IF;
  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'A reason is required for this admin action';
  END IF;

  UPDATE public.profiles
  SET admin_status = p_status
  WHERE id = p_rider_id
    AND role::TEXT = 'rider';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Rider profile was not found';
  END IF;

  IF p_status = 'suspended'
     AND to_regclass('public.rider_presence') IS NOT NULL THEN
    EXECUTE 'UPDATE public.rider_presence
      SET is_available = FALSE
      WHERE rider_id = $1'
      USING p_rider_id;
  END IF;

  INSERT INTO public.admin_action_log (
    actor_id, subject_type, subject_id, action, reason
  )
  VALUES (
    auth.uid(), 'rider', p_rider_id, p_status, v_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_rider_status(UUID, TEXT, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_rider_status(UUID, TEXT, TEXT)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_resolve_order_escrow(
  p_order_id UUID,
  p_decision TEXT,
  p_reason TEXT
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
DECLARE
  v_order RECORD;
  v_reason TEXT := NULLIF(BTRIM(p_reason), '');
  v_escrow_relation REGCLASS := to_regclass('public.escrow_transactions');
  v_status_type TEXT;
  v_status_kind "char";
  v_new_status TEXT;
  v_set_clause TEXT;
  v_affected INTEGER;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE = '42501';
  END IF;
  IF p_decision NOT IN ('release', 'refund') THEN
    RAISE EXCEPTION 'Decision must be release or refund';
  END IF;
  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'A reason is required to resolve escrow';
  END IF;

  SELECT o.escrow_status, o.delivery_status, o.delivery_confirmed_at
  INTO v_order
  FROM public.orders o
  WHERE o.id = p_order_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order was not found';
  END IF;
  IF v_order.escrow_status <> 'held' THEN
    RAISE EXCEPTION 'Only held escrow can be resolved';
  END IF;
  IF p_decision = 'release'
     AND (
       v_order.delivery_status <> 'delivered'
       OR v_order.delivery_confirmed_at IS NULL
     ) THEN
    RAISE EXCEPTION
      'Payout release requires customer-confirmed delivery';
  END IF;

  IF v_escrow_relation IS NOT NULL THEN
    SELECT format_type(a.atttypid, a.atttypmod), t.typtype
    INTO v_status_type, v_status_kind
    FROM pg_attribute a
    JOIN pg_type t ON t.oid = a.atttypid
    WHERE a.attrelid = v_escrow_relation
      AND a.attname = 'status'
      AND NOT a.attisdropped;

    IF v_status_type IS NULL
       OR NOT EXISTS (
         SELECT 1
         FROM pg_attribute a
         WHERE a.attrelid = v_escrow_relation
           AND a.attname = 'order_id'
           AND NOT a.attisdropped
       ) THEN
      RAISE EXCEPTION 'Optional escrow_transactions schema is unsupported';
    END IF;

    IF v_status_kind = 'e' THEN
      SELECT e.enumlabel
      INTO v_new_status
      FROM pg_enum e
      JOIN pg_attribute a ON a.atttypid = e.enumtypid
      WHERE a.attrelid = v_escrow_relation
        AND a.attname = 'status'
        AND lower(e.enumlabel) = CASE p_decision
          WHEN 'release' THEN 'released'
          ELSE 'refunded'
        END
      LIMIT 1;
      IF v_new_status IS NULL THEN
        RAISE EXCEPTION 'Escrow status enum does not support this decision';
      END IF;
    ELSE
      v_new_status := CASE p_decision
        WHEN 'release' THEN 'released'
        ELSE 'refunded'
      END;
    END IF;

    v_set_clause := format('status = $1::%s', v_status_type);
    IF EXISTS (
      SELECT 1 FROM pg_attribute
      WHERE attrelid = v_escrow_relation
        AND attname = 'updated_at'
        AND NOT attisdropped
    ) THEN
      v_set_clause := v_set_clause || ', updated_at = NOW()';
    END IF;
    IF p_decision = 'release' AND EXISTS (
      SELECT 1 FROM pg_attribute
      WHERE attrelid = v_escrow_relation
        AND attname = 'released_at'
        AND NOT attisdropped
    ) THEN
      v_set_clause := v_set_clause || ', released_at = NOW()';
    END IF;

    EXECUTE format(
      'UPDATE %s SET %s
       WHERE order_id = $2
         AND lower(status::TEXT) IN
           (''pending'', ''in_escrow'', ''held'', ''disputed'')',
      v_escrow_relation,
      v_set_clause
    )
    USING v_new_status, p_order_id;
    GET DIAGNOSTICS v_affected = ROW_COUNT;
    IF v_affected = 0 THEN
      RAISE EXCEPTION 'No held escrow transaction was found for this order';
    END IF;
  END IF;

  UPDATE public.orders
  SET escrow_status = CASE p_decision
        WHEN 'release' THEN 'released'
        ELSE 'refunded'
      END,
      admin_dispute_status = CASE p_decision
        WHEN 'release' THEN 'resolved_release'
        ELSE 'resolved_refund'
      END,
      updated_at = NOW()
  WHERE id = p_order_id
    AND escrow_status = 'held';

  INSERT INTO public.admin_action_log (
    actor_id, subject_type, subject_id, action, reason
  )
  VALUES (
    auth.uid(), 'order', p_order_id, p_decision, v_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_resolve_order_escrow(UUID, TEXT, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_order_escrow(UUID, TEXT, TEXT)
  TO authenticated;
