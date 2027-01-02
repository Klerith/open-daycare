-- SPEC 08: Users table with enums, RLS, and seed staff user

-- Enums
CREATE TYPE user_role AS ENUM ('staff', 'parent', 'admin');
CREATE TYPE user_status AS ENUM ('pending', 'active');

-- Table
CREATE TABLE users (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  daycare_id uuid REFERENCES daycares(id),
  role user_role NOT NULL,
  status user_status NOT NULL DEFAULT 'active',
  full_name text NOT NULL,
  avatar_url text,
  notify_on_post boolean NOT NULL DEFAULT true,
  daily_summary_enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE users ENABLE ROW LEVEL SECURITY;

-- Helpers SECURITY DEFINER para evitar recursión de RLS al leer `users` desde sus propias políticas
CREATE OR REPLACE FUNCTION public.current_user_daycare_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT daycare_id FROM public.users WHERE id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.has_role(roles user_role[])
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.users
    WHERE id = auth.uid() AND role = ANY(roles)
  );
$$;

REVOKE ALL ON FUNCTION public.current_user_daycare_id() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.has_role(user_role[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_user_daycare_id() TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_role(user_role[]) TO authenticated;

-- RLS Policies

-- Read: authenticated users can see users from their same daycare (and themselves)
CREATE POLICY "users_read_own_daycare" ON users
  FOR SELECT
  TO authenticated
  USING (
    id = (SELECT auth.uid())
    OR daycare_id = public.current_user_daycare_id()
  );

-- Insert: only staff and admin can insert
CREATE POLICY "users_staff_insert" ON users
  FOR INSERT
  TO authenticated
  WITH CHECK (public.has_role(ARRAY['staff', 'admin']::user_role[]));

-- Update: staff and admin can update
CREATE POLICY "users_staff_update" ON users
  FOR UPDATE
  TO authenticated
  USING (public.has_role(ARRAY['staff', 'admin']::user_role[]))
  WITH CHECK (public.has_role(ARRAY['staff', 'admin']::user_role[]));

-- Delete: only admin can delete
CREATE POLICY "users_admin_delete" ON users
  FOR DELETE
  TO authenticated
  USING (public.has_role(ARRAY['admin']::user_role[]));

-- Trigger function for auth.users
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
SECURITY DEFINER
SET search_path = public
LANGUAGE plpgsql
AS $$
BEGIN
  INSERT INTO public.users (id, daycare_id, role, full_name, status)
  VALUES (
    NEW.id,
    NULLIF(NEW.raw_user_meta_data->>'daycare_id', '')::uuid,
    COALESCE((NEW.raw_user_meta_data->>'role')::user_role, 'parent'),
    COALESCE(NULLIF(NEW.raw_user_meta_data->>'full_name', ''), split_part(NEW.email, '@', 1)),
    COALESCE((NEW.raw_user_meta_data->>'status')::user_status, 'active')
  );
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();
