-- Everyday queries for running the membership list.
-- Run in psql (\i admin_queries.sql runs them all) or copy one at a time into
-- the Supabase SQL Editor.
SET search_path = gapa;

-- 1. New applications from the website, oldest first
SELECT * FROM pending_applications;

-- 2. Approve an application (replace 7 with the member_id from query 1).
--    Records their first term in the tier they asked for, plus the payment.
-- SELECT approve_member(7, p_method => 'zelle', p_reference => 'confirmation #');
-- SELECT approve_member(7, p_waived => true);                 -- comped, no dues
-- UPDATE member SET status = 'rejected' WHERE member_id = 7;  -- not approved

-- 3. Renew an existing member
-- SELECT renew_membership(7, 'FACULTY', 'card', 'receipt id');

-- 4. Everyone with their current term
SELECT member_number, first_name, last_name, email, institution, tier_code, ends_on, status
  FROM member_current ORDER BY last_name, first_name;

-- 5. Renewals due in the next 60 days (for reminder emails)
SELECT * FROM renewals_due;

-- 6. Mark expired members as lapsed (run monthly)
SELECT mark_lapsed() AS newly_lapsed;

-- 7. Announcement list (members who opted in + website subscribers)
SELECT email, greeting_name FROM mailing_list;

-- 8. Board and committees
SELECT * FROM leadership;

-- 9. Members per institution / money in per year / event headcounts
SELECT * FROM members_by_institution;
SELECT * FROM revenue_by_year;
SELECT * FROM event_summary;

-- 10. Outreach: prospects not yet contacted, by university
SELECT i.name AS institution, count(*) AS not_contacted
  FROM prospect p LEFT JOIN institution i USING (institution_id)
 WHERE outreach_status = 'not_contacted' AND email IS NOT NULL
 GROUP BY 1 ORDER BY 2 DESC;

-- 11. Mark a batch of prospects as contacted
-- UPDATE prospect SET outreach_status = 'contacted', last_contacted_on = current_date
--  WHERE institution_id = (SELECT institution_id FROM institution WHERE name = 'Emory University')
--    AND outreach_status = 'not_contacted';

-- 12. Find a person anywhere
-- SELECT * FROM member   WHERE last_name ILIKE 'chen%';
-- SELECT * FROM prospect WHERE last_name ILIKE 'chen%';
