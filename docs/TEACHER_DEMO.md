# Showing the project to your teacher, in SQL

## A. Load the database (once, before the demo)

1. Start MySQL and open **MySQL Workbench**, then connect to your local server.
2. Either run `python setup_db.py` in a terminal, **or** load the files by hand:
   `File > Open SQL Script`, pick `sql/01_schema.sql`, press the lightning bolt (**Ctrl+Shift+Enter**).
   Repeat for `02`, `03`, `04`, `05` **in that order**.
3. Check it worked. Open a new query tab and run:
   ```sql
   USE keynest;
   SHOW TABLES;                    -- 12 tables
   SELECT COUNT(*) FROM Units;     -- 25
   ```

## B. Show all 10 queries

1. `File > Open SQL Script` and choose **`sql/06_queries.sql`**.
2. Press **Ctrl+Shift+Enter** to run the whole file. Workbench shows one result tab per query
   (Result 1 ... Result 10) at the bottom. Click through the tabs.
3. To explain one query at a time: click anywhere inside it and press **Ctrl+Enter** (runs only that statement).
4. For each query say three things: the tables it uses, the concept (written in the comment above it),
   and what the result means. `docs/QUERIES.md` has a plain explanation of every query.
5. To show the execution plan, type `EXPLAIN` in front of a query and run it.

Command-line version, prints all ten result tables in the terminal:
```
mysql -u root -p -t keynest < sql/06_queries.sql
```

## C. Show the tables and relationships

```sql
USE keynest;
SHOW TABLES;
DESCRIBE Leases;
SELECT TABLE_NAME, COLUMN_NAME, REFERENCED_TABLE_NAME
FROM information_schema.KEY_COLUMN_USAGE
WHERE TABLE_SCHEMA = 'keynest' AND REFERENCED_TABLE_NAME IS NOT NULL;
```
Then show `docs/ER_diagram.png` and point at the 1:1 (thick lines), 1:N and the M:N (Leases) relationships.

## D. Show triggers and stored procedures working

1. Open **`sql/07_demo_script.sql`**. It is split into 9 parts with comments. Select one part with the mouse and press
   **Ctrl+Shift+Enter** to run just the selection, then explain the output before going on.
   (Run `python setup_db.py` before each demo so the data is fresh.)
2. Open **`sql/08_rejection_demo.sql`** and run the statements **one at a time with Ctrl+Enter**.
   Each one is *supposed to fail*; the error message names the trigger that refused it. This proves the rules live
   in the database, not in the web page. (Workbench stops a script at the first error, which is why they are run singly.)
3. `SHOW TRIGGERS;` and `SHOW PROCEDURE STATUS WHERE Db = 'keynest';` list them all.
   To read one: `SHOW CREATE TRIGGER trg_lease_validate;`

## E. The web interface (optional, impressive)

Run `python app.py`, open http://127.0.0.1:5000, go to **Query lab** and click *Run query*. Or go to **Buildings**, click a
vacant window and start a lease; the Database activity drawer shows the SQL, the triggers that fired and the rows that changed.
Pick a **flagged** tenant to show a rejection.

## Suggested order for a 10-minute viva

1. ER diagram (1 min)  2. Tables and keys in Workbench (1 min)  3. The 10 queries (4 min)
4. `07_demo_script.sql`, parts 2 to 6 (3 min)  5. Two rejections from `08_rejection_demo.sql` (1 min)
