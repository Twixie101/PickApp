CREATE OR REPLACE FUNCTION public.enforce_order_delivery_proofs()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_delivery_transition BOOLEAN;
  v_order_transition BOOLEAN;
  v_pickup_proof_changed BOOLEAN;
  v_pickup_response_changed BOOLEAN;
  v_dropoff_proof_changed BOOLEAN;
  v_delivery_confirmation_changed BOOLEAN;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_delivery_transition := TRUE;
    v_order_transition := TRUE;
    v_pickup_proof_changed :=
      NEW.pickup_photo_url IS NOT NULL
      OR NEW.pickup_photo_uploaded_at IS NOT NULL
      OR NEW.pickup_confirmation_status = 'awaiting_client';
    v_pickup_response_changed :=
      NEW.pickup_confirmed_at IS NOT NULL
      OR NEW.pickup_rejection_reason IS NOT NULL
      OR NEW.pickup_confirmation_status IN ('confirmed', 'rejected');
    -- On insert these coordinates can be the customer's destination, not proof.
    v_dropoff_proof_changed :=
      NEW.dropoff_photo_url IS NOT NULL
      OR NEW.dropoff_photo_uploaded_at IS NOT NULL;
    v_delivery_confirmation_changed := NEW.delivery_confirmed_at IS NOT NULL;
  ELSE
    v_delivery_transition :=
      OLD.delivery_status IS DISTINCT FROM NEW.delivery_status;
    v_order_transition := OLD.status IS DISTINCT FROM NEW.status;
    v_pickup_proof_changed :=
      OLD.pickup_photo_url IS DISTINCT FROM NEW.pickup_photo_url
      OR OLD.pickup_photo_uploaded_at IS DISTINCT FROM NEW.pickup_photo_uploaded_at
      OR (
        OLD.pickup_confirmation_status IS DISTINCT FROM NEW.pickup_confirmation_status
        AND NEW.pickup_confirmation_status = 'awaiting_client'
      );
    v_pickup_response_changed :=
      (
        OLD.pickup_confirmation_status IS DISTINCT FROM NEW.pickup_confirmation_status
        AND NEW.pickup_confirmation_status <> 'awaiting_client'
      )
      OR (
        NEW.pickup_confirmation_status <> 'awaiting_client'
        AND (
          OLD.pickup_confirmed_at IS DISTINCT FROM NEW.pickup_confirmed_at
          OR OLD.pickup_rejection_reason IS DISTINCT FROM NEW.pickup_rejection_reason
        )
      );
    v_dropoff_proof_changed :=
      OLD.dropoff_photo_url IS DISTINCT FROM NEW.dropoff_photo_url
      OR OLD.dropoff_photo_uploaded_at IS DISTINCT FROM NEW.dropoff_photo_uploaded_at
      OR OLD.dropoff_lat IS DISTINCT FROM NEW.dropoff_lat
      OR OLD.dropoff_lng IS DISTINCT FROM NEW.dropoff_lng;
    v_delivery_confirmation_changed :=
      OLD.delivery_confirmed_at IS DISTINCT FROM NEW.delivery_confirmed_at;
  END IF;

  IF TG_OP = 'INSERT'
     AND (
       v_pickup_proof_changed
       OR v_pickup_response_changed
       OR v_dropoff_proof_changed
       OR v_delivery_confirmation_changed
     ) THEN
    RAISE EXCEPTION 'Delivery proof must be submitted after order creation';
  END IF;

  IF v_pickup_proof_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.rider_id
       OR NEW.delivery_status <> 'picking_up'
       OR NEW.pickup_photo_url IS NULL
       OR length(btrim(NEW.pickup_photo_url)) = 0
       OR NEW.pickup_photo_uploaded_at IS NULL
       OR NEW.pickup_confirmation_status <> 'awaiting_client' THEN
      RAISE EXCEPTION 'Only the assigned rider can submit pickup proof while collecting the order';
    END IF;
  END IF;

  IF v_pickup_response_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.customer_id
       OR OLD.pickup_confirmation_status IS DISTINCT FROM 'awaiting_client'
       OR NEW.pickup_confirmation_status NOT IN ('confirmed', 'rejected') THEN
      RAISE EXCEPTION 'Only the customer can respond to submitted pickup proof';
    END IF;
    IF NEW.pickup_confirmation_status = 'confirmed'
       AND (
         NEW.pickup_photo_url IS NULL
         OR length(btrim(NEW.pickup_photo_url)) = 0
         OR NEW.pickup_confirmed_at IS NULL
       ) THEN
      RAISE EXCEPTION 'Pickup proof must be present before it can be confirmed';
    END IF;
    IF NEW.pickup_confirmation_status = 'rejected'
       AND (
         NEW.pickup_confirmed_at IS NOT NULL
         OR NEW.pickup_rejection_reason IS NULL
         OR length(btrim(NEW.pickup_rejection_reason)) = 0
       ) THEN
      RAISE EXCEPTION 'A rejected pickup proof requires a reason';
    END IF;
  END IF;

  IF v_dropoff_proof_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.rider_id
       OR NEW.delivery_status <> 'in_transit'
       OR NEW.pickup_confirmation_status <> 'confirmed'
       OR NEW.pickup_confirmed_at IS NULL
       OR NEW.dropoff_photo_url IS NULL
       OR length(btrim(NEW.dropoff_photo_url)) = 0
       OR NEW.dropoff_photo_uploaded_at IS NULL THEN
      RAISE EXCEPTION 'Only the assigned rider can submit drop-off proof during an active delivery';
    END IF;
  END IF;

  IF v_delivery_confirmation_changed THEN
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM NEW.customer_id
       OR NEW.delivery_status <> 'delivered'
       OR NEW.pickup_confirmation_status <> 'confirmed'
       OR NEW.pickup_confirmed_at IS NULL
       OR NEW.dropoff_photo_url IS NULL
       OR length(btrim(NEW.dropoff_photo_url)) = 0
       OR NEW.dropoff_photo_uploaded_at IS NULL
       OR NEW.delivery_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'Only the customer can confirm delivery after drop-off proof is submitted';
    END IF;
  END IF;

  IF (
       v_delivery_transition
       AND NEW.delivery_status IN ('in_transit', 'picked_up', 'transit')
     )
     OR (
       v_order_transition
       AND NEW.status::TEXT = 'PICKED_UP_VERIFIED'
     ) THEN
    IF NEW.pickup_photo_url IS NULL
       OR length(btrim(NEW.pickup_photo_url)) = 0
       OR NEW.pickup_confirmation_status <> 'confirmed'
       OR NEW.pickup_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'Pickup photo must be confirmed by the customer before transit';
    END IF;
  END IF;

  IF (
       v_delivery_transition AND NEW.delivery_status = 'delivered'
     )
     OR (
       v_order_transition
       AND NEW.status::TEXT IN ('DELIVERED_VERIFIED', 'RELEASED_TO_VENDOR')
     ) THEN
    IF NEW.dropoff_photo_url IS NULL
       OR length(btrim(NEW.dropoff_photo_url)) = 0
       OR NEW.delivery_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'Customer-confirmed drop-off proof is required before delivery completion';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
