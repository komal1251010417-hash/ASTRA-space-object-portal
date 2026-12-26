-- =====================================================================
-- Module_3/module3_queries.sql
-- MODULE 3: Collision Events and Risk Assessment
-- Run AFTER module3_data.sql.  Read-only, except Q3.7 and Q3.9 which run
-- inside transactions that are rolled back (the database ends unchanged).
-- Concepts covered: self-referencing joins with aliases, CTEs, subqueries,
-- GROUP BY/HAVING, RIGHT JOIN, UPDATE in a transaction, generated columns,
-- boundary testing and integrity checks.
-- Risk scores are project-defined (see 01_create_tables.sql), not standards.
-- 'Now' is fixed so results are repeatable. For live use replace @now with NOW().
-- =====================================================================

USE orbital_debris_db;
SET @now = '2026-11-12 12:00:00';

-- ---------------------------------------------------------------------
-- Q3.1  Events with BOTH object names (two joins to the same table)
-- Purpose: readable event register. space_objects and operators are joined
-- twice, once per side of the pair, so each needs its own alias.
-- ---------------------------------------------------------------------
SELECT e.event_id, e.predicted_tca, e.event_status,
       p.object_code  AS primary_code,   p.object_type  AS primary_type,   po.operator_name AS primary_operator,
       s.object_code  AS secondary_code, s.object_type  AS secondary_type, so.operator_name AS secondary_operator,
       e.miss_distance_km, e.relative_velocity_kmps
FROM collision_events AS e
INNER JOIN space_objects AS p  ON p.object_id = e.primary_object_id
INNER JOIN space_objects AS s  ON s.object_id = e.secondary_object_id
LEFT  JOIN operators     AS po ON po.operator_id = p.operator_id
LEFT  JOIN operators     AS so ON so.operator_id = s.operator_id
ORDER BY e.predicted_tca;

-- ---------------------------------------------------------------------
-- Q3.2  Open events in the next 7 days (date arithmetic)
-- ---------------------------------------------------------------------
SELECT e.event_id, e.predicted_tca,
       ROUND(TIMESTAMPDIFF(MINUTE, @now, e.predicted_tca) / 60, 1) AS hours_from_now,
       e.miss_distance_km, e.relative_velocity_kmps, e.event_status
FROM collision_events AS e
WHERE e.predicted_tca BETWEEN @now AND DATE_ADD(@now, INTERVAL 7 DAY)
  AND e.event_status IN ('Predicted', 'Monitoring')
ORDER BY e.predicted_tca;

-- ---------------------------------------------------------------------
-- Q3.3  Latest assessment per event, High and Critical only (subquery)
-- Purpose: the action list. An event may be assessed many times; the newest
-- assessment is the current risk.
-- ---------------------------------------------------------------------
SELECT r.event_id, r.assessed_at, r.risk_score, r.risk_level,
       r.distance_score, r.velocity_score, r.time_score
FROM risk_assessments AS r
WHERE r.assessed_at = (SELECT MAX(x.assessed_at)
                       FROM risk_assessments AS x
                       WHERE x.event_id = r.event_id)
  AND r.risk_level IN ('High', 'Critical')
ORDER BY r.risk_score DESC;

-- ---------------------------------------------------------------------
-- Q3.4  Events per risk level (CTE + GROUP BY), all four levels shown
-- ---------------------------------------------------------------------
WITH latest AS (
  SELECT r.event_id, r.risk_level
  FROM risk_assessments AS r
  WHERE r.assessed_at = (SELECT MAX(x.assessed_at) FROM risk_assessments AS x
                         WHERE x.event_id = r.event_id)
)
SELECT levels.risk_level, COUNT(latest.event_id) AS events
FROM (SELECT 'Critical' AS risk_level, 1 AS sort_order UNION ALL SELECT 'High', 2
      UNION ALL SELECT 'Medium', 3 UNION ALL SELECT 'Low', 4) AS levels
LEFT JOIN latest ON latest.risk_level = levels.risk_level
GROUP BY levels.risk_level, levels.sort_order
ORDER BY levels.sort_order;

-- ---------------------------------------------------------------------
-- Q3.5  Operators with the most High/Critical exposure (multi-table join + HAVING)
-- Purpose: which operators own objects in several dangerous open events.
-- Each event involves two objects, so both sides are listed first (UNION ALL).
-- ---------------------------------------------------------------------
WITH latest AS (
  SELECT r.event_id, r.risk_level
  FROM risk_assessments AS r
  WHERE r.assessed_at = (SELECT MAX(x.assessed_at) FROM risk_assessments AS x
                         WHERE x.event_id = r.event_id)
),
involved AS (
  SELECT event_id, primary_object_id   AS object_id FROM collision_events
  UNION ALL
  SELECT event_id, secondary_object_id AS object_id FROM collision_events
)
SELECT o.operator_name, COUNT(*) AS dangerous_event_involvements
FROM involved AS i
INNER JOIN latest         AS l ON l.event_id = i.event_id AND l.risk_level IN ('High', 'Critical')
INNER JOIN collision_events AS e ON e.event_id = i.event_id
                                AND e.event_status IN ('Predicted', 'Monitoring')
INNER JOIN space_objects  AS s ON s.object_id = i.object_id
INNER JOIN operators      AS o ON o.operator_id = s.operator_id
GROUP BY o.operator_id, o.operator_name
HAVING COUNT(*) >= 2
ORDER BY dangerous_event_involvements DESC, o.operator_name;

