-- 00_setup.sql
-- Run once after restoring the dump (and SET search_path every new session).

SET search_path TO employees;
ANALYZE;

-- Expected: department 9, department_manager 24, department_employee 331,603,
--           employee 300,024, title 443,308, salary 2,844,047
SELECT 'department' AS table_name, COUNT(*) AS row_count FROM department
UNION ALL SELECT 'department_manager',  COUNT(*) FROM department_manager
UNION ALL SELECT 'department_employee', COUNT(*) FROM department_employee
UNION ALL SELECT 'employee',            COUNT(*) FROM employee
UNION ALL SELECT 'title',               COUNT(*) FROM title
UNION ALL SELECT 'salary',              COUNT(*) FROM salary;

-- Existing indexes on salary (primary key is (employee_id, from_date))
SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'salary';
