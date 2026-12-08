ALTER TABLE public.rider_presence
  ALTER COLUMN display_name SET DEFAULT 'Rider';

UPDATE public.rider_presence
SET display_name = 'Rider'
WHERE display_name IS NULL;
