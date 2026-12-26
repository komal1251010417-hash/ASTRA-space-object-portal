-- =====================================================================
-- Module_1/module1_queries.sql
-- MODULE 1: Space Object and Operator Management
-- Run AFTER module1_data.sql.  Read-only except Q1.1, which works inside a
-- transaction that is rolled back, so the database ends unchanged.
-- Concepts covered: DML, INNER/LEFT/RIGHT/SELF JOIN, GROUP BY/HAVING,
-- aggregate functions, subqueries, constraints and foreign keys.
-- =====================================================================

USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- Q1.1  DML: INSERT, UPDATE, DELETE (inside a rolled-back transaction)
-- Purpose: register a new operator and object, correct a record, remove it.
-- ---------------------------------------------------------------------
START TRANSACTION;

INSERT INTO operators (operator_id, operator_name, operator_type, country)
VALUES (90, 'Demo Operator', 'Commercial', 'India');

INSERT INTO space_objects (object_id, object_code, object_name, object_type, operator_id, launch_date, mass_kg)
VALUES (1990, 'SIM-DEMO-001', 'Demo Satellite', 'Active Satellite', 90, '2025-01-15', 120.00);

UPDATE space_objects
SET mass_kg = 125.50, status = 'In Orbit'
WHERE object_id = 1990;

SELECT object_id, object_code, object_name, mass_kg, status
FROM space_objects WHERE object_id = 1990;               -- shows the corrected row

DELETE FROM space_objects WHERE object_id = 1990;        -- child first (foreign key)
DELETE FROM operators     WHERE operator_id = 90;

ROLLBACK;                                                -- nothing above is kept

-- ---------------------------------------------------------------------
-- Q1.2  INNER JOIN
-- Purpose: object register with the owning operator (objects with a known owner).
-- ---------------------------------------------------------------------
SELECT s.object_code, s.object_name, s.object_type, s.status,
       o.operator_name, o.country
FROM space_objects AS s
INNER JOIN operators AS o ON o.operator_id = s.operator_id
ORDER BY o.operator_name, s.object_code;

-- ---------------------------------------------------------------------
-- Q1.3  LEFT JOIN and RIGHT JOIN
-- (a) Operators and how many objects each owns, including operators with none.
-- ---------------------------------------------------------------------
SELECT o.operator_id, o.operator_name,
       COUNT(s.object_id) AS objects_owned          -- counts matched rows only, so 0 for none
FROM operators AS o
LEFT JOIN space_objects AS s ON s.operator_id = o.operator_id
GROUP BY o.operator_id, o.operator_name
ORDER BY objects_owned DESC, o.operator_name;

-- (b) Operators that own nothing (anti-join with LEFT JOIN ... IS NULL).
SELECT o.operator_id, o.operator_name
FROM operators AS o
LEFT JOIN space_objects AS s ON s.operator_id = o.operator_id
WHERE s.object_id IS NULL;

-- (c) RIGHT JOIN: every object, with the operator name where one is known.
--     Unknown-owner objects (mostly debris) appear with NULL operator.
SELECT s.object_code, s.object_type, o.operator_name
FROM operators AS o
RIGHT JOIN space_objects AS s ON s.operator_id = o.operator_id
WHERE o.operator_id IS NULL
ORDER BY s.object_code;

-- ---------------------------------------------------------------------
-- Q1.4  GROUP BY / HAVING with aggregate functions
-- Purpose: how many objects of each type each country is responsible for,
--          showing only combinations with at least 2 objects.
-- ---------------------------------------------------------------------
SELECT COALESCE(o.country, 'Unknown owner') AS country,
       s.object_type,
       COUNT(*)                AS object_count,
       ROUND(SUM(s.mass_kg), 1) AS total_mass_kg,
       ROUND(AVG(s.mass_kg), 1) AS avg_mass_kg
FROM space_objects AS s
LEFT JOIN operators AS o ON o.operator_id = s.operator_id
GROUP BY COALESCE(o.country, 'Unknown owner'), s.object_type
HAVING COUNT(*) >= 2
ORDER BY object_count DESC, country, s.object_type;

-- ---------------------------------------------------------------------
-- Q1.5  SELF JOIN
-- Purpose: trace each fragment back to the object it broke off from.
-- ---------------------------------------------------------------------
SELECT child.object_code  AS fragment_code,
       child.object_name  AS fragment_name,
       parent.object_code AS parent_code,
       parent.object_name AS parent_name,
       parent.object_type AS parent_type
FROM space_objects AS child
INNER JOIN space_objects AS parent ON parent.object_id = child.parent_object_id
ORDER BY parent.object_code, child.object_code;

-- Which parent objects produced the most fragments?
SELECT parent.object_code, parent.object_name,
       COUNT(child.object_id) AS fragments
FROM space_objects AS parent
INNER JOIN space_objects AS child ON child.parent_object_id = parent.object_id
GROUP BY parent.object_id, parent.object_code, parent.object_name
ORDER BY fragments DESC, parent.object_code;

-- ---------------------------------------------------------------------
-- Q1.6  Subquery
-- Purpose: operators that own more objects than the average owning operator.
-- (The inner query averages over operators that own at least one object.)
-- ---------------------------------------------------------------------
SELECT o.operator_name, COUNT(*) AS objects_owned
FROM operators AS o
INNER JOIN space_objects AS s ON s.operator_id = o.operator_id
GROUP BY o.operator_id, o.operator_name
HAVING COUNT(*) > (
        SELECT AVG(per_operator.cnt)
        FROM (SELECT COUNT(*) AS cnt
              FROM space_objects
              WHERE operator_id IS NOT NULL
              GROUP BY operator_id) AS per_operator
      )
ORDER BY objects_owned DESC;

-- ---------------------------------------------------------------------
-- Q1.7  Integrity checks (all should return 0 rows / count 0)
-- ---------------------------------------------------------------------
-- Active satellites must have an operator and a launch date.
SELECT object_code FROM space_objects
WHERE object_type = 'Active Satellite' AND (operator_id IS NULL OR launch_date IS NULL);

-- No object may be its own parent.
SELECT object_code FROM space_objects WHERE parent_object_id = object_id;

-- Debris should not have a launch date or an operator in this data set.
SELECT object_code FROM space_objects
WHERE object_type = 'Debris' AND (launch_date IS NOT NULL OR operator_id IS NOT NULL);

-- ---------------------------------------------------------------------
-- Q1.8  Constraint demonstration  *** EXPECTED TO FAIL ***
-- Keep this LAST: in the MySQL client a failing statement stops SOURCE.
-- Purpose: show ON DELETE RESTRICT protecting an operator that owns objects.
-- Expected: ERROR 1451 (cannot delete or update a parent row).
-- ---------------------------------------------------------------------
DELETE FROM operators WHERE operator_id = 1;
