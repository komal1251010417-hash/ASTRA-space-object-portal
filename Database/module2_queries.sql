-- =====================================================================
-- Module_2/module2_queries.sql
-- MODULE 2: Orbital Parameters and Tracking Management
-- Run AFTER module2_data.sql.  Read-only, except Q2.7 (transaction demo that is
-- rolled back, and a demo index that is dropped again).
-- Concepts covered: joins, correlated subqueries, CASE, aggregate functions,
-- GROUP BY/HAVING, SELF JOIN, date-range search, generated columns,
-- transactions, indexes and EXPLAIN.
-- Orbit data is simulated; the regime limits below are project-defined.
-- =====================================================================

USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- Q2.1  Current orbit of every object (correlated subquery on MAX epoch)
-- Purpose: orbit history keeps old epochs; the newest one is the current orbit.
-- ---------------------------------------------------------------------
SELECT s.object_code, s.object_name, op.epoch_utc,
       op.semi_major_axis_km, op.eccentricity, op.inclination_deg,
       op.perigee_alt_km, op.apogee_alt_km, op.orbital_period_min
FROM orbital_parameters AS op
INNER JOIN space_objects AS s ON s.object_id = op.object_id
WHERE op.epoch_utc = (SELECT MAX(x.epoch_utc)
                      FROM orbital_parameters AS x
                      WHERE x.object_id = op.object_id)
ORDER BY op.orbital_period_min, s.object_code;

-- ---------------------------------------------------------------------
-- Q2.2  Orbit regime classification with CASE + aggregate
-- Project-defined limits (altitudes of the CURRENT orbit):
--   LEO: apogee <= 2000 km | GEO: perigee >= 35000 and apogee <= 40000 km
--   MEO: perigee >= 2000 km and apogee < 35000 km | otherwise Elliptical (GTO/HEO)
-- ---------------------------------------------------------------------
SELECT regime, COUNT(*) AS objects, ROUND(AVG(orbital_period_min), 1) AS avg_period_min
FROM (
  SELECT op.orbital_period_min,
         CASE
           WHEN op.apogee_alt_km <= 2000                              THEN 'LEO'
           WHEN op.perigee_alt_km >= 35000 AND op.apogee_alt_km <= 40000 THEN 'GEO'
           WHEN op.perigee_alt_km >= 2000  AND op.apogee_alt_km < 35000  THEN 'MEO'
           ELSE 'Elliptical (GTO/HEO)'
         END AS regime
  FROM orbital_parameters AS op
  WHERE op.epoch_utc = (SELECT MAX(x.epoch_utc) FROM orbital_parameters AS x
                        WHERE x.object_id = op.object_id)
) AS current_orbits
GROUP BY regime
ORDER BY objects DESC;

-- ---------------------------------------------------------------------
-- Q2.3  Aggregates per object from observations (GROUP BY / HAVING)
-- Purpose: tracking summary; only objects observed at least 4 times.
-- ---------------------------------------------------------------------
SELECT s.object_code, s.object_name,
       COUNT(*)                         AS observations,
       MIN(t.altitude_km)               AS min_alt_km,
       ROUND(AVG(t.altitude_km), 1)     AS avg_alt_km,
       MAX(t.altitude_km)               AS max_alt_km,
       ROUND(AVG(t.velocity_kmps), 3)   AS avg_speed_kmps,
       MIN(t.observed_at)               AS first_seen,
       MAX(t.observed_at)               AS last_seen
FROM tracking_observations AS t
INNER JOIN space_objects AS s ON s.object_id = t.object_id
GROUP BY s.object_id, s.object_code, s.object_name
HAVING COUNT(*) >= 4
ORDER BY observations DESC, s.object_code;

-- ---------------------------------------------------------------------
-- Q2.4  Observations in a date range (range search, ORDER BY, LIMIT)
-- Purpose: recent tracking log. Change the dates to move the window.
-- ---------------------------------------------------------------------
SELECT t.observed_at, s.object_code, t.latitude_deg, t.longitude_deg,
       t.altitude_km, t.velocity_kmps, t.sensor_name
FROM tracking_observations AS t
INNER JOIN space_objects AS s ON s.object_id = t.object_id
WHERE t.observed_at BETWEEN '2026-11-05 00:00:00' AND '2026-11-07 23:59:59'
ORDER BY t.observed_at DESC
LIMIT 10;

-- ---------------------------------------------------------------------
-- Q2.5  Objects never observed (LEFT JOIN ... IS NULL)
-- Purpose: coverage gaps. Status shows which gaps are expected (decayed,
-- deorbited, removed) and which are real tracking gaps (status In Orbit).
-- ---------------------------------------------------------------------
SELECT s.object_code, s.object_name, s.object_type, s.status
FROM space_objects AS s
LEFT JOIN tracking_observations AS t ON t.object_id = s.object_id
WHERE t.observation_id IS NULL
ORDER BY (s.status = 'In Orbit') DESC, s.object_code;

