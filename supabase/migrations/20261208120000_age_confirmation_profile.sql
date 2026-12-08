ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS age_confirmed_at TIMESTAMPTZ;

COMMENT ON COLUMN public.profiles.age_confirmed_at IS
  'UTC timestamp when the user confirmed meeting PickApp age eligibility during registration.';
