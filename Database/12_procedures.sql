-- =====================================================================
-- 12_procedures.sql
-- Orbital Collision & Space Debris Management System
-- Stored procedures used by the Flask app (and callable from the CLI).
-- Run AFTER 01, the data files and 11_triggers.sql.
-- Safe to re-run: each procedure is dropped and recreated (no table data touched).
-- Run 12_procedures_tests.sql afterwards to prove them.
--
-- Owners: Lead = sp_register_event, sp_assess_event | B = sp_log_observation
--         C = sp_complete_mission
-- Project-defined limits used here: observation altitude tolerance 50 km around
-- the object's latest orbit band; assessments only within 720 h of approach.
--
-- CLI examples (OUT values are read back with a user variable):
--   CALL sp_assess_event(4008, '2026-11-12 12:00:00', @id);  SELECT * FROM risk_assessments WHERE assessment_id = @id;
--   CALL sp_register_event(1011, 1010, '2026-12-15 00:00:00', 5, 1, NULL, @id);
--   CALL sp_log_observation(1001, '2026-11-12 10:00:00', 10, 20, 705, 7.5, 'SIM-Station Alpha', @id);
--   CALL sp_complete_mission(5503, '2026-11-12');   -- starts and commits its own transaction
-- =====================================================================

USE orbital_debris_db;

DELIMITER $$

-- ---------------------------------------------------------------------
-- sp_register_event (Lead)
-- Registers a close approach between two objects. The pair is stored in the
-- required order (smaller object_id = primary) so callers never have to sort.
-- p_detected NULL means "now". Returns the new event_id.
-- Triggers still apply (both objects must be In Orbit for an open event).
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_register_event$$
CREATE PROCEDURE sp_register_event(
  IN  p_object_a INT, IN p_object_b INT,
  IN  p_tca DATETIME, IN p_miss DECIMAL(10,3), IN p_vel DECIMAL(8,4),
  IN  p_detected DATETIME,
  OUT p_event_id INT)
BEGIN
  IF p_object_a = p_object_b THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An event needs two different objects';
  END IF;
  INSERT INTO collision_events
    (primary_object_id, secondary_object_id, predicted_tca, miss_distance_km,
     relative_velocity_kmps, detected_at, event_status)
  VALUES
    (LEAST(p_object_a, p_object_b), GREATEST(p_object_a, p_object_b), p_tca, p_miss,
     p_vel, COALESCE(p_detected, NOW()), 'Predicted');
  SET p_event_id = LAST_INSERT_ID();
END$$

-- ---------------------------------------------------------------------
-- sp_assess_event (Lead)
-- Creates a risk assessment from the event's CURRENT miss distance and relative
-- velocity. hours_to_tca is computed from p_assessed_at (NULL = now).
-- MySQL generates the sub-scores, total and level (see risk_assessments).
-- Only open events (Predicted/Monitoring) within 720 h of approach are assessed.
-- Returns the new assessment_id.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_assess_event$$
CREATE PROCEDURE sp_assess_event(
  IN  p_event_id INT, IN p_assessed_at DATETIME,
  OUT p_assessment_id INT)
BEGIN
  DECLARE v_status VARCHAR(20);
  DECLARE v_tca DATETIME;
  DECLARE v_miss DECIMAL(10,3);
  DECLARE v_vel DECIMAL(8,4);
  DECLARE v_hours DECIMAL(8,2);

  SELECT event_status, predicted_tca, miss_distance_km, relative_velocity_kmps
    INTO v_status, v_tca, v_miss, v_vel
  FROM collision_events WHERE event_id = p_event_id;

  IF v_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;
  IF v_status NOT IN ('Predicted', 'Monitoring') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only open events (Predicted or Monitoring) can be assessed';
  END IF;

  SET p_assessed_at = COALESCE(p_assessed_at, NOW());
  IF p_assessed_at > v_tca THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The closest approach is already in the past';
  END IF;

  SET v_hours = ROUND(TIMESTAMPDIFF(SECOND, p_assessed_at, v_tca) / 3600, 2);
  IF v_hours > 720 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'The closest approach is more than 720 hours away; assess later';
  END IF;

  INSERT INTO risk_assessments (event_id, assessed_at, miss_distance_km, relative_velocity_kmps, hours_to_tca)
  VALUES (p_event_id, p_assessed_at, v_miss, v_vel, v_hours);
  SET p_assessment_id = LAST_INSERT_ID();
