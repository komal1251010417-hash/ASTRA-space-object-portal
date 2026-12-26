-- =====================================================================
-- Module_4/module4_queries.sql
-- MODULE 4: Collision Avoidance and Debris Removal
-- Run AFTER module4_data.sql.  Read-only, except Q4.6, which runs inside a
-- transaction that is rolled back (the database ends unchanged).
-- Concepts covered: joins, aggregates with conditional counting, NOT EXISTS,
-- NOT IN subqueries, CTEs, GROUP_CONCAT, transactions with SAVEPOINT,
-- integrity checks and CHECK-constraint behaviour.
-- Data is simulated; risk levels come from the project-defined scoring.
-- =====================================================================

USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- Q4.1  Manoeuvres with event and object details (joins)
-- Purpose: the manoeuvre register for operators and reviewers.
-- ---------------------------------------------------------------------
SELECT m.maneuver_id, m.maneuver_status, m.outcome, m.planned_at,
       s.object_code AS manoeuvring_object, o.operator_name,
       m.event_id, e.event_status, e.predicted_tca,
       e.miss_distance_km AS event_miss_km, m.new_miss_distance_km AS new_miss_km,
       m.delta_v_mps, m.fuel_used_kg
FROM avoidance_maneuvers AS m
INNER JOIN collision_events AS e ON e.event_id = m.event_id
INNER JOIN space_objects    AS s ON s.object_id = m.object_id
LEFT  JOIN operators        AS o ON o.operator_id = s.operator_id
ORDER BY m.planned_at;

-- ---------------------------------------------------------------------
-- Q4.2  Manoeuvre success rate by operator (aggregate + conditional counting)
-- Purpose: reliability of avoidance actions. Only attempted manoeuvres
-- (Executed or Failed) count; Planned/Approved/Cancelled are not attempts.
-- ---------------------------------------------------------------------
SELECT o.operator_name,
       COUNT(*)                                           AS total_manoeuvres,
       SUM(m.maneuver_status IN ('Executed', 'Failed'))   AS attempts,
       SUM(m.outcome = 'Successful')                      AS successful,
       ROUND(100 * SUM(m.outcome = 'Successful')
                 / NULLIF(SUM(m.maneuver_status IN ('Executed', 'Failed')), 0), 1) AS success_pct,
       ROUND(SUM(m.fuel_used_kg), 3)                      AS fuel_used_kg
FROM avoidance_maneuvers AS m
INNER JOIN space_objects AS s ON s.object_id = m.object_id
INNER JOIN operators     AS o ON o.operator_id = s.operator_id
GROUP BY o.operator_id, o.operator_name
ORDER BY attempts DESC, o.operator_name;

-- ---------------------------------------------------------------------
-- Q4.3  Critical events with no executed manoeuvre (NOT EXISTS)
-- Purpose: the most important gap report. can_manoeuvre shows whether either
-- object is an active satellite; where it is 0, only debris removal can help.
-- ---------------------------------------------------------------------
WITH latest AS (
  SELECT r.event_id, r.risk_score, r.risk_level
  FROM risk_assessments AS r
  WHERE r.assessed_at = (SELECT MAX(x.assessed_at) FROM risk_assessments AS x
                         WHERE x.event_id = r.event_id)
)
SELECT e.event_id, e.predicted_tca, l.risk_score, l.risk_level, e.event_status,
       EXISTS (SELECT 1 FROM space_objects AS s
               WHERE s.object_id IN (e.primary_object_id, e.secondary_object_id)
                 AND s.object_type = 'Active Satellite') AS can_manoeuvre
FROM collision_events AS e
INNER JOIN latest AS l ON l.event_id = e.event_id
WHERE l.risk_level = 'Critical'
  AND NOT EXISTS (SELECT 1 FROM avoidance_maneuvers AS m
                  WHERE m.event_id = e.event_id AND m.maneuver_status = 'Executed')
ORDER BY l.risk_score DESC;

-- ---------------------------------------------------------------------
-- Q4.4  Mission progress and method performance
-- (a) Mission board, newest progress first.
-- ---------------------------------------------------------------------
SELECT rm.mission_id, rm.mission_name, s.object_code AS target, s.object_type,
       o.operator_name, rm.removal_method, rm.mission_status, rm.progress_percent
FROM removal_missions AS rm
INNER JOIN space_objects AS s ON s.object_id = rm.target_object_id
INNER JOIN operators     AS o ON o.operator_id = rm.operator_id
ORDER BY FIELD(rm.mission_status, 'In Progress', 'Approved', 'Proposed', 'Completed', 'Failed', 'Cancelled'),
         rm.progress_percent DESC;

-- (b) Average progress and outcomes per removal method (GROUP BY).
SELECT removal_method,
       COUNT(*)                            AS missions,
       ROUND(AVG(progress_percent), 1)     AS avg_progress_pct,
       SUM(mission_status = 'Completed')   AS completed,
       SUM(mission_status = 'Failed')      AS failed
FROM removal_missions
GROUP BY removal_method
ORDER BY missions DESC, removal_method;

