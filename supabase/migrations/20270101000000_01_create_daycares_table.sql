-- SPEC 07: Daycares table with RLS and seed data

CREATE TABLE daycares (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE daycares ENABLE ROW LEVEL SECURITY;

CREATE POLICY "daycares_read" ON daycares
  FOR SELECT USING (true);

CREATE POLICY "daycares_insert" ON daycares
  FOR INSERT WITH CHECK (false);

CREATE POLICY "daycares_update" ON daycares
  FOR UPDATE USING (false);

CREATE POLICY "daycares_delete" ON daycares
  FOR DELETE USING (false);

-- Seed idempotente: 4 guarderías
INSERT INTO daycares (name)
SELECT v.name
FROM (VALUES
  ('Guardería Sala Soles'),
  ('Guardería Arcoíris'),
  ('Guardería Semillitas'),
  ('Guardería Estrellitas')
) AS v(name)
WHERE NOT EXISTS (
  SELECT 1 FROM daycares d WHERE d.name = v.name
);
