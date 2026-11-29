-- 01_cast_index.sql — Query 1: Fix the index problem
SET search_path TO employees;

-- ---------- 1. BEFORE ----------
-- Expect: Seq Scan / Parallel Seq Scan, Filter: ((employee_id)::text = '10001'::text)
-- Why: the index stores integers; casting the column to text means every row
--      must be converted before comparing, so the index cannot be used.
EXPLAIN (ANALYZE, BUFFERS)
SELECT *
FROM salary
WHERE employee_id::text = '10001';

-- ---------- 2. AFTER ----------
-- Fix: compare the column with a value of its own type (no function/cast on the column).
-- Expect: Index Scan using the primary key, < 1 ms
EXPLAIN (ANALYZE, BUFFERS)
SELECT *
FROM salary
WHERE employee_id = 10001;

-- ---------- 3. VERIFY (both must return 0 rows) ----------
(SELECT * FROM salary WHERE employee_id::text = '10001')
EXCEPT ALL
(SELECT * FROM salary WHERE employee_id = 10001);

(SELECT * FROM salary WHERE employee_id = 10001)
EXCEPT ALL
(SELECT * FROM salary WHERE employee_id::text = '10001');
