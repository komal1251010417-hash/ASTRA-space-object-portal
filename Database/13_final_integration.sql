-- =====================================================================
-- 13_final_integration.sql
-- Orbital Collision & Space Debris Management System
-- MASTER SCRIPT: builds the complete database in the safe order, then verifies it.
--
-- HOW TO RUN (from the MySQL Command Line Client, started INSIDE the Database folder
-- so the relative SOURCE paths resolve):
--     mysql -u root -p
--     SOURCE 00_reset_database.sql;        -- only for a clean rebuild (DESTRUCTIVE)
--     SOURCE 13_final_integration.sql;
--
-- This script itself never drops anything. If the tables already exist, step 1
-- stops with 'table already exists'; run 00_reset_database.sql first.
-- Requires MySQL 8.0.19+. The module query files (Module_N/moduleN_queries.sql)
-- are demonstrations and are run separately; four of them end with a deliberate error.
-- =====================================================================

-- ---- 1. Schema (shared, created once) --------------------------------
SOURCE 01_create_tables.sql;

-- ---- 2. Data, in dependency order ---------------------------------------
SOURCE 02_common_sample_data.sql;       -- anchor operators and objects
SOURCE Module_1/module1_data.sql;       -- operators, space_objects
SOURCE Module_2/module2_data.sql;       -- orbital_parameters, tracking_observations
SOURCE Module_3/module3_data.sql;       -- collision_events, risk_assessments
SOURCE Module_4/module4_data.sql;       -- avoidance_maneuvers, removal_missions

-- ---- 3. Database objects (after the data, so loading is never blocked) -----
SOURCE 10_views.sql;
SOURCE 11_triggers.sql;
SOURCE 12_procedures.sql;

-- ---- 4. Integration checks ---------------------------------------------------
USE orbital_debris_db;

SELECT check_name, expected, actual, IF(expected = actual, 'PASS', 'FAIL') AS status
FROM (
  SELECT 'rows: operators'              AS check_name, 10 AS expected, (SELECT COUNT(*) FROM operators)              AS actual
  UNION ALL SELECT 'rows: space_objects',          28, (SELECT COUNT(*) FROM space_objects)
  UNION ALL SELECT 'rows: orbital_parameters',     38, (SELECT COUNT(*) FROM orbital_parameters)
  UNION ALL SELECT 'rows: tracking_observations',  72, (SELECT COUNT(*) FROM tracking_observations)
  UNION ALL SELECT 'rows: collision_events',       15, (SELECT COUNT(*) FROM collision_events)
  UNION ALL SELECT 'rows: risk_assessments',       24, (SELECT COUNT(*) FROM risk_assessments)
  UNION ALL SELECT 'rows: avoidance_maneuvers',     8, (SELECT COUNT(*) FROM avoidance_maneuvers)
  UNION ALL SELECT 'rows: removal_missions',        7, (SELECT COUNT(*) FROM removal_missions)
  UNION ALL SELECT 'tables',                        8, (SELECT COUNT(*) FROM information_schema.tables
                                                        WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE')
  UNION ALL SELECT 'views',                         6, (SELECT COUNT(*) FROM information_schema.views
                                                        WHERE table_schema = DATABASE())
  UNION ALL SELECT 'triggers',                     17, (SELECT COUNT(*) FROM information_schema.triggers
                                                        WHERE trigger_schema = DATABASE())
  UNION ALL SELECT 'stored procedures',             4, (SELECT COUNT(*) FROM information_schema.routines
                                                        WHERE routine_schema = DATABASE() AND routine_type = 'PROCEDURE')
  UNION ALL SELECT 'foreign keys',                 11, (SELECT COUNT(*) FROM information_schema.referential_constraints
                                                        WHERE constraint_schema = DATABASE())
  UNION ALL SELECT 'assessments with wrong hours_to_tca', 0,
         (SELECT COUNT(*) FROM risk_assessments r JOIN collision_events e ON e.event_id = r.event_id
          WHERE ABS(r.hours_to_tca - TIMESTAMPDIFF(SECOND, r.assessed_at, e.predicted_tca) / 3600) > 0.01)
  UNION ALL SELECT 'manoeuvres by non-active or non-event objects', 0,
         (SELECT COUNT(*) FROM avoidance_maneuvers m
          JOIN collision_events e ON e.event_id = m.event_id
          JOIN space_objects s ON s.object_id = m.object_id
          WHERE s.object_type <> 'Active Satellite' OR m.object_id NOT IN (e.primary_object_id, e.secondary_object_id))
  UNION ALL SELECT 'completed missions whose target is still In Orbit', 0,
         (SELECT COUNT(*) FROM removal_missions rm JOIN space_objects s ON s.object_id = rm.target_object_id
          WHERE rm.mission_status = 'Completed' AND s.status NOT IN ('Removed', 'Deorbited'))
) AS checks;

-- ---- 5. Rule tests (each rolls back or cleans up after itself) ----------------
SOURCE 11_triggers_tests.sql;
SOURCE 12_procedures_tests.sql;

-- ---- 6. Dashboard snapshot ---------------------------------------------------------
USE orbital_debris_db;
SELECT * FROM v_dashboard_kpis;
