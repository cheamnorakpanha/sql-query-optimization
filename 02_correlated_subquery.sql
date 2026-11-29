-- 02_correlated_subquery.sql — Query 2: Fix the correlated subquery
SET search_path TO employees;

-- Optional: avoid sorts/hashes spilling to disk (look for "external merge Disk"
-- or "Batches: N" > 1 in the plan)
-- SET work_mem = '256MB';

-- ---------- 1. BEFORE ----------
-- Expect: SubPlan 1 with loops ≈ 2,844,047 (once per outer row), ~8.7 s
-- Why: the subquery depends on s.employee_id, so it re-runs for every row,
--      recomputing the same MAX for each of an employee's salary rows.
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.employee_id, s.amount, s.from_date
FROM salary s
WHERE s.from_date = (
    SELECT MAX(s2.from_date)
    FROM salary s2
    WHERE s2.employee_id = s.employee_id
);

-- ---------- 2a. AFTER — JOIN + GROUP BY ----------
-- Compute MAX once per employee (~300k groups), then join back.
-- Expect: no SubPlan; HashAggregate/GroupAggregate + Hash/Merge Join
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.employee_id, s.amount, s.from_date
FROM salary s
JOIN (
    SELECT employee_id, MAX(from_date) AS max_from_date
    FROM salary
    GROUP BY employee_id
) m ON m.employee_id = s.employee_id
   AND m.max_from_date = s.from_date;

-- ---------- 2b. AFTER — ROW_NUMBER ----------
-- Safe here because (employee_id, from_date) is the primary key → no ties.
-- (If ties were possible, use RANK() to match the original semantics.)
EXPLAIN (ANALYZE, BUFFERS)
SELECT employee_id, amount, from_date
FROM (
    SELECT employee_id, amount, from_date,
           ROW_NUMBER() OVER (PARTITION BY employee_id
                              ORDER BY from_date DESC) AS rn
    FROM salary
) x
WHERE rn = 1;

-- Speedup = before time / after time  (target: >= 5x)

-- ---------- 3. VERIFY (both must return 0 rows) ----------
-- Uses version 2a; swap in 2b if that is the one you keep.
(SELECT s.employee_id, s.amount, s.from_date
 FROM salary s
 WHERE s.from_date = (SELECT MAX(s2.from_date) FROM salary s2
                      WHERE s2.employee_id = s.employee_id))
EXCEPT ALL
(SELECT s.employee_id, s.amount, s.from_date
 FROM salary s
 JOIN (SELECT employee_id, MAX(from_date) AS max_from_date
       FROM salary GROUP BY employee_id) m
   ON m.employee_id = s.employee_id AND m.max_from_date = s.from_date);

(SELECT s.employee_id, s.amount, s.from_date
 FROM salary s
 JOIN (SELECT employee_id, MAX(from_date) AS max_from_date
       FROM salary GROUP BY employee_id) m
   ON m.employee_id = s.employee_id AND m.max_from_date = s.from_date)
EXCEPT ALL
(SELECT s.employee_id, s.amount, s.from_date
 FROM salary s
 WHERE s.from_date = (SELECT MAX(s2.from_date) FROM salary s2
                      WHERE s2.employee_id = s.employee_id));
