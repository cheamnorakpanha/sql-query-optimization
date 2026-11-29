# SQL Query Tuning Practice — Employees (PostgreSQL)

Measure, fix and verify three slow queries without changing their results.

- **Dataset:** Employees sample database from [Neon Sample Databases](https://github.com/neondatabase/postgres-sample-dbs)
- **Size:** ~3.9 million rows, 334 MB installed (keep ~1 GB free disk)
- **License of the dataset:** CC BY-SA 3.0 — the dump is **not** stored in this repo; download it yourself (see Setup).
- **Tool:** DataGrip (any PostgreSQL client works: DBeaver, pgAdmin, psql)

## Repo layout

| File | What it does |
|---|---|
| `00_setup.sql` | Set schema, ANALYZE, check row counts |
| `01_cast_index.sql` | Query 1 — cast on an indexed column |
| `02_correlated_subquery.sql` | Query 2 — correlated subquery → JOIN / ROW_NUMBER |
| `03_composite_index.sql` | Query 3 — composite index `(to_date, amount)` |
| `results/` | Paste your `EXPLAIN ANALYZE` output here (`q1_before.txt`, `q1_after.txt`, …) |

## Setup

1. Download `employees.sql.gz` from the Neon repo into `data/` (ignored by Git).
2. Create the database: `CREATE DATABASE employees;`
3. Restore:
   ```bash
   pg_restore -U postgres -h localhost -d employees -Fc data/employees.sql.gz --no-owner --no-privileges
   ```
   (Or in DataGrip: right-click the `employees` database → **Import/Export → Restore with 'pg_restore'**.)
4. Run `00_setup.sql` and confirm the row counts.

## Method (for each query)

1. `EXPLAIN ANALYZE` the original query.
2. Find the slow node in the plan.
3. Rewrite the query or add an index.
4. `EXPLAIN ANALYZE` again and compare times.
5. Verify: `original EXCEPT ALL new` and `new EXCEPT ALL original` both return 0 rows.

## Results

Run each EXPLAIN ANALYZE 2–3 times and record the warm (last) time.

| Query | Problem | Fix | Before | After | Speedup |
|---|---|---|---|---|---|
| 1 | Cast on indexed column → Seq Scan | Compare as integer, no cast | ___ ms | ___ ms | ___× |
| 2 | Correlated SubPlan, ~2.84M loops | JOIN + GROUP BY / ROW_NUMBER | ___ s | ___ s | ___× |
| 3 | No index on filter columns → Seq Scan | Index `(to_date, amount)` | ___ ms | ___ ms | ___× |

Reference: Q1 ~210 ms → <1 ms · Q2 ~8.7 s → ~1.8 s · Q3 ~170 ms → <1 ms (index ≈ 80 MB).

## What I learned

- Q1: _…_
- Q2: _…_
- Q3: _…_
