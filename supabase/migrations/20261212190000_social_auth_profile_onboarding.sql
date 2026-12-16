ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS avatar_url TEXT,
  ADD COLUMN IF NOT EXISTS age_confirmed_at TIMESTAMPTZ;

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_email TEXT;
  v_full_name TEXT;
  v_avatar_url TEXT;
BEGIN
  v_email := NULLIF(BTRIM(COALESCE(NEW.email, '')), '');
  IF v_email IS NULL THEN
    v_email := 'oauth-' || NEW.id::TEXT || '@privaterelay.pickapp.local';
  END IF;

  v_full_name := COALESCE(
    NULLIF(BTRIM(COALESCE(NEW.raw_user_meta_data ->> 'full_name', '')), ''),
    NULLIF(BTRIM(COALESCE(NEW.raw_user_meta_data ->> 'name', '')), '')
  );
  v_avatar_url := COALESCE(
    NULLIF(BTRIM(COALESCE(NEW.raw_user_meta_data ->> 'avatar_url', '')), ''),
    NULLIF(BTRIM(COALESCE(NEW.raw_user_meta_data ->> 'picture', '')), '')
  );

  INSERT INTO public.profiles (
    id, email, full_name, avatar_url, role, legal_acceptance_required
  )
  VALUES (
    NEW.id, v_email, v_full_name, v_avatar_url, 'customer', TRUE
  )
  ON CONFLICT (id) DO UPDATE
  SET full_name = COALESCE(public.profiles.full_name, EXCLUDED.full_name),
      avatar_url = COALESCE(public.profiles.avatar_url, EXCLUDED.avatar_url);

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_auth_user();

CREATE OR REPLACE FUNCTION public.complete_social_profile(
  p_role TEXT,
  p_age_confirmed_at TEXT,
  p_full_name TEXT DEFAULT NULL,
  p_avatar_url TEXT DEFAULT NULL
)
RETURNS public.profiles
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role public.user_role;
  v_age TIMESTAMPTZ;
  v_profile public.profiles;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF p_role NOT IN ('customer', 'vendor', 'rider') THEN
    RAISE EXCEPTION 'Invalid PickApp role' USING ERRCODE = '22023';
  END IF;

  v_role := p_role::public.user_role;
  v_age := NULLIF(BTRIM(COALESCE(p_age_confirmed_at, '')), '')::TIMESTAMPTZ;
  IF v_age IS NULL THEN
    RAISE EXCEPTION 'Age confirmation is required' USING ERRCODE = '22023';
  END IF;

  UPDATE public.profiles
  SET role = v_role,
      full_name = COALESCE(NULLIF(BTRIM(COALESCE(p_full_name, '')), ''),
                           full_name),
      avatar_url = COALESCE(NULLIF(BTRIM(COALESCE(p_avatar_url, '')), ''),
                            avatar_url),
      age_confirmed_at = v_age,
      legal_acceptance_required = TRUE
  WHERE id = auth.uid()
  RETURNING * INTO v_profile;

  IF v_profile.id IS NULL THEN
    RAISE EXCEPTION 'Profile was not created' USING ERRCODE = 'P0002';
  END IF;
  RETURN v_profile;
END;
$$;

REVOKE ALL ON FUNCTION public.complete_social_profile(text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.complete_social_profile(text,text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.guard_profile_admin_fields()
RETURNS TRIGGER
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $$
BEGIN
  IF public.is_admin() THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.role::TEXT = 'admin' THEN
      RAISE EXCEPTION 'Only an existing admin may create an admin profile'
        USING ERRCODE = '42501';
    END IF;
    NEW.admin_status := 'pending';
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.email IS DISTINCT FROM OLD.email
     OR NEW.admin_status IS DISTINCT FROM OLD.admin_status THEN
    RAISE EXCEPTION 'Profile identity and admin status are protected'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.role::TEXT IS DISTINCT FROM OLD.role::TEXT THEN
    IF NEW.id IS DISTINCT FROM auth.uid()
       OR OLD.age_confirmed_at IS NOT NULL
       OR NEW.age_confirmed_at IS NULL
       OR NEW.role::TEXT NOT IN ('customer', 'vendor', 'rider') THEN
      RAISE EXCEPTION 'Profile identity and role changes are protected'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;
