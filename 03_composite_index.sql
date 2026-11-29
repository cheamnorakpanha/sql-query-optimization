-- 03_composite_index.sql — Query 3: Fix it with a composite index
SET search_path TO employees;

-- Start clean (in case you ran this before)
DROP INDEX IF EXISTS idx_salary_to_date_amount;

-- ---------- 1. BEFORE ----------
-- Expect: (Parallel) Seq Scan, Filter on amount and to_date,
--         huge "Rows Removed by Filter" (per worker — multiply by loops)
-- Why: no index starts with to_date or amount; the PK starts with employee_id.
EXPLAIN (ANALYZE, BUFFERS)
SELECT employee_id, amount, from_date
FROM salary
WHERE amount > 150000
  AND to_date = DATE '9999-01-01';

-- Save the original result for verification
DROP TABLE IF EXISTS q3_before;
CREATE TEMP TABLE q3_before AS
SELECT employee_id, amount, from_date
FROM salary
WHERE amount > 150000
  AND to_date = DATE '9999-01-01';

-- ---------- 2. FIX ----------
-- Equality column first (to_date), range column last (amount):
-- all to_date = '9999-01-01' entries are adjacent and sorted by amount,
-- so the scan is one small contiguous range.
CREATE INDEX idx_salary_to_date_amount
ON salary (to_date, amount);
ANALYZE salary;

-- ---------- 3. AFTER ----------
-- Expect: Index Scan or Bitmap Index Scan on idx_salary_to_date_amount,
--         Index Cond on both columns, no Filter, < 1 ms
EXPLAIN (ANALYZE, BUFFERS)
SELECT employee_id, amount, from_date
FROM salary
WHERE amount > 150000
  AND to_date = DATE '9999-01-01';

-- Index size (expect ~80 MB)
SELECT pg_size_pretty(pg_relation_size('idx_salary_to_date_amount')) AS index_size;

-- ---------- 4. VERIFY (both must return 0 rows) ----------
(SELECT * FROM q3_before)
EXCEPT ALL
(SELECT employee_id, amount, from_date FROM salary
 WHERE amount > 150000 AND to_date = DATE '9999-01-01');

(SELECT employee_id, amount, from_date FROM salary
 WHERE amount > 150000 AND to_date = DATE '9999-01-01')
EXCEPT ALL
(SELECT * FROM q3_before);

-- ---------- 5. CLEAN UP (so you can repeat the exercise) ----------
DROP INDEX idx_salary_to_date_amount;
