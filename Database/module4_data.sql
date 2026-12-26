-- =====================================================================
-- Module_4/module4_data.sql
-- MODULE 4: Collision Avoidance and Debris Removal
-- Tables: avoidance_maneuvers, removal_missions
-- =====================================================================

USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- Avoidance manoeuvres
-- ---------------------------------------------------------------------
INSERT INTO avoidance_maneuvers
  (maneuver_id, event_id, object_id, planned_at, delta_v_mps, fuel_used_kg,
   maneuver_status, outcome, new_miss_distance_km, remarks) VALUES
  (5001, 4012, 1009, '2026-11-03 09:00:00', 0.300, 0.400, 'Failed',    'Unsuccessful', NULL,
         'Thruster valve fault during burn; retry scheduled'),
  (5002, 4012, 1009, '2026-11-04 09:00:00', 0.350, 0.600, 'Executed',  'Successful',   48.000,
         'Retry burn completed; miss distance raised'),
  (5003, 4006, 1010, '2026-11-13 08:00:00', 0.120, 0.000, 'Approved',  'Pending',      NULL,
         'Small phasing burn to separate from SIM-SAT-006'),
  (5004, 4003, 1008, '2026-11-15 12:00:00', 0.080, 0.000, 'Planned',   'Pending',      NULL,
         'CubeSat cold-gas burn, awaiting orbit determination update'),
  (5005, 4014, 1008, '2026-11-17 06:00:00', 0.100, 0.000, 'Approved',  'Pending',      NULL,
         'Avoid fragment SIM-DEB-010'),
  (5006, 4007, 1003, '2026-11-18 10:00:00', 0.200, 0.000, 'Cancelled', 'Pending',      NULL,
         'Operator chose to manoeuvre the other satellite'),
  (5007, 4007, 1013, '2026-11-19 10:00:00', 0.200, 0.000, 'Planned',   'Pending',      NULL,
         'Replacement plan for cancelled manoeuvre 5006'),
  (5008, 4006, 1009, '2026-11-13 09:00:00', 0.150, 0.000, 'Cancelled', 'Pending',      NULL,
         'Replaced by manoeuvre 5003 on SIM-SAT-007')
AS new
ON DUPLICATE KEY UPDATE
  event_id = new.event_id, object_id = new.object_id, planned_at = new.planned_at,
  delta_v_mps = new.delta_v_mps, fuel_used_kg = new.fuel_used_kg,
  maneuver_status = new.maneuver_status, outcome = new.outcome,
  new_miss_distance_km = new.new_miss_distance_km, remarks = new.remarks;

-- ---------------------------------------------------------------------
-- Debris-removal missions
-- ---------------------------------------------------------------------
INSERT INTO removal_missions
  (mission_id, mission_name, target_object_id, operator_id, removal_method,
   launch_date, mission_status, progress_percent, completion_date) VALUES
  (5501, 'Clean Sweep Alpha',        1027, 10, 'Net Capture',         '2026-03-02', 'Completed',   100, '2026-06-18'),
  (5502, 'Stage Sweep Pathfinder',   1005, 10, 'Harpoon',             '2026-01-20', 'Failed',       15, NULL),
  (5503, 'Stage Sweep One',          1005, 10, 'Robotic Arm',         '2026-09-15', 'In Progress',  55, NULL),
  (5504, 'Relay Retrieval',          1004, 10, 'Net Capture',         '2027-03-01', 'Approved',      0, NULL),
  (5505, 'Survey Satellite Drag Sail', 1016, 9, 'Drag Augmentation',  NULL,         'Proposed',      0, NULL),
  (5506, 'Booster Deorbit Attempt',  1018,  6, 'Controlled Deorbit',  '2026-05-10', 'Failed',       30, NULL),
  (5507, 'Link 1 Harpoon Study',     1015,  8, 'Harpoon',             NULL,         'Cancelled',     0, NULL)
AS new
ON DUPLICATE KEY UPDATE
  mission_name = new.mission_name, target_object_id = new.target_object_id,
  operator_id = new.operator_id, removal_method = new.removal_method,
  launch_date = new.launch_date, mission_status = new.mission_status,
  progress_percent = new.progress_percent, completion_date = new.completion_date;

-- ---------------------------------------------------------------------
-- Verification (expected: avoidance_maneuvers 8, removal_missions 7)
-- ---------------------------------------------------------------------
SELECT 'avoidance_maneuvers' AS table_name, COUNT(*) AS row_count FROM avoidance_maneuvers
UNION ALL
SELECT 'removal_missions', COUNT(*) FROM removal_missions;
