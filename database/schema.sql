-- GAPA membership database (PostgreSQL 14+; works on Supabase)
-- Create a database first:  createdb gapa
-- Then load:                psql -d gapa -f schema.sql
--
-- Everything lives in the "gapa" schema. Re-running this file drops and
-- rebuilds that schema, so it wipes the data in it. Back up first:
--   pg_dump -d gapa -n gapa -f gapa_backup.sql

BEGIN;

DROP SCHEMA IF EXISTS gapa CASCADE;
CREATE SCHEMA gapa;
SET search_path = gapa, public;

-- ---------------------------------------------------------------------------
-- Lookup tables
-- ---------------------------------------------------------------------------

-- Membership categories and their annual dues.
CREATE TABLE membership_tier (
    tier_code        text PRIMARY KEY,                -- e.g. 'FACULTY'
    name             text NOT NULL,
    annual_dues      numeric(8,2) NOT NULL CHECK (annual_dues >= 0),
    term_months      int NOT NULL DEFAULT 12 CHECK (term_months > 0), -- 0 not allowed; use a large value for lifetime
    is_lifetime      boolean NOT NULL DEFAULT false,
    is_voting        boolean NOT NULL DEFAULT true,
    description      text,
    active           boolean NOT NULL DEFAULT true
);

-- Colleges, universities and other employers.
CREATE TABLE institution (
    institution_id   int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name             text NOT NULL UNIQUE,
    short_name       text,
    kind             text NOT NULL DEFAULT 'university'
                     CHECK (kind IN ('university','college','technical_college',
                                     'medical_school','k12','industry','government','other')),
    system           text,                            -- e.g. 'USG', 'TCSG', 'Private'
    city             text,
    state            char(2) DEFAULT 'GA',
    email_domain     text                             -- e.g. 'gatech.edu'
);

-- ---------------------------------------------------------------------------
-- People
-- ---------------------------------------------------------------------------

