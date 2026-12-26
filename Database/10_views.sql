-- =====================================================================
-- 10_views.sql
-- Orbital Collision & Space Debris Management System
-- Reporting views used by the Flask pages and the dashboard.
-- Run AFTER 01_create_tables.sql (views can be created before or after data).
-- Safe to re-run: CREATE OR REPLACE VIEW never touches table data.
--
-- Owners:  A = Module 1 | B = Module 2 | Lead = Module 3 + dashboard | C = Module 4
-- All risk values come from the project-defined scoring (not a standard).
-- =====================================================================

USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- v_object_overview  (Owner: A)
-- Every object with its operator (or 'Unknown owner') and fragmentation parent.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_object_overview AS
SELECT s.object_id, s.object_code, s.object_name, s.object_type, s.status,
       COALESCE(o.operator_name, 'Unknown owner') AS operator_name,
       o.country,
       p.object_code AS parent_code,
       s.launch_date, s.mass_kg
FROM space_objects AS s
LEFT JOIN operators     AS o ON o.operator_id = s.operator_id
LEFT JOIN space_objects AS p ON p.object_id   = s.parent_object_id;

-- ---------------------------------------------------------------------
-- v_latest_orbit  (Owner: B)
-- The newest orbit row per object, with a project-defined orbit regime:
--   LEO: apogee <= 2000 km | GEO: perigee >= 35000 and apogee <= 40000 km
--   MEO: perigee >= 2000 and apogee < 35000 km | otherwise Elliptical (GTO/HEO)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_latest_orbit AS
SELECT s.object_id, s.object_code, s.object_name, s.object_type, s.status,
       op.epoch_utc, op.semi_major_axis_km, op.eccentricity, op.inclination_deg,
       op.perigee_alt_km, op.apogee_alt_km, op.orbital_period_min,
       CASE
         WHEN op.apogee_alt_km <= 2000                                  THEN 'LEO'
         WHEN op.perigee_alt_km >= 35000 AND op.apogee_alt_km <= 40000  THEN 'GEO'
         WHEN op.perigee_alt_km >= 2000  AND op.apogee_alt_km < 35000   THEN 'MEO'
         ELSE 'Elliptical (GTO/HEO)'
       END AS orbit_regime
FROM orbital_parameters AS op
INNER JOIN space_objects AS s ON s.object_id = op.object_id
WHERE op.epoch_utc = (SELECT MAX(x.epoch_utc)
                      FROM orbital_parameters AS x
                      WHERE x.object_id = op.object_id);

-- ---------------------------------------------------------------------
-- v_event_risk_latest  (Owner: Lead)
-- Every event with both object codes and its newest assessment.
-- Events never assessed still appear, with NULL risk columns.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_event_risk_latest AS
SELECT e.event_id, e.predicted_tca, e.event_status,
       p.object_code AS primary_code,   p.object_type AS primary_type,
       s.object_code AS secondary_code, s.object_type AS secondary_type,
       e.miss_distance_km, e.relative_velocity_kmps,
       r.assessed_at, r.hours_to_tca, r.risk_score, r.risk_level
FROM collision_events AS e
INNER JOIN space_objects AS p ON p.object_id = e.primary_object_id
INNER JOIN space_objects AS s ON s.object_id = e.secondary_object_id
LEFT  JOIN risk_assessments AS r
       ON r.event_id = e.event_id
      AND r.assessed_at = (SELECT MAX(x.assessed_at)
                           FROM risk_assessments AS x
                           WHERE x.event_id = e.event_id);

-- ---------------------------------------------------------------------
-- v_operator_risk_summary  (Owner: Lead)
-- Per operator (all operators listed): objects owned and the number of DISTINCT
-- open events (Predicted/Monitoring) involving them, split by latest risk level.
-- An event involving two of the operator's objects counts once here.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_operator_risk_summary AS
WITH involved AS (
  SELECT event_id, primary_object_id   AS object_id FROM collision_events
  UNION ALL
  SELECT event_id, secondary_object_id AS object_id FROM collision_events
)
SELECT o.operator_id, o.operator_name, o.country,
       COUNT(DISTINCT s.object_id) AS objects_owned,
       COUNT(DISTINCT CASE WHEN v.event_status IN ('Predicted','Monitoring')
                           THEN v.event_id END) AS open_events,
       COUNT(DISTINCT CASE WHEN v.event_status IN ('Predicted','Monitoring')
                            AND v.risk_level = 'Critical' THEN v.event_id END) AS critical_open_events,
       COUNT(DISTINCT CASE WHEN v.event_status IN ('Predicted','Monitoring')
                            AND v.risk_level = 'High' THEN v.event_id END) AS high_open_events
FROM operators AS o
LEFT JOIN space_objects AS s ON s.operator_id = o.operator_id
LEFT JOIN involved      AS i ON i.object_id   = s.object_id
LEFT JOIN v_event_risk_latest AS v ON v.event_id = i.event_id
GROUP BY o.operator_id, o.operator_name, o.country;

-- ---------------------------------------------------------------------
-- v_mission_progress  (Owner: C)
-- Removal missions with target, operator and method.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_mission_progress AS
SELECT rm.mission_id, rm.mission_name,
       s.object_code AS target_code, s.object_name AS target_name,
       s.object_type AS target_type, s.status AS target_status,
       o.operator_name, rm.removal_method, rm.mission_status,
       rm.progress_percent, rm.launch_date, rm.completion_date
FROM removal_missions AS rm
INNER JOIN space_objects AS s ON s.object_id   = rm.target_object_id
INNER JOIN operators     AS o ON o.operator_id = rm.operator_id;

-- ---------------------------------------------------------------------
-- v_dashboard_kpis  (Owner: Lead)
-- One row of headline numbers for the Flask dashboard cards.
-- 'Open' events are Predicted or Monitoring.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_dashboard_kpis AS
SELECT
  (SELECT COUNT(*) FROM space_objects)                                         AS total_objects,
  (SELECT COUNT(*) FROM space_objects WHERE status = 'In Orbit')               AS objects_in_orbit,
  (SELECT COUNT(*) FROM space_objects
     WHERE object_type = 'Active Satellite' AND status = 'In Orbit')           AS active_satellites,
  (SELECT COUNT(*) FROM space_objects
     WHERE object_type = 'Debris' AND status = 'In Orbit')                     AS debris_in_orbit,
  (SELECT COUNT(*) FROM collision_events
     WHERE event_status IN ('Predicted','Monitoring'))                         AS open_events,
  (SELECT COUNT(*) FROM v_event_risk_latest
     WHERE event_status IN ('Predicted','Monitoring') AND risk_level = 'Critical') AS critical_open_events,
  (SELECT COUNT(*) FROM v_event_risk_latest
     WHERE event_status IN ('Predicted','Monitoring') AND risk_level = 'High')     AS high_open_events,
  (SELECT COUNT(*) FROM v_event_risk_latest
     WHERE event_status IN ('Predicted','Monitoring') AND risk_level IS NULL)      AS unassessed_open_events,
  (SELECT COUNT(*) FROM avoidance_maneuvers
     WHERE maneuver_status IN ('Planned','Approved'))                          AS pending_maneuvers,
  (SELECT COUNT(*) FROM removal_missions WHERE mission_status = 'In Progress') AS missions_in_progress,
  (SELECT COUNT(*) FROM removal_missions WHERE mission_status = 'Completed')   AS missions_completed;

-- Quick verification: lists the six views
SELECT table_name AS view_name
FROM information_schema.views
WHERE table_schema = DATABASE()
ORDER BY table_name;
