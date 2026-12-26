-- =====================================================================
-- Module_1/module1_data.sql
-- MODULE 1: Space Object and Operator Management
-- Tables: operators, space_objects
-- Run AFTER 01_create_tables.sql and 02_common_sample_data.sql.
--
-- Adds to the common anchors:
--   operators 6-10 (total 10)  |  space_objects 1009-1028 (total 28)
-- Notes for the viva:
--   * Operator 10 owns no objects on purpose (used by the LEFT JOIN query and,
--     later, as a debris-removal mission operator in Module 4).
--   * Debris rows have operator_id NULL (unknown owner); several have a parent
--     object (fragmentation source) used by the SELF JOIN query.
--   * A few objects are Decayed / Deorbited / Removed to test status handling.
--   * All names and codes are fictional (SIM- codes, not real NORAD IDs).
-- Safe to re-run: existing rows with the same ID are updated, not duplicated
-- (row-alias syntax needs MySQL 8.0.19+).
-- =====================================================================

USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- Operators 6-10
-- ---------------------------------------------------------------------
INSERT INTO operators (operator_id, operator_name, operator_type, country, contact_email) VALUES
  (6,  'Kestrel Launch Services',          'Commercial',        'New Zealand', 'hello@kestrel-launch.example'),
  (7,  'Eurasia Earth Observation Group',  'Consortium',        'Germany',     'office@eurasia-eo.example'),
  (8,  'Pacific Telecom Satellites',       'Commercial',        'Japan',       NULL),
  (9,  'Southern Cross Space Authority',   'Government Agency', 'Australia',   'info@southerncross-space.example'),
  (10, 'Orbital Cleanup Initiative',       'Commercial',        'Luxembourg',  'missions@orbital-cleanup.example')
AS new
ON DUPLICATE KEY UPDATE
  operator_name = new.operator_name,
  operator_type = new.operator_type,
  country       = new.country,
  contact_email = new.contact_email;

-- ---------------------------------------------------------------------
-- Space objects, step 1: satellites and rocket bodies (no parent)
-- ---------------------------------------------------------------------
INSERT INTO space_objects
  (object_id, object_code, object_name, object_type, operator_id, parent_object_id, launch_date, mass_kg, status) VALUES
  -- Active satellites
  (1009, 'SIM-SAT-006', 'Eurasia Land Imager A',          'Active Satellite',   7, NULL, '2022-02-10',  950.00, 'In Orbit'),
  (1010, 'SIM-SAT-007', 'Eurasia Land Imager B',          'Active Satellite',   7, NULL, '2022-02-10',  950.00, 'In Orbit'),
  (1011, 'SIM-SAT-008', 'Pacific Telecom Link 3',         'Active Satellite',   8, NULL, '2021-11-30', 3100.00, 'In Orbit'),
  (1012, 'SIM-SAT-009', 'Southern Cross Navigator',       'Active Satellite',   9, NULL, '2019-07-08', 1500.00, 'In Orbit'),
  (1013, 'SIM-SAT-010', 'Aurora Climate Monitor',         'Active Satellite',   1, NULL, '2020-01-25', 1100.00, 'In Orbit'),
  (1014, 'SIM-SAT-011', 'Helios Comms 8',                 'Active Satellite',   2, NULL, '2023-02-09', 2400.00, 'In Orbit'),
  -- Inactive satellites
  (1015, 'SIM-SAT-012', 'Pacific Telecom Link 1 (retired)', 'Inactive Satellite', 8, NULL, '2008-05-17', 2700.00, 'In Orbit'),
  (1016, 'SIM-SAT-013', 'Southern Cross Survey (failed)',   'Inactive Satellite', 9, NULL, '2012-10-03',  900.00, 'In Orbit'),
  (1017, 'SIM-SAT-014', 'Nordic Early Weather (retired)',   'Inactive Satellite', 3, NULL, '2006-03-22',  700.00, 'Deorbited'),
  -- Rocket bodies
  (1018, 'SIM-RB-002',  'Kestrel Booster Stage 1',        'Rocket Body',        6, NULL, '2022-02-10', 1900.00, 'In Orbit'),
  (1019, 'SIM-RB-003',  'Kestrel Booster Stage 2',        'Rocket Body',        6, NULL, '2019-07-08', 1900.00, 'In Orbit'),
  (1020, 'SIM-RB-004',  'Legacy Upper Stage (Meridian)',  'Rocket Body',        4, NULL, '2004-08-12', 1500.00, 'Decayed')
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
-- Space objects, step 2: debris (parents 1004, 1005, 1016, 1018, 1019 exist)
-- ---------------------------------------------------------------------
INSERT INTO space_objects
  (object_id, object_code, object_name, object_type, operator_id, parent_object_id, launch_date, mass_kg, status) VALUES
  (1021, 'SIM-DEB-003', 'Fragment of SIM-RB-001 (A)',     'Debris', NULL, 1005, NULL, 18.00, 'In Orbit'),
  (1022, 'SIM-DEB-004', 'Fragment of SIM-RB-001 (B)',     'Debris', NULL, 1005, NULL,  7.40, 'In Orbit'),
  (1023, 'SIM-DEB-005', 'Fragment of SIM-SAT-004 (B)',    'Debris', NULL, 1004, NULL,  9.80, 'In Orbit'),
  (1024, 'SIM-DEB-006', 'Fragment of SIM-SAT-013 (A)',    'Debris', NULL, 1016, NULL,  5.10, 'In Orbit'),
  (1025, 'SIM-DEB-007', 'Fragment of SIM-RB-002 (A)',     'Debris', NULL, 1018, NULL, 22.00, 'In Orbit'),
  (1026, 'SIM-DEB-008', 'Unattributed fragment C',        'Debris', NULL, NULL, NULL,  1.90, 'Decayed'),
  (1027, 'SIM-DEB-009', 'Captured debris piece',          'Debris', NULL, NULL, NULL, 14.00, 'Removed'),
  (1028, 'SIM-DEB-010', 'Fragment of SIM-RB-003 (A)',     'Debris', NULL, 1019, NULL, 11.30, 'In Orbit')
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
-- Verification (expected: operators 10, space_objects 28)
-- ---------------------------------------------------------------------
SELECT 'operators' AS table_name, COUNT(*) AS row_count FROM operators
UNION ALL
SELECT 'space_objects', COUNT(*) FROM space_objects;
