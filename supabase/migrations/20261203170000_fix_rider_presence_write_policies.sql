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

  IF public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
    RAISE EXCEPTION 'Only rider accounts may go online'
      USING ERRCODE = '42501';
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

  IF EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE o.rider_id = NEW.rider_id
      AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
      AND lower(o.status::TEXT) <> 'cancelled'
  ) THEN
    RAISE EXCEPTION 'Complete your active delivery before going online'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$$;

DO $$
BEGIN
  IF to_regclass('public.rider_presence') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS "Riders create own presence"
      ON public.rider_presence';
    EXECUTE 'CREATE POLICY "Riders create own presence"
      ON public.rider_presence FOR INSERT TO authenticated
      WITH CHECK (
        rider_id = auth.uid()
        AND public.current_user_role() = ''rider''::public.user_role
      )';

    EXECUTE 'DROP POLICY IF EXISTS "Riders update own presence"
      ON public.rider_presence';
    EXECUTE 'CREATE POLICY "Riders update own presence"
      ON public.rider_presence FOR UPDATE TO authenticated
      USING (
        rider_id = auth.uid()
        AND public.current_user_role() = ''rider''::public.user_role
      )
      WITH CHECK (
        rider_id = auth.uid()
        AND public.current_user_role() = ''rider''::public.user_role
      )';

    EXECUTE 'DROP TRIGGER IF EXISTS rider_presence_approval_guard
      ON public.rider_presence';
    EXECUTE 'CREATE TRIGGER rider_presence_approval_guard
      BEFORE INSERT OR UPDATE OF is_available ON public.rider_presence
      FOR EACH ROW
      EXECUTE FUNCTION public.guard_rider_presence_approval()';
  END IF;
END;
$$;
