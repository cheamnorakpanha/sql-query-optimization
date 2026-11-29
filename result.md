# Results — SQL Query Tuning (Employees, PostgreSQL)

**Environment:** PostgreSQL 19.0 (Windows x64), localhost · default `work_mem` = 4 MB
**Run:** 2026-11-30 · `00_setup.sql` once, then `01`–`03` three times each. The times below are **warm (3rd run)** `EXPLAIN (ANALYZE, BUFFERS)` execution times.
**Plans:** full output is in `results/q*_*.txt`.

## Setup check (`00_setup.sql`)

| Table | Rows | Expected |
|---|---:|:---:|
| department | 9 | ✅ |
| department_manager | 24 | ✅ |
| department_employee | 331,603 | ✅ |
| employee | 300,024 | ✅ |
| title | 443,308 | ✅ |
| salary | 2,844,047 | ✅ |

Only one index exists on `salary`: the primary key `idx_16991_primary (employee_id, from_date)`.

## Summary

| Query | Problem | Fix | Before | After | Speedup | Same result? |
|---|---|---|---:|---:|---:|:---:|
| 1 | Cast on indexed column → Parallel Seq Scan | Compare as integer, no cast | 112.09 ms | 0.038 ms | **~2,950×** | ✅ 0 / 0 |
| 2a | Correlated SubPlan, 2,844,047 loops | JOIN + GROUP BY | 4,535 ms | 1,820 ms | **2.5×** | ✅ 0 / 0 |
| 2b | 〃 | ROW_NUMBER() | 4,535 ms | 1,204 ms | **3.8×** | ✅ 0 / 0 |
| 3 | No index on filter columns → Parallel Seq Scan | Index `(to_date, amount)` | 70.04 ms | 0.115 ms | **~610×** | ✅ 0 / 0 |

"0 / 0" means both `EXCEPT ALL` directions returned 0 rows, in all three runs. The verify step in the script only covers 2a, so I checked 2b separately with the same two queries, and it also returned 0 / 0.

### Times across all runs (ms)

| Plan | Run 1 | Run 2 | Run 3 |
|---|---:|---:|---:|
| Q1 before | 96.2 | 141.5 | 112.1 |
| Q1 after | 0.284 | 0.037 | 0.038 |
| Q2 before | 5,285.9 | 4,917.8 | 4,535.2 |
| Q2a after (JOIN) | 2,053.5 | 1,963.5 | 1,819.7 |
| Q2b after (ROW_NUMBER) | 1,182.1 | 1,249.4 | 1,204.1 |
| Q3 before | 142.5 | 141.2 | 70.0 |
| Q3 after | 1.126 | 0.110 | 0.115 |

---

## Query 1 — Cast on an indexed column

```sql
SELECT * FROM salary WHERE employee_id::text = '10001';
```

| | Before | After (`WHERE employee_id = 10001`) |
|---|---|---|
| Plan | Gather → Parallel Seq Scan (3 processes) | Index Scan using `idx_16991_primary` |
| Condition | `Filter: ((employee_id)::text = '10001'::text)` | `Index Cond: (employee_id = 10001)` |
| Rows removed by filter | 948,010 per process (×3 ≈ 2.84 M) | — |
| Buffers | 18,115 (hit 1,693 + read 16,422) | 7 |
| Time | 112.09 ms | 0.038 ms |

**Why:** The index stores `employee_id` as an integer. Once the column is cast to text, every row has to be converted before it can be compared, so the index can't be used. Comparing the column with a value of its own type lets PostgreSQL go straight to the 17 matching rows.

## Query 2 — Correlated subquery

```sql
SELECT s.employee_id, s.amount, s.from_date
FROM salary s
WHERE s.from_date = (SELECT MAX(s2.from_date) FROM salary s2
                     WHERE s2.employee_id = s.employee_id);
```

| | Before | 2a: JOIN + GROUP BY | 2b: ROW_NUMBER |
|---|---|---|---|
| Plan | Seq Scan + **SubPlan** (Index Only Scan Backward) | GroupAggregate (index-ordered) + Hash Join | Index Scan → Incremental Sort → WindowAgg (Run Condition `rn <= 1`) |
| Subquery executions | **2,844,047** (once per row) | 0 — MAX computed once per employee (300,024 groups) | 0 |
| Buffers | 8.55 M shared hits | 29,015 + **temp 14,619 read / written** | 29,020 |
| Rows returned | 300,024 | 300,024 | 300,024 |
| Time | 4,535 ms | 1,820 ms | 1,204 ms |

**Why:** The subquery depends on `s.employee_id`, so it runs again for every one of the 2.84 M salary rows and works out the same MAX about 9.5 times per employee. Each run is cheap (about 1 µs, using a backward index lookup), but 8.5 M buffer reads add up. Both rewrites compute the latest salary once per employee.

**Notes:**
- **The script's target of ≥ 5× was not reached** (2.5× and 3.8×). The "before" query took 4.5 s here, not the 8.7 s in the reference. PostgreSQL 19 turns the MAX into a one-row index lookup, which makes the slow version faster to begin with.
- **2a spills to disk.** `Hash … Batches: 32` and `temp written=13,438` show the 2.84 M-row hash didn't fit in the default 4 MB `work_mem`. Running the commented-out `SET work_mem = '256MB';` in `02_correlated_subquery.sql` should remove the spill and close some of the gap (I didn't measure this).
- **2b is the faster rewrite.** It reads the table once in primary-key order, so it never needs a hash table or a full sort. It is only safe because `(employee_id, from_date)` is the primary key, which means there can't be ties.

## Query 3 — Composite index

```sql
SELECT employee_id, amount, from_date FROM salary
WHERE amount > 150000 AND to_date = DATE '9999-01-01';
```

| | Before | After (`CREATE INDEX … ON salary (to_date, amount)`) |
|---|---|---|
| Plan | Gather → Parallel Seq Scan | Bitmap Index Scan on `idx_salary_to_date_amount` → Bitmap Heap Scan |
| Condition | `Filter` on both columns | `Index Cond` on both columns, no Filter |
| Rows removed by filter | 948,011 per process (×3 ≈ 2.84 M) | — |
| Buffers | 18,115 | 21 |
| Rows returned | 15 | 15 |
| Time | 70.04 ms | 0.115 ms |
| Index size | — | **80 MB** |

**Why:** The only existing index starts with `employee_id`, so it's no help for this filter. With the new index, the equality column (`to_date`) comes first and the range column (`amount`) comes last. All `to_date = '9999-01-01'` entries sit next to each other, sorted by amount, so the scan reads one small continuous range.

**Trade-off:** The index costs 80 MB and slows down writes to `salary` slightly. The script drops it at the end, so the database is back to its original state.

---

## What I learned

- **Q1:** Applying a cast or function to an indexed column stops the index from being used. Change the value you compare against, not the column. Here that made the query about 3,000× faster without any new index.
- **Q2:** A correlated subquery runs once for every row of the outer query. Turning it into a set-based query (a JOIN on a pre-aggregated table, or a window function) removes millions of repeated lookups. `EXPLAIN` also shows a second problem: watch for `Batches > 1` and `temp` buffers, which mean memory ran out and the query spilled to disk.
- **Q3:** In a composite index, put equality columns first and range columns last. That turns a scan of 2.8 M rows into reading about 21 buffers, at the cost of 80 MB of disk.