-- ---------------------------------------------------------------------
-- Q3.6  RIGHT JOIN: events that have never been assessed
-- ---------------------------------------------------------------------
SELECT e.event_id, e.predicted_tca, e.miss_distance_km, e.relative_velocity_kmps
FROM risk_assessments AS r
RIGHT JOIN collision_events AS e ON e.event_id = r.event_id
WHERE r.assessment_id IS NULL;

-- ---------------------------------------------------------------------
-- Q3.7  UPDATE in a transaction: close events whose approach time has passed
-- Demonstrated as if the date were 2026-11-14, then rolled back.
-- ---------------------------------------------------------------------
START TRANSACTION;

UPDATE collision_events
SET event_status = 'Passed'
WHERE predicted_tca < '2026-11-14 00:00:00'
  AND event_status IN ('Predicted', 'Monitoring');

SELECT event_id, predicted_tca, event_status
FROM collision_events
WHERE predicted_tca < '2026-11-14 00:00:00'
ORDER BY predicted_tca;                                  -- 4001, 4006, 4015 now Passed

ROLLBACK;

SELECT event_status, COUNT(*) AS events                  -- original statuses restored
FROM collision_events GROUP BY event_status ORDER BY events DESC;

-- ---------------------------------------------------------------------
-- Q3.8  Risk trend per event: first vs latest assessment
-- Purpose: show whether risk is rising or falling after reassessment.
-- ---------------------------------------------------------------------
SELECT e.event_id,
       first_a.risk_score AS first_score,  first_a.risk_level AS first_level,
       last_a.risk_score  AS latest_score, last_a.risk_level  AS latest_level,
       ROUND(last_a.risk_score - first_a.risk_score, 2) AS change_in_score
FROM collision_events AS e
INNER JOIN risk_assessments AS first_a
        ON first_a.event_id = e.event_id
       AND first_a.assessed_at = (SELECT MIN(x.assessed_at) FROM risk_assessments AS x
                                  WHERE x.event_id = e.event_id)
INNER JOIN risk_assessments AS last_a
        ON last_a.event_id = e.event_id
       AND last_a.assessed_at = (SELECT MAX(x.assessed_at) FROM risk_assessments AS x
                                 WHERE x.event_id = e.event_id)
WHERE first_a.assessment_id <> last_a.assessment_id      -- at least two assessments
ORDER BY change_in_score DESC;

-- ---------------------------------------------------------------------
-- Q3.9  Boundary tests for the scoring formula (rolled back)
-- Purpose: prove the limits and level thresholds behave as documented.
-- Inputs are chosen so totals land exactly on 25, 50 and 75 (or just below 25).
-- ---------------------------------------------------------------------
START TRANSACTION;

INSERT INTO risk_assessments (event_id, assessed_at, miss_distance_km, relative_velocity_kmps, hours_to_tca) VALUES
  (4001, '2026-11-12 09:00:00', 50,  1.00,  168),   -- all factors at "no concern"      -> 0.00   Low
  (4001, '2026-11-12 09:01:00', 50, 13.99,  168),   -- just below the Medium threshold  -> 24.98  Low
  (4001, '2026-11-12 09:02:00', 50, 14.00,  168),   -- exactly Medium                   -> 25.00  Medium
  (4001, '2026-11-12 09:03:00',  1,  1.00,  168),   -- exactly High                     -> 50.00  High
  (4001, '2026-11-12 09:04:00',  1, 14.00,  168),   -- exactly Critical                 -> 75.00  Critical
  (4001, '2026-11-12 09:05:00',  1, 14.00,    6);   -- all factors at maximum           -> 100.00 Critical

SELECT assessed_at, miss_distance_km, relative_velocity_kmps, hours_to_tca,
       distance_score, velocity_score, time_score, risk_score, risk_level
FROM risk_assessments
WHERE event_id = 4001 AND assessed_at >= '2026-11-12 09:00:00'
ORDER BY assessed_at;

ROLLBACK;

SELECT COUNT(*) AS assessments_after_rollback FROM risk_assessments;   -- 24 again

-- ---------------------------------------------------------------------
-- Q3.10  Integrity checks (all should return 0 rows)
-- ---------------------------------------------------------------------
-- hours_to_tca must equal the time between assessment and approach (tolerance 0.01 h)
SELECT r.assessment_id, r.hours_to_tca,
       ROUND(TIMESTAMPDIFF(SECOND, r.assessed_at, e.predicted_tca) / 3600, 2) AS expected_hours
FROM risk_assessments AS r
INNER JOIN collision_events AS e ON e.event_id = r.event_id
WHERE ABS(r.hours_to_tca - TIMESTAMPDIFF(SECOND, r.assessed_at, e.predicted_tca) / 3600) > 0.01;

-- No assessment may be dated after the closest approach.
SELECT r.assessment_id
FROM risk_assessments AS r
INNER JOIN collision_events AS e ON e.event_id = r.event_id
WHERE r.assessed_at > e.predicted_tca;

-- Open events (Predicted/Monitoring) must not have a past approach time.
SELECT event_id, predicted_tca FROM collision_events
WHERE event_status IN ('Predicted', 'Monitoring') AND predicted_tca < @now;

-- ---------------------------------------------------------------------
-- Q3.11  Constraint demonstration  *** EXPECTED TO FAIL ***
-- Keep this LAST: in the MySQL client a failing statement stops SOURCE.
-- Purpose: the pair-order rule rejects a reversed pair (larger ID as primary).
-- Expected: ERROR 3819 (check constraint 'chk_event_pair' is violated).
-- ---------------------------------------------------------------------
INSERT INTO collision_events
  (primary_object_id, secondary_object_id, predicted_tca, miss_distance_km, relative_velocity_kmps, detected_at)
VALUES (1010, 1009, '2026-12-01 00:00:00', 5.0, 1.0, '2026-11-12 00:00:00');
