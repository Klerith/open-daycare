-- SPEC 10: rooms and children tables, enums, RLS, and default rooms seed

CREATE TYPE child_status AS ENUM ('active', 'archived');
CREATE TYPE relationship_type AS ENUM ('father', 'mother', 'guardian');

CREATE TABLE rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  daycare_id uuid NOT NULL REFERENCES daycares(id),
  name text NOT NULL CHECK (char_length(trim(name)) > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT rooms_daycare_name_key UNIQUE (daycare_id, name)
);

ALTER TABLE rooms ENABLE ROW LEVEL SECURITY;
CREATE INDEX rooms_daycare_id_idx ON rooms (daycare_id);

CREATE TABLE children (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id uuid NOT NULL REFERENCES rooms(id),
  full_name text NOT NULL CHECK (char_length(trim(full_name)) > 0),
  birth_date date NOT NULL,
  enrolled_at date NOT NULL,
  medical_notes text,
  allergy_tags text[] NOT NULL DEFAULT '{}',
  photo_consent boolean NOT NULL DEFAULT true,
  status child_status NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE children ENABLE ROW LEVEL SECURITY;
CREATE INDEX children_room_status_idx ON children (room_id, status);

CREATE TRIGGER children_set_updated_at
  BEFORE UPDATE ON public.children
  FOR EACH ROW
  EXECUTE FUNCTION private.set_updated_at();

-- Helper: whether a room belongs to the current user's daycare
CREATE OR REPLACE FUNCTION private.room_in_current_daycare(target_room_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.rooms r
    WHERE r.id = target_room_id
      AND r.daycare_id = private.current_user_daycare_id()
  );
$$;

REVOKE ALL ON FUNCTION private.room_in_current_daycare(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.room_in_current_daycare(uuid) TO authenticated;

-- RLS policies: rooms
CREATE POLICY "rooms_select_own_daycare" ON rooms
  FOR SELECT
  TO authenticated
  USING (daycare_id = private.current_user_daycare_id());

CREATE POLICY "rooms_staff_insert" ON rooms
  FOR INSERT
  TO authenticated
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND daycare_id = private.current_user_daycare_id()
  );

CREATE POLICY "rooms_staff_update" ON rooms
  FOR UPDATE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND daycare_id = private.current_user_daycare_id()
  )
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND daycare_id = private.current_user_daycare_id()
  );

CREATE POLICY "rooms_staff_delete" ON rooms
  FOR DELETE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND daycare_id = private.current_user_daycare_id()
  );

-- RLS policies: children
CREATE POLICY "children_select_own_daycare" ON children
  FOR SELECT
  TO authenticated
  USING (private.room_in_current_daycare(room_id));

CREATE POLICY "children_staff_insert" ON children
  FOR INSERT
  TO authenticated
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND private.room_in_current_daycare(room_id)
  );

CREATE POLICY "children_staff_update" ON children
  FOR UPDATE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND private.room_in_current_daycare(room_id)
  )
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND private.room_in_current_daycare(room_id)
  );

CREATE POLICY "children_staff_delete" ON children
  FOR DELETE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND private.room_in_current_daycare(room_id)
  );

-- Seed: 3 default rooms for Guardería Sala Soles only (no children)
INSERT INTO rooms (daycare_id, name)
SELECT d.id, v.name
FROM public.daycares d
CROSS JOIN (VALUES ('Soles'), ('Estrellas'), ('Arcoíris')) AS v(name)
WHERE d.name = 'Guardería Sala Soles'
ON CONFLICT (daycare_id, name) DO NOTHING;
