ALTER TABLE public.vendors
  ADD COLUMN IF NOT EXISTS market_zone TEXT;

UPDATE public.vendors
SET market_zone = zone
WHERE market_zone IS NULL;
