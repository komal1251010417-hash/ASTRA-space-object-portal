-- =====================================================================
-- 02_common_sample_data.sql
-- Orbital Collision & Space Debris Management System
-- Owner: Lead developer.  Run AFTER 01_create_tables.sql.
--
-- Shared ANCHOR rows only: 5 operators and 8 space objects. Every module
-- can test on its own with these; module data files add the bulk data.
-- All names, codes and values are FICTIONAL / simulated (SIM- codes, not
-- real NORAD IDs). No real satellite or operator data is claimed.
--
-- ID blocks (explicit IDs so members never collide; see blueprint 14):
--   operators 1-99 | space_objects 1000-1999 | orbital_parameters 2000-2999
--   tracking_observations 3000-3999 | collision_events 4000-4499
--   risk_assessments 4500-4999 | avoidance_maneuvers 5000-5499
--   removal_missions 5500-5999
--   THIS file uses: operators 1-5, space_objects 1001-1008.
--   Module 1 may add operators 6-99 and space_objects 1009-1999.
--
-- Safe to re-run: every INSERT updates the existing row with the same ID
-- instead of duplicating it (row-alias syntax needs MySQL 8.0.19+).
-- =====================================================================

USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- Operators (1-5)
-- ---------------------------------------------------------------------
INSERT INTO operators (operator_id, operator_name, operator_type, country, contact_email) VALUES
  (1, 'Aurora Space Agency',        'Government Agency', 'India',          'contact@aurora-space.example'),
  (2, 'Helios Orbital Systems',     'Commercial',        'United States',  'ops@helios-orbital.example'),
  (3, 'Nordic Orbital Consortium',  'Consortium',        'Norway',         'info@nordic-orbital.example'),
  (4, 'Meridian Space Command',     'Military',          'United Kingdom', NULL),
  (5, 'Campus CubeSat Lab',         'Academic',          'India',          'satlab@campus-cubesat.example')
AS new
ON DUPLICATE KEY UPDATE
  operator_name = new.operator_name,
  operator_type = new.operator_type,
  country       = new.country,
  contact_email = new.contact_email;

-- ---------------------------------------------------------------------
-- Space objects, step 1: objects with no fragmentation parent (1001-1005, 1008)
-- Type mix gives every module a valid target:
--   Active Satellite  -> can manoeuvre   (1001, 1002, 1003, 1008)
--   Inactive/Rocket   -> removal targets (1004, 1005)
-- ---------------------------------------------------------------------
INSERT INTO space_objects
  (object_id, object_code, object_name, object_type, operator_id, parent_object_id, launch_date, mass_kg, status) VALUES
  (1001, 'SIM-SAT-001', 'Aurora Earth Observer 1',          'Active Satellite',   1, NULL, '2021-03-14', 1200.00, 'In Orbit'),
  (1002, 'SIM-SAT-002', 'Helios Comms 7',                   'Active Satellite',   2, NULL, '2022-06-02', 2400.00, 'In Orbit'),
  (1003, 'SIM-SAT-003', 'Nordic Weather Sentinel',          'Active Satellite',   3, NULL, '2020-09-21',  850.00, 'In Orbit'),
  (1004, 'SIM-SAT-004', 'Meridian Relay (retired)',         'Inactive Satellite', 4, NULL, '2009-11-05', 1800.00, 'In Orbit'),
  (1005, 'SIM-RB-001',  'Helios Launcher Upper Stage',      'Rocket Body',        2, NULL, '2022-06-02', 2100.00, 'In Orbit'),
  (1008, 'SIM-SAT-005', 'Campus CubeSat Pathfinder',        'Active Satellite',   5, NULL, '2023-04-18',    4.50, 'In Orbit')
AS new
ON DUPLICATE KEY UPDATE
  object_code      = new.object_code,
  object_name      = new.object_name,
  object_type      = new.object_type,
  operator_id      = new.operator_id,
  parent_object_id = new.parent_object_id,
  launch_date      = new.launch_date,
  mass_kg          = new.mass_kg,
  status           = new.status;

-- ---------------------------------------------------------------------
-- Space objects, step 2: debris (parent must already exist)
--   1006: fragment of retired satellite 1004 (known parent, unknown owner)
--   1007: debris of unknown origin (no parent, no operator)
-- ---------------------------------------------------------------------
INSERT INTO space_objects
  (object_id, object_code, object_name, object_type, operator_id, parent_object_id, launch_date, mass_kg, status) VALUES
  (1006, 'SIM-DEB-001', 'Fragment of SIM-SAT-004 (A)',  'Debris', NULL, 1004, NULL, 12.50, 'In Orbit'),
  (1007, 'SIM-DEB-002', 'Unattributed fragment B',      'Debris', NULL, NULL, NULL,  3.20, 'In Orbit')
AS new
ON DUPLICATE KEY UPDATE
  object_code      = new.object_code,
  object_name      = new.object_name,
  object_type      = new.object_type,
  operator_id      = new.operator_id,
  parent_object_id = new.parent_object_id,
  launch_date      = new.launch_date,
  mass_kg          = new.mass_kg,
  status           = new.status;

-- ---------------------------------------------------------------------
-- Quick verification (expected: 5 operators, 8 objects)
-- ---------------------------------------------------------------------
SELECT 'operators' AS table_name, COUNT(*) AS row_count FROM operators
UNION ALL
SELECT 'space_objects', COUNT(*) FROM space_objects;
