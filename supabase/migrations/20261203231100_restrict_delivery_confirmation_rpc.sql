REVOKE ALL ON FUNCTION public.confirm_order_delivery(UUID)
  FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.confirm_order_delivery(UUID)
  TO authenticated;
