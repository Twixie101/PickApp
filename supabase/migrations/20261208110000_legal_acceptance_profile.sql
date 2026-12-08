ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS accepted_legal_version TEXT,
  ADD COLUMN IF NOT EXISTS accepted_legal_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS legal_acceptance_required BOOLEAN NOT NULL DEFAULT FALSE;

COMMENT ON COLUMN public.profiles.accepted_legal_version IS
  'Latest PickApp legal document version accepted by this user.';
COMMENT ON COLUMN public.profiles.accepted_legal_at IS
  'UTC timestamp when the latest PickApp legal version was accepted.';
COMMENT ON COLUMN public.profiles.legal_acceptance_required IS
  'Whether this newly registered user must accept legal terms before entering PickApp.';
