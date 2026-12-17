-- Made-up sample data for trying the database out. Every person here is
-- fictional (example.edu addresses). Do not load this into the real database.
--   psql -d gapa -f demo_data.sql
BEGIN;
SET search_path = gapa;

INSERT INTO institution (name, short_name, kind, system, city, email_domain) VALUES
  ('Example State University', 'ESU', 'university', 'USG',     'Atlanta', 'example.edu'),
  ('Sample College',           'SC',  'college',    'Private', 'Macon',   'sample.edu')
ON CONFLICT (name) DO NOTHING;

INSERT INTO member (first_name, last_name, email, institution_id, department, title, career_stage, status, email_opt_in, directory_opt_in)
SELECT f, l, e, (SELECT institution_id FROM institution WHERE short_name = s), d, t, c, 'pending', true, o
  FROM (VALUES
    ('Avery','Demo-One',  'avery.demo1@example.edu','ESU','Chemistry','Associate Professor','associate', true),
    ('Blake','Demo-Two',  'blake.demo2@example.edu','ESU','Biology',  'Assistant Professor','assistant', false),
    ('Casey','Demo-Three','casey.demo3@sample.edu', 'SC', 'History',  'Professor',          'full',      true),
    ('Devon','Demo-Four', 'devon.demo4@example.edu','ESU','Physics',  'PhD Student',        'graduate_student', false)
  ) v(f,l,e,s,d,t,c,o);

-- Back-date one term so it shows up as due for renewal.
INSERT INTO membership (member_id, tier_code, starts_on, ends_on, dues_amount)
SELECT member_id, 'FACULTY', current_date - 340, current_date + 25, 50
  FROM member WHERE email = 'avery.demo1@example.edu';
INSERT INTO payment (member_id, membership_id, amount, method, paid_on)
SELECT m.member_id, ms.membership_id, 50, 'zelle', current_date - 340
  FROM member m JOIN membership ms USING (member_id) WHERE m.email = 'avery.demo1@example.edu';

SELECT renew_membership(member_id, 'FACULTY', 'card', 'demo-ch-001')
  FROM member WHERE email = 'blake.demo2@example.edu';
SELECT renew_membership(member_id, 'LIFETIME', 'check', '#1024')
  FROM member WHERE email = 'casey.demo3@sample.edu';
SELECT renew_membership(member_id, 'STUDENT', 'paypal', 'demo-pp-9')
  FROM member WHERE email = 'devon.demo4@example.edu';

INSERT INTO committee_role (committee_id, member_id, role, starts_on)
SELECT c.committee_id, m.member_id, r, current_date - 30
  FROM (VALUES ('Board of Directors','casey.demo3@sample.edu','President'),
               ('Board of Directors','avery.demo1@example.edu','Treasurer'),
               ('Membership','blake.demo2@example.edu','Chair')) v(cn, em, r)
  JOIN committee c ON c.name = v.cn
  JOIN member m ON m.email = v.em;

INSERT INTO event (title, kind, starts_at, venue, capacity, member_fee, nonmember_fee)
VALUES ('Annual Meeting (demo)', 'annual_meeting', now() + interval '60 days', 'Example State University', 120, 0, 25);

INSERT INTO event_registration (event_id, member_id)
SELECT e.event_id, m.member_id FROM event e, member m
 WHERE e.title = 'Annual Meeting (demo)' AND m.status = 'active';
INSERT INTO event_registration (event_id, guest_name, guest_email)
SELECT event_id, 'Guest Demo', 'guest.demo@example.org' FROM event WHERE title = 'Annual Meeting (demo)';

COMMIT;
