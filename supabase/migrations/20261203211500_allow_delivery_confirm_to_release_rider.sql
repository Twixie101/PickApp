CREATE OR REPLACE FUNCTION public.guard_rider_presence_approval()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_admin_status TEXT;
  v_releasing_from_confirm BOOLEAN;
BEGIN
  IF public.is_admin() OR NOT NEW.is_available THEN
    RETURN NEW;
  END IF;

  v_releasing_from_confirm :=
    COALESCE(current_setting('pickapp.releasing_rider_on_delivery_confirm', true), '') = 'on';

  IF NOT v_releasing_from_confirm
     AND public.current_user_role() IS DISTINCT FROM 'rider'::public.user_role THEN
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
$function$;

CREATE OR REPLACE FUNCTION public.confirm_order_delivery(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rider_id UUID;
BEGIN
  IF auth.uid() IS NULL
     OR public.current_user_role() IS DISTINCT FROM 'customer'::public.user_role THEN
    RAISE EXCEPTION 'Only the customer can confirm delivery';
  END IF;

  SELECT o.rider_id INTO v_rider_id
  FROM public.orders o
  WHERE o.id = p_order_id
    AND o.customer_id = auth.uid()
    AND o.delivery_status = 'in_transit'
    AND lower(o.status) <> 'cancelled'
    AND o.pickup_confirmation_status = 'confirmed'
    AND o.dropoff_photo_url IS NOT NULL
    AND length(btrim(o.dropoff_photo_url)) > 0
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A valid drop-off proof is required before confirming delivery';
  END IF;

  UPDATE public.orders
  SET delivery_confirmed_at = NOW(),
      delivery_status = 'delivered',
      status = 'delivered',
      updated_at = NOW()
  WHERE id = p_order_id
    AND customer_id = auth.uid()
    AND delivery_status = 'in_transit'
    AND lower(status) <> 'cancelled'
    AND delivery_confirmed_at IS NULL;

  IF v_rider_id IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.orders o
    WHERE o.rider_id = v_rider_id
      AND o.delivery_status IN ('pending', 'accepted', 'picking_up', 'in_transit')
      AND lower(o.status) <> 'cancelled'
  ) THEN
    PERFORM set_config('pickapp.releasing_rider_on_delivery_confirm', 'on', true);
    UPDATE public.rider_presence
    SET is_available = TRUE, updated_at = NOW()
    WHERE rider_id = v_rider_id;
  END IF;
END;
$function$;
