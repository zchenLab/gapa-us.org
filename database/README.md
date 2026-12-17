# GAPA membership database

PostgreSQL database for members, dues, events, committees and outreach, plus
the web API the gapa-us.org Join section uses.

| File | What it is |
|---|---|
| `schema.sql` | All tables, views and admin functions, in a `gapa` schema. Re-running it **wipes** that schema. |
| `supabase_api.sql` | The three functions the website may call: `gapa_join`, `gapa_subscribe`, `gapa_tiers`. Run after `schema.sql`. |
| `admin_queries.sql` | Everyday queries: review applications, approve, renew, renewal reminders, mailing list, reports. |
| `demo_data.sql` | Fictional sample people for trying it out. Don't load into the real database. |
| `import_prospects.py` | Turns the Georgia faculty spreadsheet into SQL for the `prospect` (outreach) table. |

## What's in it

- **member**: one row per person who applied or joined (status `pending`, `active`, `lapsed`, ...). Gets a member number like `GAPA-000012`.
- **membership_tier**: categories and dues (Faculty $50, Student/Postdoc $15, Emeritus $20, Affiliate $40, Lifetime $500, Honorary). These are placeholders: edit them to match the bylaws, and the website's drop-down follows.
- **membership**: one row per term (start, end, tier, dues). Renewals add rows, so history is kept.
- **payment**: dues, event fees and donations, with method and reference.
- **committee / committee_role**: board officers and committees, with terms.
- **event / event_registration**: events, members and guests registered, attendance.
- **subscriber**: mailing-list sign-ups from the website.
- **prospect**: outreach contacts (e.g. the faculty spreadsheet). Kept apart from members: these people haven't joined, and their ethnicity there is a name-based guess. Members' own heritage is only what they type on the form.
- Views: `pending_applications`, `member_current`, `renewals_due`, `mailing_list`, `leadership`, `members_by_institution`, `revenue_by_year`, `event_summary`.

## How the website connects

GitHub Pages only serves static files, so the site talks to a hosted
PostgreSQL on [Supabase](https://supabase.com) (free tier is enough):

```
gapa-us.org Join form ──HTTPS──> Supabase API ──> gapa_join()  ──> gapa.member (pending)
                                               └─> gapa_subscribe() ──> gapa.subscriber
```

The website uses Supabase's public key, which can **only** call those three
functions. Every table has row level security with no public policies and the
`gapa` schema is not exposed, so nobody can read the member list from the web.
You manage the data in the Supabase dashboard (Table Editor / SQL Editor) or
with `psql`.

## Setting up Supabase (one time, about 10 minutes)

1. Sign up at supabase.com and create a project (any name, region "East US",
   save the database password somewhere safe).
2. In the project, open **SQL Editor → New query**, paste all of `schema.sql`,
   click **Run**. Then do the same with `supabase_api.sql`.
3. Open **Project Settings → API Keys** (or **API**). Copy the **Project URL**
   and the **publishable** key (older projects call it the **anon public** key).
   Do not use the `service_role` / secret key.
4. Put both in `js/membership.js` (`SUPABASE_URL` and `SUPABASE_KEY`), commit,
   and push. The Apply Online and Subscribe buttons go live with the site.
5. Optional: load the outreach list. On your computer:
   ```
   pip install openpyxl
   python3 database/import_prospects.py Georgia_Asian_American_Faculty_Complete_v5.xlsx > prospects.sql
   psql "<connection string from Supabase: Connect → Session pooler>" -f prospects.sql
   ```
   (`prospects.sql` is ~2 MB; too big to paste into the SQL Editor.)

Until step 4 is done, the forms show "Online sign-up is not open yet".

## Running it locally instead

```
createdb gapa
psql -d gapa -f database/schema.sql
psql -d gapa -f database/supabase_api.sql
psql -d gapa -f database/demo_data.sql      # optional sample data
psql -d gapa -f database/admin_queries.sql
```

## Day to day

- New applications: `SELECT * FROM gapa.pending_applications;`
- Approve and record dues: `SELECT gapa.approve_member(<member_id>, p_method => 'zelle', p_reference => '...');`
- Renew: `SELECT gapa.renew_membership(<member_id>, 'FACULTY', 'card', '...');`
- Monthly: `SELECT gapa.mark_lapsed();` then email `SELECT * FROM gapa.renewals_due;`
- Back up: `pg_dump "<connection string>" -n gapa -f gapa_backup.sql`

## Privacy

This repository is public and GitHub Pages serves every file in it. Never
commit member data, `prospects.sql`, the spreadsheets, or the Supabase
secret key. `.gitignore` blocks the common file names.
