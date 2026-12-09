CREATE OR REPLACE FUNCTION public.notify_order_activity()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_group_key TEXT := COALESCE(NEW.order_batch_id::TEXT, NEW.id::TEXT);
BEGIN
  IF OLD.rider_id IS DISTINCT FROM NEW.rider_id
    AND NEW.rider_id IS NOT NULL
    AND NEW.delivery_status = 'pending'
    AND LOWER(COALESCE(NEW.payment_status, '')) = 'paid' THEN
    PERFORM public.enqueue_order_notification(
      v_group_key || ':rider-assignment',
      NEW.rider_id,
      NEW.id,
      'New delivery request',
      'A customer has paid for the goods and requested a delivery. Open PickApp to review and accept.'
    );
  END IF;

  IF OLD.delivery_status IS DISTINCT FROM NEW.delivery_status THEN
    IF NEW.delivery_status = 'accepted' THEN
      PERFORM public.enqueue_order_notification(
        v_group_key || ':rider-accepted',
        NEW.customer_id,
        NEW.id,
        'Rider confirmed',
        'Your rider accepted the delivery. Follow the live trip in PickApp.'
      );
    ELSIF NEW.delivery_status = 'picking_up' THEN
      PERFORM public.enqueue_order_notification(
        v_group_key || ':pickup-in-progress',
        NEW.customer_id,
        NEW.id,
        'Pickup in progress',
        'Your rider is heading to collect your order.'
      );
    ELSIF NEW.delivery_status = 'delivered' THEN
      PERFORM public.enqueue_order_notification(
        v_group_key || ':delivery-confirmed',
        NEW.rider_id,
        NEW.id,
        'Delivery confirmed',
        'The customer confirmed delivery.'
      );
    END IF;
  END IF;

  IF OLD.pickup_confirmation_status IS DISTINCT FROM NEW.pickup_confirmation_status
    AND NEW.pickup_confirmation_status = 'awaiting_client' THEN
    PERFORM public.enqueue_order_notification(
      NEW.id::TEXT || ':pickup-confirmation',
      NEW.customer_id,
      NEW.id,
      'Confirm your pickup',
      'Your rider uploaded pickup proof. Review it in the live delivery screen.'
    );
  ELSIF OLD.pickup_confirmation_status IS DISTINCT FROM NEW.pickup_confirmation_status
    AND NEW.pickup_confirmation_status = 'confirmed' THEN
    PERFORM public.enqueue_order_notification(
      NEW.id::TEXT || ':pickup-confirmed',
      NEW.rider_id,
      NEW.id,
      'Pickup confirmed',
      'The customer confirmed pickup. You can continue the delivery.'
    );
  END IF;

  IF OLD.dropoff_photo_url IS DISTINCT FROM NEW.dropoff_photo_url
    AND NEW.dropoff_photo_url IS NOT NULL THEN
    PERFORM public.enqueue_order_notification(
      NEW.id::TEXT || ':delivery-confirmation',
      NEW.customer_id,
      NEW.id,
      'Confirm your delivery',
      'Your rider uploaded delivery proof. Review it in the live delivery screen.'
    );
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.notify_order_activity() FROM PUBLIC;

COMMENT ON FUNCTION public.notify_order_activity() IS
  'Dispatches order lifecycle notifications; rider assignment notifications only fire once goods payment is paid.';
