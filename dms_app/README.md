# Disaster Management web app

Public visitors can VIEW teams, members and what each team is doing.
Staff (users in the "Staff" group) log in and can edit teams and members.

## Setup
1. `pip install -r requirements.txt`
2. Copy `.env.example` to `.env`, paste your Neon connection string and set SECRET_KEY.
3. Run `schema.sql` on Neon (once).
4. `python create_staff.py yourname`   (creates the Staff group + a login)
5. Optional demo data: run `seed_demo.sql` in the PostgreSQL extension.
6. `python app.py`  then open http://127.0.0.1:5000
