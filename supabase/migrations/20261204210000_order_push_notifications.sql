CREATE EXTENSION IF NOT EXISTS pg_net;
CREATE EXTENSION IF NOT EXISTS pg_cron;

CREATE TABLE IF NOT EXISTS public.user_push_tokens (
  token TEXT PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  platform TEXT NOT NULL CHECK (
    platform IN ('android', 'ios', 'web', 'macos', 'windows', 'linux', 'other')
  ),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_user_push_tokens_user_id
  ON public.user_push_tokens(user_id);

ALTER TABLE public.user_push_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_push_tokens FROM anon, authenticated;
GRANT SELECT, DELETE ON public.user_push_tokens TO service_role;

CREATE TABLE IF NOT EXISTS public.order_notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  event_key TEXT NOT NULL,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  target_screen TEXT NOT NULL DEFAULT 'tracking'
    CHECK (target_screen = 'tracking'),
  payload JSONB NOT NULL DEFAULT '{}'::JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  read_at TIMESTAMPTZ,
  push_status TEXT NOT NULL DEFAULT 'pending'
    CHECK (push_status IN ('pending', 'sending', 'sent', 'failed', 'skipped')),
  push_attempts INTEGER NOT NULL DEFAULT 0 CHECK (push_attempts >= 0),
  next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  push_started_at TIMESTAMPTZ,
  pushed_at TIMESTAMPTZ,
  last_push_error TEXT,
  CONSTRAINT order_notifications_event_recipient_unique
    UNIQUE (event_key, user_id)
);

