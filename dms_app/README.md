# Disaster Management System (CMPE344)

**Public visitors (no login)** can view: response teams, members, status and tasks; shelters and free places;
active disasters with risk level and registered / assisted totals.

**Staff** log in and can edit teams, members, tasks, disasters, shelters (admit people), victims,
resources (restock) and relief distributions, and open the **Reports** page (the team's 8 management queries,
the `v_disaster_overview` view and the `disaster_summary` procedure).

## The SQL folder (run in this order)
| File | What it holds |
|---|---|
| `01_schema.sql` | the 11 tables (10 from the ERD + `tasks`) |
| `02_migrate_add_tasks.sql` | only for a database that already has the first 10 tables |
| `03_functions_triggers.sql` | `shelter_occupancy`, `shelter_available`, `risk_level`; triggers `trg_check_shelter_capacity`, `trg_update_stock` |
| `04_procedures.sql` | 7 procedures (`distribute_relief`, `register_victim`, `update_disaster_status`, `admit_to_shelter`, `restock_resource`, `disaster_summary`, `assign_victim_to_shelter`) |
| `05_views.sql` | `v_disaster_summary`, `v_disaster_overview` |
| `06_insert_sample_data.sql` | optional demo data (needs a staff user first; run once) |
| `07_select_queries.sql` | Q1-Q8 management queries (also shown in the app) |
| `08_tests.sql` | demo calls for every function / procedure |

**Important:** stock is now changed by the database trigger `trg_update_stock`. Run `03`, `04` and `05`
on the database BEFORE starting this version of the app, otherwise distributions will not change stock.

## First-time setup
1. `py -m pip install -r requirements.txt`
2. Copy `.env.example` to `.env`; paste your Neon connection string and a SECRET_KEY. Never commit `.env`.
3. In the PostgreSQL extension run `sql/01_schema.sql` (new database) -- or `sql/02_migrate_add_tasks.sql`
   if the first 10 tables already exist -- then `03`, `04`, `05`.
4. `py create_staff.py yourname`
5. Optional: run `sql/06_insert_sample_data.sql`
6. `py app.py` then open http://127.0.0.1:5000

## Files
`app.py` routes and database code - `templates/` pages - `static/style.css` - `create_staff.py` adds a staff login
