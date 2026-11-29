BEGIN;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS app_origin text NOT NULL DEFAULT '1vela';

-- Older versions created a 1Vela profile for every Supabase Auth signup.
-- Keep those rows, but mark users who exist only in other app user tables as external.
UPDATE public.profiles AS profile
SET app_origin = 'other'
WHERE COALESCE((
    SELECT auth_user.raw_user_meta_data ->> 'app_origin'
    FROM auth.users AS auth_user
    WHERE auth_user.id = profile.id
  ), '') <> '1vela'
  AND (
    EXISTS (SELECT 1 FROM public.gochati_users AS gochati_user WHERE gochati_user.id = profile.id)
    OR EXISTS (SELECT 1 FROM public.chatdunia_users AS chatdunia_user WHERE chatdunia_user.id = profile.id)
  );

CREATE INDEX IF NOT EXISTS profiles_app_origin_created_at_idx
  ON public.profiles (app_origin, created_at DESC);

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles (id, full_name, phone, app_origin)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data ->> 'full_name', ''),
    COALESCE(NEW.raw_user_meta_data ->> 'phone', ''),
    '1vela'
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP POLICY IF EXISTS "Admins can view all profiles" ON public.profiles;
CREATE POLICY "Admins can view all profiles" ON public.profiles
  FOR SELECT TO authenticated
  USING (
    app_origin = '1vela'
    AND (
      auth.uid() = id
      OR EXISTS (SELECT 1 FROM public.admin_users WHERE user_id = auth.uid())
    )
  );

DROP POLICY IF EXISTS "profiles_select_own" ON public.profiles;
CREATE POLICY "profiles_select_own" ON public.profiles
  FOR SELECT TO authenticated
  USING (auth.uid() = id AND app_origin = '1vela');

DROP POLICY IF EXISTS "profiles_update_own" ON public.profiles;
CREATE POLICY "profiles_update_own" ON public.profiles
  FOR UPDATE TO authenticated
  USING (auth.uid() = id AND app_origin = '1vela')
  WITH CHECK (auth.uid() = id AND app_origin = '1vela');

COMMIT;