CREATE INDEX IF NOT EXISTS idx_order_notifications_user_created
  ON public.order_notifications(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_order_notifications_push_queue
  ON public.order_notifications(next_attempt_at)
  WHERE push_status IN ('pending', 'sending');

ALTER TABLE public.order_notifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_notifications FROM anon, authenticated;
GRANT SELECT ON public.order_notifications TO authenticated;
GRANT UPDATE (read_at) ON public.order_notifications TO authenticated;
GRANT SELECT, UPDATE ON public.order_notifications TO service_role;

DROP POLICY IF EXISTS "Users read their order notifications"
  ON public.order_notifications;
CREATE POLICY "Users read their order notifications"
  ON public.order_notifications FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "Users mark their order notifications read"
  ON public.order_notifications;
CREATE POLICY "Users mark their order notifications read"
  ON public.order_notifications FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.register_order_push_token(
  p_token TEXT,
  p_platform TEXT
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to register a push token'
      USING ERRCODE = '42501';
  END IF;
  IF p_token IS NULL OR LENGTH(TRIM(p_token)) < 20 THEN
    RAISE EXCEPTION 'Push token is invalid'
      USING ERRCODE = '22023';
  END IF;
  IF p_platform NOT IN ('android', 'ios', 'web', 'macos', 'windows', 'linux', 'other') THEN
    RAISE EXCEPTION 'Push platform is invalid'
      USING ERRCODE = '22023';
  END IF;

  DELETE FROM public.user_push_tokens
  WHERE token = p_token AND user_id <> auth.uid();

  INSERT INTO public.user_push_tokens (token, user_id, platform)
  VALUES (p_token, auth.uid(), p_platform)
  ON CONFLICT (token) DO UPDATE
  SET user_id = EXCLUDED.user_id,
      platform = EXCLUDED.platform,
      updated_at = NOW();
END;
$$;

CREATE OR REPLACE FUNCTION public.unregister_order_push_token(p_token TEXT)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to unregister a push token'
      USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.user_push_tokens
  WHERE token = p_token AND user_id = auth.uid();
END;
$$;

REVOKE ALL ON FUNCTION public.register_order_push_token(TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.unregister_order_push_token(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_order_push_token(TEXT, TEXT)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.unregister_order_push_token(TEXT)
  TO authenticated;

CREATE TABLE IF NOT EXISTS public.order_notification_push_deliveries (
  notification_id UUID NOT NULL
    REFERENCES public.order_notifications(id) ON DELETE CASCADE,
  token TEXT NOT NULL,
  delivery_status TEXT NOT NULL DEFAULT 'pending'
    CHECK (delivery_status IN ('pending', 'sent', 'invalid')),
  attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_error TEXT,
  PRIMARY KEY (notification_id, token)
);

ALTER TABLE public.order_notification_push_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_notification_push_deliveries
  FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE
  ON public.order_notification_push_deliveries TO service_role;

CREATE OR REPLACE FUNCTION public.claim_order_notification_push(
  p_notification_id UUID
)
RETURNS TABLE (
  id UUID,
  user_id UUID,
  order_id UUID,
  title TEXT,
  body TEXT,
  payload JSONB
)
LANGUAGE SQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  UPDATE public.order_notifications AS notification
  SET push_status = 'sending',
      push_attempts = notification.push_attempts + 1,
      push_started_at = NOW(),
      last_push_error = NULL
  WHERE notification.id = p_notification_id
    AND notification.push_attempts < 5
    AND (
      (notification.push_status = 'pending'
        AND notification.next_attempt_at <= NOW())
      OR
      (notification.push_status = 'sending'
        AND notification.push_started_at < NOW() - INTERVAL '2 minutes')
    )
  RETURNING
    notification.id,
    notification.user_id,
    notification.order_id,
    notification.title,
    notification.body,
    notification.payload;
$$;

CREATE OR REPLACE FUNCTION public.complete_order_notification_push(
  p_notification_id UUID,
  p_result TEXT,
  p_error TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_attempts INTEGER;
BEGIN
  IF p_result NOT IN ('sent', 'failed', 'skipped') THEN
    RAISE EXCEPTION 'Invalid push result'
      USING ERRCODE = '22023';
  END IF;

  SELECT notification.push_attempts
  INTO v_attempts
  FROM public.order_notifications AS notification
  WHERE notification.id = p_notification_id
    AND notification.push_status = 'sending'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Push notification is not claimed'
      USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.order_notifications AS notification
  SET push_status = CASE
        WHEN p_result = 'sent' THEN 'sent'
        WHEN p_result = 'skipped' THEN 'skipped'
        WHEN v_attempts >= 5 THEN 'failed'
        ELSE 'pending'
      END,
      pushed_at = CASE WHEN p_result = 'sent' THEN NOW() ELSE NULL END,
      next_attempt_at = NOW() + make_interval(
        secs => LEAST(300, 15 * (2 ^ GREATEST(v_attempts - 1, 0)))::INTEGER
      ),
      push_started_at = NULL,
      last_push_error = LEFT(p_error, 500)
  WHERE notification.id = p_notification_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_order_notification_push(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.complete_order_notification_push(UUID, TEXT, TEXT)
  FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.claim_order_notification_push(UUID)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.complete_order_notification_push(UUID, TEXT, TEXT)
  TO service_role;

CREATE OR REPLACE FUNCTION public.dispatch_order_notification_push(
  p_notification_id UUID
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_dispatch_secret TEXT;
BEGIN
  SELECT decrypted_secret
  INTO v_dispatch_secret
  FROM vault.decrypted_secrets
  WHERE name = 'order_push_dispatch_secret'
  LIMIT 1;

  IF v_dispatch_secret IS NULL THEN
    UPDATE public.order_notifications
    SET push_status = 'pending',
        next_attempt_at = NOW() + INTERVAL '5 minutes',
        last_push_error = 'Order push dispatch secret is not configured'
    WHERE id = p_notification_id
      AND push_status = 'pending';
    RETURN;
  END IF;

  PERFORM net.http_post(
    url := 'https://alfwbatboisdumplkwve.supabase.co/functions/v1/send-order-push',
    headers := jsonb_build_object(
      'Content-Type',
      'application/json',
      'X-Order-Push-Secret',
      v_dispatch_secret
    ),
    body := jsonb_build_object('notificationId', p_notification_id),
    timeout_milliseconds := 1000
  );
EXCEPTION WHEN OTHERS THEN
  UPDATE public.order_notifications
  SET last_push_error = LEFT(SQLERRM, 500),
      next_attempt_at = NOW() + INTERVAL '1 minute'
  WHERE id = p_notification_id
    AND push_status IN ('pending', 'sending');
END;
$$;

CREATE OR REPLACE FUNCTION public.enqueue_order_notification(
  p_event_key TEXT,
  p_user_id UUID,
  p_order_id UUID,
  p_title TEXT,
  p_body TEXT
)
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_notification_id UUID;
BEGIN
  IF p_user_id IS NULL OR p_user_id = auth.uid() THEN
    RETURN;
  END IF;

  INSERT INTO public.order_notifications (
    event_key, user_id, order_id, title, body, target_screen, payload
  )
  VALUES (
    p_event_key,
    p_user_id,
    p_order_id,
    p_title,
    p_body,
    'tracking',
    jsonb_build_object('orderId', p_order_id, 'targetScreen', 'tracking')
  )
  ON CONFLICT (event_key, user_id) DO NOTHING
  RETURNING id INTO v_notification_id;

  IF v_notification_id IS NOT NULL THEN
    PERFORM public.dispatch_order_notification_push(v_notification_id);
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_order_activity()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_group_key TEXT := COALESCE(NEW.order_batch_id::TEXT, NEW.id::TEXT);
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.rider_id IS NOT NULL
      AND NEW.delivery_status = 'pending' THEN
      PERFORM public.enqueue_order_notification(
        v_group_key || ':rider-assignment',
        NEW.rider_id,
        NEW.id,
        'New delivery request',
        'A customer has requested a delivery. Open PickApp to review and accept.'
      );
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.rider_id IS DISTINCT FROM NEW.rider_id
    AND NEW.rider_id IS NOT NULL
    AND NEW.delivery_status = 'pending' THEN
    PERFORM public.enqueue_order_notification(
      v_group_key || ':rider-assignment',
      NEW.rider_id,
      NEW.id,
      'New delivery request',
      'A customer has requested a delivery. Open PickApp to review and accept.'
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
        'The customer confirmed delivery. Your payout is being settled.'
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

DROP TRIGGER IF EXISTS orders_notify_order_activity ON public.orders;
CREATE TRIGGER orders_notify_order_activity
  AFTER INSERT OR UPDATE OF
    rider_id,
    delivery_status,
    pickup_confirmation_status,
    dropoff_photo_url
  ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_order_activity();

CREATE OR REPLACE FUNCTION public.retry_pending_order_notification_pushes()
RETURNS VOID
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_notification_id UUID;
BEGIN
  UPDATE public.order_notifications
  SET push_status = 'failed',
      push_started_at = NULL,
      last_push_error = COALESCE(
        last_push_error,
        'Push dispatch exceeded the retry limit'
      )
  WHERE push_status = 'sending'
    AND push_started_at < NOW() - INTERVAL '2 minutes'
    AND push_attempts >= 5;

  FOR v_notification_id IN
    SELECT notification.id
    FROM public.order_notifications AS notification
    WHERE notification.push_attempts < 5
      AND (
        (notification.push_status = 'pending'
          AND notification.next_attempt_at <= NOW())
        OR
        (notification.push_status = 'sending'
          AND notification.push_started_at < NOW() - INTERVAL '2 minutes')
      )
    ORDER BY notification.next_attempt_at
    LIMIT 100
  LOOP
    PERFORM public.dispatch_order_notification_push(v_notification_id);
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.dispatch_order_notification_push(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.enqueue_order_notification(TEXT, UUID, UUID, TEXT, TEXT)
  FROM PUBLIC;
REVOKE ALL ON FUNCTION public.notify_order_activity() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.retry_pending_order_notification_pushes()
  FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM cron.job
    WHERE jobname = 'retry-pending-order-notification-pushes'
  ) THEN
    PERFORM cron.schedule(
      'retry-pending-order-notification-pushes',
      '* * * * *',
      'SELECT public.retry_pending_order_notification_pushes()'
    );
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'order_notifications'
  ) THEN
    ALTER PUBLICATION supabase_realtime
      ADD TABLE public.order_notifications;
  END IF;
END;
$$;
