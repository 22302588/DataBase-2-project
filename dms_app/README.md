# Disaster Management web app

**Public visitors (no login)** can view:
- response teams, their members' names and roles, their status, assigned disaster and tasks
- shelters and how full they are
- active disasters with registered / assisted totals

**Staff (users in the "Staff" group)** log in and can edit everything:
teams, members, tasks, disasters, shelters, victims (staff only: personal data),
resources (stock) and relief distributions (which take items off the stock automatically).

## First-time setup
1. `py -m pip install -r requirements.txt`
2. Copy `.env.example` to `.env`; paste your Neon connection string and a SECRET_KEY.
3. Create the tables on Neon: run `schema.sql` (new database) -- or, if the first 10 tables
   already exist, run only `add_tasks.sql`.
4. `py create_staff.py yourname`   (creates the Staff group + a login)
5. Optional demo data: run `seed_demo.sql` in the PostgreSQL extension.
6. `py app.py`  then open http://127.0.0.1:5000

## Files
- `app.py`            routes and database code
- `templates/`        the pages (public.html, staff_*.html ...)
- `static/style.css`  styling
- `create_staff.py`   adds a staff login
