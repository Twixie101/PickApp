ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS price_zmw NUMERIC(12, 2);

UPDATE public.products
SET price_zmw = price
WHERE price_zmw IS NULL;
