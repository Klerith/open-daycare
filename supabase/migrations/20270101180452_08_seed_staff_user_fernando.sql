-- SPEC 08: Seed staff user fernando@google.com linked to Guardería Sala Soles

DO $$
DECLARE
  v_daycare_id uuid;
  v_user_id uuid := gen_random_uuid();
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE email = 'fernando@google.com') THEN
    RETURN;
  END IF;

  SELECT id INTO v_daycare_id FROM public.daycares WHERE name = 'Guardería Sala Soles' LIMIT 1;

  INSERT INTO auth.users (
    instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at, confirmation_token, recovery_token,
    email_change_token_new, email_change
  ) VALUES (
    '00000000-0000-0000-0000-000000000000',
    v_user_id,
    'authenticated',
    'authenticated',
    'fernando@google.com',
    extensions.crypt('Abc123456@', extensions.gen_salt('bf')),
    now(),
    jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email')),
    jsonb_build_object('daycare_id', v_daycare_id, 'role', 'staff', 'full_name', 'Fernando'),
    now(), now(), '', '', '', ''
  );

  INSERT INTO auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  VALUES (
    v_user_id::text,
    v_user_id,
    jsonb_build_object('sub', v_user_id::text, 'email', 'fernando@google.com', 'email_verified', true, 'phone_verified', false),
    'email',
    now(), now(), now()
  );
END $$;