-- ---------------------------------------------------------------------
-- Q4.5  Objects targeted by more than one mission (GROUP BY / HAVING)
-- ---------------------------------------------------------------------
SELECT s.object_code, s.object_name,
       COUNT(*) AS missions,
       GROUP_CONCAT(rm.mission_name ORDER BY rm.mission_id SEPARATOR ' | ') AS mission_names,
       GROUP_CONCAT(rm.mission_status ORDER BY rm.mission_id SEPARATOR ' | ') AS statuses
FROM removal_missions AS rm
INNER JOIN space_objects AS s ON s.object_id = rm.target_object_id
GROUP BY s.object_id, s.object_code, s.object_name
HAVING COUNT(*) > 1;

-- ---------------------------------------------------------------------
-- Q4.6  Completing a mission: transaction with SAVEPOINT (rolled back)
-- Purpose: finishing a mission changes two tables that must stay consistent.
-- ---------------------------------------------------------------------
START TRANSACTION;

UPDATE removal_missions
SET mission_status = 'Completed', progress_percent = 100, completion_date = '2026-11-12'
WHERE mission_id = 5503;

SAVEPOINT mission_updated;

UPDATE space_objects SET status = 'Removed' WHERE object_id = 1005;

SELECT rm.mission_name, rm.mission_status, rm.progress_percent, rm.completion_date,
       s.object_code, s.status AS target_status
FROM removal_missions AS rm
INNER JOIN space_objects AS s ON s.object_id = rm.target_object_id
WHERE rm.mission_id = 5503;                               -- both tables updated

ROLLBACK TO SAVEPOINT mission_updated;                    -- undoes ONLY the object update

SELECT rm.mission_status, s.status AS target_status
FROM removal_missions AS rm
INNER JOIN space_objects AS s ON s.object_id = rm.target_object_id
WHERE rm.mission_id = 5503;                               -- mission still Completed, object In Orbit

ROLLBACK;                                                 -- undoes everything

SELECT mission_status, progress_percent FROM removal_missions WHERE mission_id = 5503;  -- In Progress, 55

-- ---------------------------------------------------------------------
-- Q4.7  Clean-up gaps: risky objects with no active or completed mission
-- (NOT IN subquery). Active satellites are excluded because they are not
-- removal targets. Objects in several events and still uncovered come first.
-- ---------------------------------------------------------------------
SELECT s.object_code, s.object_name, s.object_type,
       COUNT(DISTINCT e.event_id) AS events_involved
FROM space_objects AS s
INNER JOIN collision_events AS e ON s.object_id IN (e.primary_object_id, e.secondary_object_id)
WHERE s.object_type <> 'Active Satellite'
  AND s.object_id NOT IN (SELECT target_object_id
                          FROM removal_missions
                          WHERE mission_status IN ('Proposed', 'Approved', 'In Progress', 'Completed'))
GROUP BY s.object_id, s.object_code, s.object_name, s.object_type
ORDER BY events_involved DESC, s.object_code;

-- ---------------------------------------------------------------------
-- Q4.8  Business-rule checks (all should return 0 rows)
-- These are the rules the Module 4 triggers will enforce for new data.
-- ---------------------------------------------------------------------
-- Manoeuvring object must be one of the event's two objects.
SELECT m.maneuver_id FROM avoidance_maneuvers AS m
INNER JOIN collision_events AS e ON e.event_id = m.event_id
WHERE m.object_id NOT IN (e.primary_object_id, e.secondary_object_id);

-- Manoeuvring object must be an Active Satellite that is In Orbit.
SELECT m.maneuver_id FROM avoidance_maneuvers AS m
INNER JOIN space_objects AS s ON s.object_id = m.object_id
WHERE s.object_type <> 'Active Satellite' OR s.status <> 'In Orbit';

-- Planned/Approved manoeuvres must belong to open events.
SELECT m.maneuver_id FROM avoidance_maneuvers AS m
INNER JOIN collision_events AS e ON e.event_id = m.event_id
WHERE m.maneuver_status IN ('Planned', 'Approved')
  AND e.event_status NOT IN ('Predicted', 'Monitoring');

-- A manoeuvre must be planned before the closest approach.
SELECT m.maneuver_id FROM avoidance_maneuvers AS m
INNER JOIN collision_events AS e ON e.event_id = m.event_id
WHERE m.planned_at > e.predicted_tca;

-- Removal targets must not be Active Satellites.
SELECT rm.mission_id FROM removal_missions AS rm
INNER JOIN space_objects AS s ON s.object_id = rm.target_object_id
WHERE s.object_type = 'Active Satellite';

-- A Completed mission's target must be Removed or Deorbited.
SELECT rm.mission_id FROM removal_missions AS rm
INNER JOIN space_objects AS s ON s.object_id = rm.target_object_id
WHERE rm.mission_status = 'Completed' AND s.status NOT IN ('Removed', 'Deorbited');

-- ---------------------------------------------------------------------
-- Q4.9  Constraint demonstration  *** EXPECTED TO FAIL ***
-- Keep this LAST: in the MySQL client a failing statement stops SOURCE.
-- Purpose: a mission at 55% progress cannot be marked Completed, even with a
-- completion date supplied.
-- Expected: ERROR 3819 (check constraint 'chk_mission_complete' is violated).
-- ---------------------------------------------------------------------
UPDATE removal_missions
SET mission_status = 'Completed', completion_date = '2026-11-12'
WHERE mission_id = 5503;