CREATE TABLE member (
    member_id        int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    member_number    text UNIQUE,                     -- filled by trigger: GAPA-000123
    first_name       text NOT NULL,
    last_name        text NOT NULL,
    preferred_name   text,
    email            text NOT NULL CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    alt_email        text,
    phone            text,
    institution_id   int REFERENCES institution ON DELETE SET NULL,
    institution_text text,                            -- as typed on the web form, before matching
    college          text,
    department       text,
    title            text,                            -- job title as given by the member
    career_stage     text CHECK (career_stage IN ('graduate_student','postdoc','assistant',
                                     'associate','full','emeritus','lecturer','staff',
                                     'administrator','industry','other')),
    research_area    text,
    -- Self-reported by the member on the join form. Optional. Never inferred.
    heritage_self_reported text,
    mailing_city     text,
    mailing_state    char(2),
    website          text,
    orcid            text,
    requested_tier   text REFERENCES membership_tier,   -- chosen on the join form
    source           text NOT NULL DEFAULT 'admin'
                     CHECK (source IN ('admin','web_form','import')),
    status           text NOT NULL DEFAULT 'pending'
                     CHECK (status IN ('pending','active','lapsed','resigned','deceased','rejected')),
    email_opt_in     boolean NOT NULL DEFAULT true,   -- newsletter / announcements
    directory_opt_in boolean NOT NULL DEFAULT false,  -- show in a members directory
    joined_on        date,
    notes            text,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX member_email_uq ON member (lower(email));
CREATE INDEX member_name_idx        ON member (lower(last_name), lower(first_name));
CREATE INDEX member_institution_idx ON member (institution_id);
CREATE INDEX member_status_idx      ON member (status);

-- One row per paid (or comped) membership term. A member renews by getting a
-- new row; history is kept.
CREATE TABLE membership (
    membership_id    int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    member_id        int NOT NULL REFERENCES member ON DELETE CASCADE,
    tier_code        text NOT NULL REFERENCES membership_tier,
    starts_on        date NOT NULL,
    ends_on          date,                            -- last day of the term; NULL = lifetime
    dues_amount      numeric(8,2) NOT NULL CHECK (dues_amount >= 0),
    waived           boolean NOT NULL DEFAULT false,  -- comped / honorary
    created_at       timestamptz NOT NULL DEFAULT now(),
    CHECK (ends_on IS NULL OR ends_on >= starts_on)
);
CREATE INDEX membership_member_idx ON membership (member_id, ends_on DESC);

CREATE TABLE payment (
    payment_id       int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    member_id        int NOT NULL REFERENCES member ON DELETE RESTRICT,
    membership_id    int REFERENCES membership ON DELETE SET NULL,
    event_id         int,                             -- FK added below
    purpose          text NOT NULL DEFAULT 'dues'
                     CHECK (purpose IN ('dues','event','donation','other')),
    amount           numeric(10,2) NOT NULL CHECK (amount > 0),
    method           text NOT NULL
                     CHECK (method IN ('card','paypal','zelle','check','cash','bank_transfer','other')),
    paid_on          date NOT NULL DEFAULT current_date,
    reference        text,                            -- processor id / check number
    refunded         boolean NOT NULL DEFAULT false,
    notes            text,
    created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX payment_member_idx ON payment (member_id);
CREATE INDEX payment_paid_on_idx ON payment (paid_on);

-- ---------------------------------------------------------------------------
-- Leadership
-- ---------------------------------------------------------------------------

CREATE TABLE committee (
    committee_id     int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name             text NOT NULL UNIQUE,            -- 'Board of Directors', 'Membership', ...
    description      text,
    active           boolean NOT NULL DEFAULT true
);

CREATE TABLE committee_role (
    committee_id     int NOT NULL REFERENCES committee ON DELETE CASCADE,
    member_id        int NOT NULL REFERENCES member ON DELETE CASCADE,
    role             text NOT NULL DEFAULT 'member',  -- 'President', 'Chair', 'Treasurer', ...
    starts_on        date NOT NULL,
    ends_on          date,
    PRIMARY KEY (committee_id, member_id, role, starts_on),
    CHECK (ends_on IS NULL OR ends_on > starts_on)
);

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

CREATE TABLE event (
    event_id         int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title            text NOT NULL,
    kind             text NOT NULL DEFAULT 'meeting'
                     CHECK (kind IN ('annual_meeting','meeting','seminar','networking',
                                     'workshop','social','webinar','other')),
    starts_at        timestamptz NOT NULL,
    ends_at          timestamptz,
    venue            text,
    institution_id   int REFERENCES institution ON DELETE SET NULL,
    is_online        boolean NOT NULL DEFAULT false,
    capacity         int CHECK (capacity > 0),
    member_fee       numeric(8,2) NOT NULL DEFAULT 0 CHECK (member_fee >= 0),
    nonmember_fee    numeric(8,2) NOT NULL DEFAULT 0 CHECK (nonmember_fee >= 0),
    description      text,
    CHECK (ends_at IS NULL OR ends_at >= starts_at)
);

ALTER TABLE payment
    ADD CONSTRAINT payment_event_fk FOREIGN KEY (event_id) REFERENCES event ON DELETE SET NULL;

-- A registration is either a member or a guest (name + email).
CREATE TABLE event_registration (
    registration_id  int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id         int NOT NULL REFERENCES event ON DELETE CASCADE,
    member_id        int REFERENCES member ON DELETE CASCADE,
    guest_name       text,
    guest_email      text,
    registered_at    timestamptz NOT NULL DEFAULT now(),
    attended         boolean,                         -- NULL until check-in is recorded
    CHECK (member_id IS NOT NULL OR (guest_name IS NOT NULL AND guest_email IS NOT NULL))
);
CREATE UNIQUE INDEX event_reg_member_uq ON event_registration (event_id, member_id) WHERE member_id IS NOT NULL;
CREATE UNIQUE INDEX event_reg_guest_uq  ON event_registration (event_id, lower(guest_email)) WHERE member_id IS NULL;

-- ---------------------------------------------------------------------------
-- Outreach prospects (e.g. the Georgia faculty contact spreadsheet)
-- Kept apart from members on purpose: these people have not joined or given
-- consent, and any ethnicity here is a name-based guess, not self-reported.
-- ---------------------------------------------------------------------------

CREATE TABLE prospect (
    prospect_id      int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    first_name       text NOT NULL,
    last_name        text NOT NULL,
    email            text,
    phone            text,
    institution_id   int REFERENCES institution ON DELETE SET NULL,
    college          text,
    department       text,
    title            text,
    research_area    text,
    inferred_group   text,                            -- INFERRED from name; verify before use
    inference_confidence text CHECK (inference_confidence IN ('High','Medium','Low')),
    source_url       text,
    outreach_status  text NOT NULL DEFAULT 'not_contacted'
                     CHECK (outreach_status IN ('not_contacted','contacted','responded',
                                                'joined','declined','do_not_contact','bounced')),
    last_contacted_on date,
    member_id        int REFERENCES member ON DELETE SET NULL,   -- set when they join
    notes            text,
    created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX prospect_email_uq ON prospect (lower(email)) WHERE email IS NOT NULL;
CREATE INDEX prospect_institution_idx ON prospect (institution_id);

-- Mailing list sign-ups from the website (people who are not necessarily members).
CREATE TABLE subscriber (
    subscriber_id    int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email            text NOT NULL CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    name             text,
    subscribed_at    timestamptz NOT NULL DEFAULT now(),
    unsubscribed_at  timestamptz
);
CREATE UNIQUE INDEX subscriber_email_uq ON subscriber (lower(email));

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

CREATE FUNCTION touch_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END $$;

CREATE TRIGGER member_touch BEFORE UPDATE ON member
    FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE FUNCTION set_member_number() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.member_number IS NULL THEN
        NEW.member_number := 'GAPA-' || lpad(NEW.member_id::text, 6, '0');
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER member_number BEFORE INSERT ON member
    FOR EACH ROW EXECUTE FUNCTION set_member_number();

-- When a membership term is recorded, mark the member active and set joined_on.
CREATE FUNCTION activate_on_membership() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE member
       SET status    = CASE WHEN status IN ('pending','lapsed') THEN 'active' ELSE status END,
           joined_on = COALESCE(joined_on, NEW.starts_on)
     WHERE member_id = NEW.member_id;
    RETURN NEW;
END $$;

CREATE TRIGGER membership_activate AFTER INSERT ON membership
    FOR EACH ROW EXECUTE FUNCTION activate_on_membership();

-- ---------------------------------------------------------------------------
-- Functions
-- ---------------------------------------------------------------------------

-- Record a renewal (or first join) and, optionally, its payment in one call.
-- The new term starts the day after the current term ends, or today if lapsed.
--   SELECT gapa.renew_membership(12, 'FACULTY', 'zelle', 'ref123');
CREATE FUNCTION renew_membership(p_member_id int, p_tier text,
                                 p_method text DEFAULT NULL, p_reference text DEFAULT NULL,
                                 p_waived boolean DEFAULT false)
RETURNS int LANGUAGE plpgsql AS $$
DECLARE
    t        membership_tier;
    v_start  date;
    v_end    date;
    v_id     int;
BEGIN
    SELECT * INTO t FROM membership_tier WHERE tier_code = p_tier AND active;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown or inactive tier %', p_tier;
    END IF;

    SELECT GREATEST(current_date, max(ends_on) + 1) INTO v_start
      FROM membership WHERE member_id = p_member_id AND ends_on IS NOT NULL;
    v_start := COALESCE(v_start, current_date);
    v_end   := CASE WHEN t.is_lifetime THEN NULL
                    ELSE (v_start + make_interval(months => t.term_months))::date - 1 END;

    INSERT INTO membership (member_id, tier_code, starts_on, ends_on, dues_amount, waived)
    VALUES (p_member_id, p_tier, v_start, v_end,
            CASE WHEN p_waived THEN 0 ELSE t.annual_dues END, p_waived)
    RETURNING membership_id INTO v_id;

    IF NOT p_waived AND t.annual_dues > 0 AND p_method IS NOT NULL THEN
        INSERT INTO payment (member_id, membership_id, purpose, amount, method, reference)
        VALUES (p_member_id, v_id, 'dues', t.annual_dues, p_method, p_reference);
    END IF;
    RETURN v_id;
END $$;

-- Approve a pending web application: records their first term (the tier they
-- asked for, or p_tier) and the dues payment if a method is given.
--   SELECT gapa.approve_member(7, p_method => 'zelle', p_reference => 'abc');
--   SELECT gapa.approve_member(8, p_waived => true);           -- comped
CREATE FUNCTION approve_member(p_member_id int, p_tier text DEFAULT NULL,
                               p_method text DEFAULT NULL, p_reference text DEFAULT NULL,
                               p_waived boolean DEFAULT false)
RETURNS int LANGUAGE plpgsql AS $$
DECLARE v_tier text;
BEGIN
    SELECT COALESCE(p_tier, requested_tier, 'FACULTY') INTO v_tier
      FROM member WHERE member_id = p_member_id AND status = 'pending';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member % is not a pending application', p_member_id;
    END IF;
    UPDATE prospect SET outreach_status = 'joined', member_id = p_member_id
     WHERE lower(email) = (SELECT lower(email) FROM member WHERE member_id = p_member_id);
    RETURN renew_membership(p_member_id, v_tier, p_method, p_reference, p_waived);
END $$;

-- Mark members lapsed when their latest term has ended. Run daily or monthly:
--   SELECT gapa.mark_lapsed();
CREATE FUNCTION mark_lapsed() RETURNS int LANGUAGE sql AS $$
    WITH latest AS (
        SELECT member_id,
               bool_or(ends_on IS NULL) AS has_lifetime,
               max(ends_on)             AS last_end
          FROM membership GROUP BY member_id
    ), upd AS (
        UPDATE member m SET status = 'lapsed'
          FROM latest l
         WHERE l.member_id = m.member_id
           AND m.status = 'active'
           AND NOT l.has_lifetime
           AND l.last_end < current_date
        RETURNING 1
    )
    SELECT count(*)::int FROM upd;
$$;

-- ---------------------------------------------------------------------------
-- Views
-- ---------------------------------------------------------------------------

-- Each member with their most recent term.
CREATE VIEW member_current AS
SELECT DISTINCT ON (m.member_id)
       m.member_id, m.member_number,
       m.first_name, m.last_name, m.email, m.status,
       i.name           AS institution,
       m.department, m.title, m.career_stage,
       ms.tier_code, ms.starts_on, ms.ends_on,
       (ms.ends_on IS NULL OR ms.ends_on >= current_date) AS in_good_standing
  FROM member m
  LEFT JOIN institution i USING (institution_id)
  LEFT JOIN membership ms USING (member_id)
 ORDER BY m.member_id, ms.ends_on DESC NULLS FIRST, ms.starts_on DESC;

-- Members whose term ends in the next 60 days (renewal reminders).
CREATE VIEW renewals_due AS
SELECT member_id, member_number, first_name, last_name, email, tier_code, ends_on,
       ends_on - current_date AS days_left
  FROM member_current
 WHERE status = 'active'
   AND ends_on BETWEEN current_date AND current_date + 60
 ORDER BY ends_on;

-- Announcement mailing list: active members who opted in, plus web subscribers.
CREATE VIEW mailing_list AS
SELECT DISTINCT ON (lower(email)) email, greeting_name, kind
  FROM (
    SELECT email, COALESCE(preferred_name, first_name) AS greeting_name, 'member' AS kind, 1 AS pri
      FROM member WHERE status = 'active' AND email_opt_in
    UNION ALL
    SELECT email, name, 'subscriber', 2
      FROM subscriber WHERE unsubscribed_at IS NULL
  ) x
 ORDER BY lower(email), pri;

-- New applications from the website waiting for review.
CREATE VIEW pending_applications AS
SELECT m.member_id, m.created_at, m.first_name, m.last_name, m.email,
       COALESCE(i.name, m.institution_text) AS institution,
       m.department, m.title, m.career_stage, m.requested_tier, m.notes
  FROM member m LEFT JOIN institution i USING (institution_id)
 WHERE m.status = 'pending'
 ORDER BY m.created_at;

-- Current officers and committee members.
CREATE VIEW leadership AS
SELECT c.name AS committee, cr.role, m.first_name, m.last_name, m.email,
       i.name AS institution, cr.starts_on, cr.ends_on
  FROM committee_role cr
  JOIN committee c USING (committee_id)
  JOIN member m USING (member_id)
  LEFT JOIN institution i ON i.institution_id = m.institution_id
 WHERE cr.ends_on IS NULL OR cr.ends_on >= current_date
 ORDER BY c.name, cr.role, m.last_name;

-- Active members per institution.
CREATE VIEW members_by_institution AS
SELECT COALESCE(i.name, '(none)') AS institution,
       count(*) FILTER (WHERE m.status = 'active') AS active,
       count(*)                                   AS all_time
  FROM member m LEFT JOIN institution i USING (institution_id)
 GROUP BY 1
 ORDER BY active DESC, institution;

-- Money in by year and purpose (refunds excluded).
CREATE VIEW revenue_by_year AS
SELECT extract(year FROM paid_on)::int AS year, purpose,
       count(*) AS payments, sum(amount) AS total
  FROM payment
 WHERE NOT refunded
 GROUP BY 1, 2
 ORDER BY 1, 2;

-- Event headcount.
CREATE VIEW event_summary AS
SELECT e.event_id, e.title, e.starts_at, e.capacity,
       count(r.*)                                 AS registered,
       count(r.*) FILTER (WHERE r.member_id IS NOT NULL) AS members,
       count(r.*) FILTER (WHERE r.member_id IS NULL)     AS guests,
       count(r.*) FILTER (WHERE r.attended)              AS attended
  FROM event e LEFT JOIN event_registration r USING (event_id)
 GROUP BY e.event_id
 ORDER BY e.starts_at;

-- ---------------------------------------------------------------------------
-- Lock down: no direct access for web roles. On Supabase the public website
-- only reaches the database through the functions in supabase_api.sql.
-- Row level security with no policies means only the owner (and Supabase's
-- service_role / dashboard) can read or write these tables.
-- ---------------------------------------------------------------------------

DO $$
DECLARE r record;
BEGIN
    FOR r IN SELECT tablename FROM pg_tables WHERE schemaname = 'gapa' LOOP
        EXECUTE format('ALTER TABLE gapa.%I ENABLE ROW LEVEL SECURITY', r.tablename);
    END LOOP;
END $$;
REVOKE ALL ON SCHEMA gapa FROM PUBLIC;

-- ---------------------------------------------------------------------------
-- Starting data
-- ---------------------------------------------------------------------------

-- Placeholder tiers and dues: edit to match the bylaws.
INSERT INTO membership_tier (tier_code, name, annual_dues, term_months, is_lifetime, is_voting, description) VALUES
  ('FACULTY',  'Faculty',             50.00,  12, false, true,  'Faculty and researchers at any institution'),
  ('STUDENT',  'Student / Postdoc',   15.00,  12, false, false, 'Graduate students and postdoctoral fellows'),
  ('EMERITUS', 'Emeritus',            20.00,  12, false, true,  'Retired faculty'),
  ('AFFILIATE','Affiliate',           40.00,  12, false, false, 'Industry, government and community supporters'),
  ('LIFETIME', 'Lifetime',           500.00, 1200, true, true,  'One-time payment'),
  ('HONORARY', 'Honorary',             0.00,  12, false, false, 'Granted by the board');

INSERT INTO committee (name, description) VALUES
  ('Board of Directors', 'Officers and directors elected under the bylaws'),
  ('Membership',         'Recruitment, renewals and member services'),
  ('Programs & Events',  'Annual meeting, seminars and networking events'),
  ('Communications',     'Website, newsletter and social media');

COMMIT;
