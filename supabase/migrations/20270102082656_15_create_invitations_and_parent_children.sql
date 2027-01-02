-- SPEC 15: Invitations and parent linking (reconciled)

CREATE TYPE invitation_status AS ENUM ('pending', 'accepted', 'expired', 'cancelled');

CREATE TABLE public.invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  child_id uuid NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  invited_by uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  full_name text NOT NULL,
  email text NOT NULL,
  relationship relationship_type NOT NULL,
  code text UNIQUE NOT NULL,
  status invitation_status NOT NULL DEFAULT 'pending',
  expires_at timestamptz NOT NULL,
  accepted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.invitations ENABLE ROW LEVEL SECURITY;
CREATE INDEX invitations_child_status_idx ON public.invitations (child_id, status);

CREATE TABLE public.parent_children (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  parent_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  child_id uuid NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  relationship relationship_type NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (parent_id, child_id)
);

ALTER TABLE public.parent_children ENABLE ROW LEVEL SECURITY;
CREATE INDEX parent_children_child_id_idx ON public.parent_children (child_id);

-- RLS: invitations (staff/admin of the child's daycare; no anonymous access)

CREATE POLICY "invitations_select_staff" ON public.invitations
  FOR SELECT
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = invitations.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  );

CREATE POLICY "invitations_staff_insert" ON public.invitations
  FOR INSERT
  TO authenticated
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND invited_by = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = invitations.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  );

CREATE POLICY "invitations_staff_update" ON public.invitations
  FOR UPDATE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = invitations.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  )
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = invitations.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  );

CREATE POLICY "invitations_staff_delete" ON public.invitations
  FOR DELETE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = invitations.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  );

-- RLS: parent_children

CREATE POLICY "parent_children_select" ON public.parent_children
  FOR SELECT
  TO authenticated
  USING (
    parent_id = (SELECT auth.uid())
    OR (
      private.has_role(ARRAY['staff', 'admin']::user_role[])
      AND EXISTS (
        SELECT 1 FROM public.children c
        WHERE c.id = parent_children.child_id
          AND private.room_in_current_daycare(c.room_id)
      )
    )
  );

CREATE POLICY "parent_children_staff_insert" ON public.parent_children
  FOR INSERT
  TO authenticated
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = parent_children.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  );

CREATE POLICY "parent_children_staff_update" ON public.parent_children
  FOR UPDATE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = parent_children.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  )
  WITH CHECK (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = parent_children.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  );

CREATE POLICY "parent_children_staff_delete" ON public.parent_children
  FOR DELETE
  TO authenticated
  USING (
    private.has_role(ARRAY['staff', 'admin']::user_role[])
    AND EXISTS (
      SELECT 1 FROM public.children c
      WHERE c.id = parent_children.child_id
        AND private.room_in_current_daycare(c.room_id)
    )
  );
