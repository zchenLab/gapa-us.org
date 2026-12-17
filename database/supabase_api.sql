-- Web API for the GAPA website (run AFTER schema.sql).
--
-- On Supabase, functions in the "public" schema are callable over HTTPS at
--   POST https://<project>.supabase.co/rest/v1/rpc/<function_name>
-- with the project's public (anon / publishable) key. That key is meant to be
-- in web pages; it can ONLY call the three functions below. It cannot read or
-- change any table in the gapa schema (see the RLS section of schema.sql).
--
--   gapa_join(p jsonb)        membership application  -> pending member
--   gapa_subscribe(p jsonb)   mailing list sign-up
--   gapa_tiers()              membership categories and dues, for the form

BEGIN;

-- Supabase already has these roles. Create them on plain PostgreSQL so this
-- file also loads (and can be tested) there.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        CREATE ROLE anon NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        CREATE ROLE authenticated NOLOGIN;
    END IF;
END $$;

-- Trim, blank -> NULL, and cap the length of a form field.
CREATE OR REPLACE FUNCTION gapa.clean(v text, maxlen int DEFAULT 200)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT NULLIF(left(btrim(regexp_replace(COALESCE(v, ''), '\s+', ' ', 'g')), maxlen), '')
$$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.gapa_join(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = gapa, pg_temp
AS $$
DECLARE
    v_first  text := gapa.clean(p->>'first_name', 80);
    v_last   text := gapa.clean(p->>'last_name', 80);
    v_email  text := lower(gapa.clean(p->>'email', 254));
    v_inst   text := gapa.clean(p->>'institution', 200);
    v_tier   text := upper(gapa.clean(p->>'tier', 20));
    v_stage  text := gapa.clean(p->>'career_stage', 30);
    v_inst_id int;
    v_ok_msg constant jsonb := jsonb_build_object('ok', true,
              'message', 'Thank you. Your application was received; we will be in touch by email.');
BEGIN
    -- Honeypot: a hidden field real people leave empty.
    IF gapa.clean(p->>'company_website') IS NOT NULL THEN
        RETURN v_ok_msg;
    END IF;

    IF v_first IS NULL OR v_last IS NULL OR v_email IS NULL THEN
        RETURN jsonb_build_object('ok', false, 'message', 'Please fill in your first name, last name and email.');
    END IF;
    IF v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RETURN jsonb_build_object('ok', false, 'message', 'Please enter a valid email address.');
    END IF;
    IF v_tier IS NOT NULL AND NOT EXISTS
         (SELECT 1 FROM membership_tier WHERE tier_code = v_tier AND active AND annual_dues > 0) THEN
        v_tier := NULL;
    END IF;
    IF v_stage IS NOT NULL AND v_stage NOT IN ('graduate_student','postdoc','assistant','associate',
                  'full','emeritus','lecturer','staff','administrator','industry','other') THEN
        v_stage := 'other';
    END IF;

    -- Simple flood guard.
    IF (SELECT count(*) FROM member
         WHERE source = 'web_form' AND created_at > now() - interval '10 minutes') >= 20 THEN
        RETURN jsonb_build_object('ok', false, 'message', 'Too many applications right now. Please try again later.');
    END IF;

    -- Same answer whether or not the email is already on file, so the form
    -- can't be used to find out who is a member.
    IF EXISTS (SELECT 1 FROM member WHERE lower(email) = v_email) THEN
        RETURN v_ok_msg;
    END IF;

    SELECT institution_id INTO v_inst_id
      FROM institution
     WHERE lower(name) = lower(v_inst) OR lower(short_name) = lower(v_inst)
     LIMIT 1;

    INSERT INTO member (first_name, last_name, email, phone, institution_id, institution_text,
                        department, title, career_stage, research_area, heritage_self_reported,
                        requested_tier, email_opt_in, directory_opt_in, source, status, notes)
    VALUES (v_first, v_last, v_email,
            gapa.clean(p->>'phone', 40),
            v_inst_id, v_inst,
            gapa.clean(p->>'department', 200),
            gapa.clean(p->>'title', 200),
            v_stage,
            gapa.clean(p->>'research_area', 500),
            gapa.clean(p->>'heritage', 100),
            v_tier,
            COALESCE((p->>'email_opt_in')::boolean, true),
            COALESCE((p->>'directory_opt_in')::boolean, false),
            'web_form', 'pending',
            gapa.clean(p->>'message', 2000));

    -- If they were on the outreach list, mark them as responded.
    UPDATE prospect SET outreach_status = 'responded'
     WHERE lower(email) = v_email AND outreach_status IN ('not_contacted','contacted');

    RETURN v_ok_msg;
EXCEPTION WHEN unique_violation THEN
    RETURN v_ok_msg;
WHEN invalid_text_representation THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Some answers could not be read. Please check the form.');
END $$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.gapa_subscribe(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = gapa, pg_temp
AS $$
DECLARE
    v_email text := lower(gapa.clean(p->>'email', 254));
BEGIN
    IF gapa.clean(p->>'company_website') IS NOT NULL THEN
        RETURN jsonb_build_object('ok', true, 'message', 'Thanks for subscribing.');
    END IF;
    IF v_email IS NULL OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RETURN jsonb_build_object('ok', false, 'message', 'Please enter a valid email address.');
    END IF;
    IF (SELECT count(*) FROM subscriber WHERE subscribed_at > now() - interval '10 minutes') >= 30 THEN
        RETURN jsonb_build_object('ok', false, 'message', 'Too many sign-ups right now. Please try again later.');
    END IF;

    INSERT INTO subscriber (email, name)
    VALUES (v_email, gapa.clean(p->>'name', 120))
    ON CONFLICT (lower(email)) DO UPDATE SET unsubscribed_at = NULL;

    RETURN jsonb_build_object('ok', true, 'message', 'Thanks for subscribing.');
END $$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.gapa_tiers()
RETURNS TABLE (tier_code text, name text, annual_dues numeric, description text)
LANGUAGE sql STABLE
SECURITY DEFINER
SET search_path = gapa, pg_temp
AS $$
    SELECT tier_code, name, annual_dues, description
      FROM membership_tier
     WHERE active AND annual_dues > 0
     ORDER BY is_lifetime, annual_dues DESC;
$$;

-- Only these three functions are callable by the website.
REVOKE ALL ON FUNCTION public.gapa_join(jsonb)      FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gapa_subscribe(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.gapa_tiers()          FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.gapa_join(jsonb)      TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gapa_subscribe(jsonb) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gapa_tiers()          TO anon, authenticated;

COMMIT;