END$$

-- ---------------------------------------------------------------------
-- sp_log_observation (B)
-- Logs a tracking observation with plausibility checks: the object exists and is
-- In Orbit, and the altitude is within 50 km of the object's latest orbit band
-- (perigee - 50 km to apogee + 50 km) when an orbit is on file.
-- Returns the new observation_id.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_log_observation$$
CREATE PROCEDURE sp_log_observation(
  IN  p_object_id INT, IN p_observed_at DATETIME,
  IN  p_lat DECIMAL(8,5), IN p_lon DECIMAL(8,5),
  IN  p_alt DECIMAL(9,3), IN p_vel DECIMAL(7,4), IN p_sensor VARCHAR(80),
  OUT p_observation_id INT)
BEGIN
  DECLARE v_status VARCHAR(20);
  DECLARE v_perigee DECIMAL(10,3);
  DECLARE v_apogee DECIMAL(10,3);

  SET v_status = (SELECT status FROM space_objects WHERE object_id = p_object_id);
  IF v_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Object not found';
  END IF;
  IF v_status <> 'In Orbit' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Observations can only be logged for objects that are In Orbit';
  END IF;

  SELECT perigee_alt_km, apogee_alt_km INTO v_perigee, v_apogee
  FROM orbital_parameters
  WHERE object_id = p_object_id
  ORDER BY epoch_utc DESC
  LIMIT 1;

  IF v_perigee IS NOT NULL AND (p_alt < v_perigee - 50 OR p_alt > v_apogee + 50) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Altitude is outside the object orbit band (tolerance 50 km)';
  END IF;

  INSERT INTO tracking_observations
    (object_id, observed_at, latitude_deg, longitude_deg, altitude_km, velocity_kmps, sensor_name)
  VALUES (p_object_id, p_observed_at, p_lat, p_lon, p_alt, p_vel, p_sensor);
  SET p_observation_id = LAST_INSERT_ID();
END$$

-- ---------------------------------------------------------------------
-- sp_complete_mission (C)
-- Completes an In Progress mission in ONE transaction: the mission becomes
-- Completed (100%, completion date) and trigger trg_mission_au sets the target
-- to Removed (Deorbited for Controlled Deorbit). Any error rolls everything back.
-- p_completion_date NULL means today. NOTE: START TRANSACTION commits any
-- transaction already open in the calling session, so call it on its own.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_complete_mission$$
CREATE PROCEDURE sp_complete_mission(IN p_mission_id INT, IN p_completion_date DATE)
BEGIN
  DECLARE v_status VARCHAR(20);
  DECLARE v_launch DATE;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  SELECT mission_status, launch_date INTO v_status, v_launch
  FROM removal_missions WHERE mission_id = p_mission_id FOR UPDATE;

  IF v_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Mission not found';
  END IF;
  IF v_status <> 'In Progress' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only In Progress missions can be completed';
  END IF;

  SET p_completion_date = COALESCE(p_completion_date, CURRENT_DATE());
  IF v_launch IS NOT NULL AND p_completion_date < v_launch THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Completion date is before the launch date';
  END IF;

  UPDATE removal_missions
  SET mission_status = 'Completed', progress_percent = 100, completion_date = p_completion_date
  WHERE mission_id = p_mission_id;

  COMMIT;

  SELECT rm.mission_id, rm.mission_name, rm.mission_status, rm.progress_percent,
         rm.completion_date, s.object_code AS target_code, s.status AS target_status
  FROM removal_missions AS rm
  INNER JOIN space_objects AS s ON s.object_id = rm.target_object_id
  WHERE rm.mission_id = p_mission_id;
END$$

DELIMITER ;

-- Quick verification: lists the procedures (expected: 4)
SELECT routine_name AS procedure_name
FROM information_schema.routines
WHERE routine_schema = DATABASE() AND routine_type = 'PROCEDURE'
ORDER BY routine_name;
