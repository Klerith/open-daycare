-- SPEC 08: Move RLS helper functions to private schema and index users.daycare_id

CREATE SCHEMA IF NOT EXISTS private;

CREATE OR REPLACE FUNCTION private.current_user_daycare_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT daycare_id FROM public.users WHERE id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION private.has_role(roles user_role[])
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

REVOKE ALL ON FUNCTION private.current_user_daycare_id() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.has_role(user_role[]) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.current_user_daycare_id() TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_role(user_role[]) TO authenticated;

DROP POLICY "users_read_own_daycare" ON users;
DROP POLICY "users_staff_insert" ON users;
DROP POLICY "users_staff_update" ON users;
DROP POLICY "users_admin_delete" ON users;

CREATE POLICY "users_read_own_daycare" ON users
  FOR SELECT
  TO authenticated
  USING (
    id = (SELECT auth.uid())
    OR daycare_id = private.current_user_daycare_id()
  );

CREATE POLICY "users_staff_insert" ON users
  FOR INSERT
  TO authenticated
  WITH CHECK (private.has_role(ARRAY['staff', 'admin']::user_role[]));

CREATE POLICY "users_staff_update" ON users
  FOR UPDATE
  TO authenticated
  USING (private.has_role(ARRAY['staff', 'admin']::user_role[]))
  WITH CHECK (private.has_role(ARRAY['staff', 'admin']::user_role[]));

CREATE POLICY "users_admin_delete" ON users
  FOR DELETE
  TO authenticated
  USING (private.has_role(ARRAY['admin']::user_role[]));

DROP FUNCTION public.current_user_daycare_id();
DROP FUNCTION public.has_role(user_role[]);

CREATE INDEX users_daycare_id_idx ON users (daycare_id);