-- ---------------------------------------------------------------------
-- Q2.6  SELF JOIN: orbital decay between two epochs
-- Purpose: compare an object's earlier orbit with its later one. A falling
-- semi-major axis means the orbit is shrinking (decay).
-- ---------------------------------------------------------------------
SELECT s.object_code, s.object_type,
       old_o.epoch_utc AS earlier_epoch, new_o.epoch_utc AS later_epoch,
       old_o.semi_major_axis_km AS earlier_a_km, new_o.semi_major_axis_km AS later_a_km,
       ROUND(old_o.semi_major_axis_km - new_o.semi_major_axis_km, 3) AS shrink_km,
       ROUND((old_o.semi_major_axis_km - new_o.semi_major_axis_km)
             / DATEDIFF(new_o.epoch_utc, old_o.epoch_utc), 4)       AS shrink_km_per_day
FROM orbital_parameters AS old_o
INNER JOIN orbital_parameters AS new_o
        ON new_o.object_id = old_o.object_id
       AND new_o.epoch_utc > old_o.epoch_utc
INNER JOIN space_objects AS s ON s.object_id = old_o.object_id
ORDER BY shrink_km_per_day DESC;

-- Consistency check: observations outside the object's current perigee/apogee
-- band (5 km tolerance). Should return 0 rows.
SELECT s.object_code, t.observed_at, t.altitude_km, op.perigee_alt_km, op.apogee_alt_km
FROM tracking_observations AS t
INNER JOIN space_objects AS s ON s.object_id = t.object_id
INNER JOIN orbital_parameters AS op
        ON op.object_id = t.object_id
       AND op.epoch_utc = (SELECT MAX(x.epoch_utc) FROM orbital_parameters AS x
                           WHERE x.object_id = t.object_id)
WHERE t.altitude_km < op.perigee_alt_km - 5
   OR t.altitude_km > op.apogee_alt_km + 5;

-- ---------------------------------------------------------------------
-- Q2.7  Transaction, generated columns, index and EXPLAIN
-- (a) Transaction: remove a suspect reading and edit an orbit, check the
--     generated perigee/apogee recalculate, then ROLLBACK everything.
-- ---------------------------------------------------------------------
START TRANSACTION;

SELECT COUNT(*) AS observations_before FROM tracking_observations;

DELETE FROM tracking_observations WHERE observation_id = 3001;      -- "bad reading"

UPDATE orbital_parameters
SET eccentricity = 0.010000
WHERE object_id = 1001 AND epoch_utc = '2026-11-01 00:00:00';

SELECT (SELECT COUNT(*) FROM tracking_observations) AS observations_inside_transaction,
       perigee_alt_km, apogee_alt_km                                 -- recalculated by MySQL
FROM orbital_parameters
WHERE object_id = 1001 AND epoch_utc = '2026-11-01 00:00:00';

ROLLBACK;

SELECT (SELECT COUNT(*) FROM tracking_observations) AS observations_after_rollback,
       perigee_alt_km, apogee_alt_km                                 -- original values again
FROM orbital_parameters
WHERE object_id = 1001 AND epoch_utc = '2026-11-01 00:00:00';

-- (b) EXPLAIN: history of one object uses the UNIQUE index (object_id, observed_at).
EXPLAIN
SELECT observed_at, altitude_km
FROM tracking_observations
WHERE object_id = 1001
  AND observed_at BETWEEN '2026-11-03 00:00:00' AND '2026-11-09 00:00:00';

-- (c) Demo index: create, inspect with EXPLAIN, drop again (DDL commits at once).
--     On a table this small MySQL may still choose a full scan; the point is
--     possible_keys. On large tables the index would be used.
CREATE INDEX idx_orbit_inclination ON orbital_parameters (inclination_deg);

EXPLAIN
SELECT object_id, inclination_deg
FROM orbital_parameters
WHERE inclination_deg BETWEEN 97 AND 99;

DROP INDEX idx_orbit_inclination ON orbital_parameters;

-- ---------------------------------------------------------------------
-- Q2.8  Constraint demonstration  *** EXPECTED TO FAIL ***
-- Keep this LAST: in the MySQL client a failing statement stops SOURCE.
-- Purpose: an orbit with a perigee below 160 km (a(1-e) < 6531) is rejected.
-- Expected: ERROR 3819 (check constraint 'chk_orbit_perigee' is violated).
-- ---------------------------------------------------------------------
INSERT INTO orbital_parameters (object_id, epoch_utc, semi_major_axis_km, eccentricity, inclination_deg)
VALUES (1001, '2026-11-10 00:00:00', 6500.000, 0.010000, 98.2);
