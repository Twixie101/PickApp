CREATE OR REPLACE FUNCTION public.prevent_product_stock_underflow()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SET search_path = pg_catalog, public
AS $$
BEGIN
  IF NEW.stock < 0 THEN
    RAISE EXCEPTION 'Insufficient stock for product %', OLD.id
      USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS products_stock_underflow_guard ON public.products;
CREATE TRIGGER products_stock_underflow_guard
  BEFORE UPDATE OF stock ON public.products
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_product_stock_underflow();

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.products;
EXCEPTION
  WHEN duplicate_object THEN NULL;
  WHEN undefined_object THEN NULL;
END;
$$;
