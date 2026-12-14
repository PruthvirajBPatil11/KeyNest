# KeyNest: Rental Property Management System

A DBMS mini project. MySQL holds the data and all the business rules (12 tables, 11 triggers, 9 stored
procedures, 3 functions, 3 views). Flask exposes it, and the browser UI shows the SQL, the triggers that
fired and the rows that changed after every click.

## 1. Run it

Needs **MySQL 8.0.16 or newer** (older versions ignore CHECK constraints) and **Python 3.9+**.

```
pip install -r requirements.txt
python setup_db.py        # creates the keynest database and loads sample data
python app.py             # then open http://127.0.0.1:5000
```

If your MySQL root user has a password, set it first (same terminal):

* Windows cmd:        `set KEYNEST_DB_PASSWORD=yourpassword`
* Windows PowerShell: `$env:KEYNEST_DB_PASSWORD="yourpassword"`
* Mac / Linux:        `export KEYNEST_DB_PASSWORD=yourpassword`

Other settings (all optional): `KEYNEST_DB_HOST`, `KEYNEST_DB_PORT`, `KEYNEST_DB_USER`, `KEYNEST_DB_NAME`.

Run `python setup_db.py` again at any time to reset everything to the original sample data.
`python test_api.py` runs 84 automatic checks (it resets the data when it finishes).

## 2. How the project meets the five constraints

| Constraint | Where |
|---|---|
| 6 or more tables | 12 tables, `sql/01_schema.sql` |
| 1:1, 1:N and M:N | **1:1** Tenants-Tenant_Profile and Leases-Lease_Settlements. **1:N** Owners-Properties, Properties-Units, Leases-Rent_Invoices, Rent_Invoices-Payments, Units-Maintenance_Requests, Vendors-Maintenance_Requests. **M:N** Tenants-Units, resolved by Leases. Diagram: `docs/ER_diagram.png` |
| 6-10 complex queries on 2-3 tables | 10 queries, `sql/06_queries.sql` and `docs/QUERIES.md` |
| 2 or more triggers | 11 triggers, `sql/03_triggers.sql` |
| 2 or more stored procedures | 9 procedures, `sql/04_procedures.sql` |

## 3. Files

```
sql/01_schema.sql           tables, keys, CHECK constraints
sql/02_views_indexes.sql    5 indexes, 3 views
sql/03_triggers.sql         3 functions, 11 triggers
sql/04_procedures.sql       9 stored procedures
sql/05_sample_data.sql      sample data, loaded through the procedures and triggers
sql/06_queries.sql          the 10 complex queries (generated from queries.py)
sql/07_demo_script.sql      live demo, everything succeeds
sql/08_rejection_demo.sql   live demo, everything is refused by the database
docs/                       ER diagram, queries, teacher demo steps, normalization, viva notes
app.py  app_meta.py  queries.py  config.py  setup_db.py  export_docs.py  test_api.py
templates/  static/         the web interface
```

After editing `queries.py`, run `python export_docs.py` to regenerate `sql/06_queries.sql` and `docs/QUERIES.md`.

## 4. The interface in one minute

* **Overview**: today's position in one sentence, plus the night skyline. Each window is a unit: lit = let, dark = vacant, striped = under repair, red dot = rent overdue.
* **Buildings**: click a window for the unit sheet (lease, rent, repairs, past tenants). Start a lease, change rent, report a problem.
* **Tenants, Leases, Rent, Repairs**: the day-to-day work. Every action calls a stored procedure.
* **Database activity drawer**: opens after every action with the exact SQL, the steps inside the procedure, the triggers that fired and a before/after diff of the rows. Switch it off in the left rail if you prefer.
* **Query lab**: the 10 queries with SQL, results, EXPLAIN and a plain explanation. Left and right arrow keys move between queries.
* **Database**: browse every table, read the source of every trigger and procedure, see the ER diagram, use a read-only SQL console.
