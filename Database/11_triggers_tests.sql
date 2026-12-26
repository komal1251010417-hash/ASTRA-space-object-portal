-- =====================================================================
-- 11_triggers_tests.sql
-- Proves every business rule in 11_triggers.sql with a PASS/FAIL table.
-- Run AFTER all data files, 10_views.sql and 11_triggers.sql:
--     SOURCE 11_triggers_tests.sql;
-- Everything the tests change is rolled back at the end. Test rows use IDs
-- 1991+, 4991+, 5991+ which are outside the sample-data ranges.
-- 'Error' tests expect the statement to be REJECTED with a message fragment;
-- 'Ok' tests expect it to succeed; 'Value' tests check a side effect.
-- =====================================================================

USE orbital_debris_db;

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_expect_error$$
CREATE PROCEDURE sp_expect_error(IN p_name VARCHAR(100), IN p_sql TEXT, IN p_frag VARCHAR(100))
BEGIN
  DECLARE v_msg TEXT DEFAULT NULL;
  DECLARE v_n INT DEFAULT 0;
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
      GET DIAGNOSTICS v_n = NUMBER;                          -- the error is the LAST condition
      GET DIAGNOSTICS CONDITION v_n v_msg = MESSAGE_TEXT;
    END;
  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;
  INSERT INTO trigger_test_results (test_name, expected, actual, result)
  VALUES (p_name, CONCAT('error containing: ', p_frag), COALESCE(LEFT(v_msg, 100), '(no error)'),
          IF(v_msg LIKE CONCAT('%', p_frag, '%'), 'PASS', 'FAIL'));
END$$

DROP PROCEDURE IF EXISTS sp_expect_ok$$
CREATE PROCEDURE sp_expect_ok(IN p_name VARCHAR(100), IN p_sql TEXT)
BEGIN
  DECLARE v_msg TEXT DEFAULT NULL;
  DECLARE v_n INT DEFAULT 0;
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
      GET DIAGNOSTICS v_n = NUMBER;                          -- the error is the LAST condition
      GET DIAGNOSTICS CONDITION v_n v_msg = MESSAGE_TEXT;
    END;
  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;
  INSERT INTO trigger_test_results (test_name, expected, actual, result)
  VALUES (p_name, 'statement succeeds', COALESCE(LEFT(v_msg, 100), 'succeeded'),
          IF(v_msg IS NULL, 'PASS', 'FAIL'));
END$$

DROP PROCEDURE IF EXISTS sp_expect_value$$
CREATE PROCEDURE sp_expect_value(IN p_name VARCHAR(100), IN p_sql TEXT, IN p_expected VARCHAR(50))
BEGIN
  DECLARE v_msg TEXT DEFAULT NULL;
  DECLARE v_n INT DEFAULT 0;
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
      GET DIAGNOSTICS v_n = NUMBER;                          -- the error is the LAST condition
      GET DIAGNOSTICS CONDITION v_n v_msg = MESSAGE_TEXT;
    END;
  SET @t_val = NULL;
  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;
  INSERT INTO trigger_test_results (test_name, expected, actual, result)
  VALUES (p_name, CONCAT('value = ', p_expected), COALESCE(@t_val, COALESCE(LEFT(v_msg, 100), 'NULL')),
          IF(@t_val = p_expected, 'PASS', 'FAIL'));
END$$

DELIMITER ;

DROP TEMPORARY TABLE IF EXISTS trigger_test_results;
CREATE TEMPORARY TABLE trigger_test_results (
  test_no   INT AUTO_INCREMENT PRIMARY KEY,
  test_name VARCHAR(100),
  expected  VARCHAR(140),
  actual    VARCHAR(120),
  result    VARCHAR(4)
);

START TRANSACTION;

-- ---- Module 1: space_objects ------------------------------------------------
CALL sp_expect_error('M1 active satellite without operator',
  'INSERT INTO space_objects (object_id,object_code,object_name,object_type,operator_id,launch_date) VALUES (1991,"T-1","x","Active Satellite",NULL,"2024-01-01")',
  'must have an operator');
CALL sp_expect_error('M1 active satellite without launch date',
  'INSERT INTO space_objects (object_id,object_code,object_name,object_type,operator_id,launch_date) VALUES (1991,"T-1","x","Active Satellite",1,NULL)',
  'must have a launch date');
CALL sp_expect_error('M1 object as its own parent (update)',
  'UPDATE space_objects SET parent_object_id = 1006 WHERE object_id = 1006',
  'own parent');
CALL sp_expect_error('M1 active satellite set to Removed',
  'UPDATE space_objects SET status = "Removed" WHERE object_id = 1001',
  'cannot have status Removed');
CALL sp_expect_ok('M1 valid debris insert',
  'INSERT INTO space_objects (object_id,object_code,object_name,object_type) VALUES (1992,"T-2","tmp debris","Debris")');

-- ---- Module 2: orbits and observations -----------------------------------------
CALL sp_expect_error('M2 orbit epoch before launch',
  'INSERT INTO orbital_parameters (object_id,epoch_utc,semi_major_axis_km,eccentricity,inclination_deg) VALUES (1008,"2020-01-01 00:00:00",6891,0.0008,97.5)',
  'before the object launch date');
CALL sp_expect_ok('M2 valid orbit insert',
  'INSERT INTO orbital_parameters (object_id,epoch_utc,semi_major_axis_km,eccentricity,inclination_deg) VALUES (1008,"2026-11-10 00:00:00",6891,0.0008,97.5)');
CALL sp_expect_error('M2 observation before launch',
  'INSERT INTO tracking_observations (object_id,observed_at,latitude_deg,longitude_deg,altitude_km,velocity_kmps,sensor_name) VALUES (1008,"2020-01-01 00:00:00",10,10,520,7.6,"SIM-Station Alpha")',
  'Observation time');
CALL sp_expect_ok('M2 valid observation insert',
  'INSERT INTO tracking_observations (object_id,observed_at,latitude_deg,longitude_deg,altitude_km,velocity_kmps,sensor_name) VALUES (1008,"2026-11-12 10:00:00",10,10,520,7.6,"SIM-Station Alpha")');

-- ---- Module 3: events and assessments ------------------------------------------
CALL sp_expect_error('M3 open event with a Decayed object',
  'INSERT INTO collision_events (event_id,primary_object_id,secondary_object_id,predicted_tca,miss_distance_km,relative_velocity_kmps,detected_at) VALUES (4991,1004,1020,"2026-12-10 00:00:00",5,1,"2026-11-12 00:00:00")',
  'both objects to be In Orbit');
CALL sp_expect_error('M3 reopen a Passed event',
  'UPDATE collision_events SET event_status = "Predicted" WHERE event_id = 4011',
  'cannot be reopened');
CALL sp_expect_ok('M3 valid event insert',
  'INSERT INTO collision_events (event_id,primary_object_id,secondary_object_id,predicted_tca,miss_distance_km,relative_velocity_kmps,detected_at) VALUES (4992,1010,1011,"2026-12-10 00:00:00",5,1,"2026-11-12 00:00:00")');
CALL sp_expect_error('M3 assessment after closest approach',
  'INSERT INTO risk_assessments (event_id,assessed_at,miss_distance_km,relative_velocity_kmps,hours_to_tca) VALUES (4011,"2026-11-09 00:00:00",9.5,0.6,0)',
  'after the closest approach');
CALL sp_expect_error('M3 assessment with wrong hours_to_tca',
  'INSERT INTO risk_assessments (event_id,assessed_at,miss_distance_km,relative_velocity_kmps,hours_to_tca) VALUES (4001,"2026-11-12 10:00:00",0.9,10.4,5)',
  'does not match');
CALL sp_expect_ok('M3 valid assessment (28.5 h before approach)',
  'INSERT INTO risk_assessments (event_id,assessed_at,miss_distance_km,relative_velocity_kmps,hours_to_tca) VALUES (4001,"2026-11-12 10:00:00",0.9,10.4,28.5)');

-- ---- Module 4: manoeuvres -------------------------------------------------------
CALL sp_expect_error('M4 manoeuvring object not in event',
  'INSERT INTO avoidance_maneuvers (maneuver_id,event_id,object_id,planned_at,delta_v_mps) VALUES (5991,4006,1013,"2026-11-13 08:00:00",0.1)',
  'not part of this event');
CALL sp_expect_error('M4 rocket body cannot manoeuvre',
  'INSERT INTO avoidance_maneuvers (maneuver_id,event_id,object_id,planned_at,delta_v_mps) VALUES (5992,4001,1005,"2026-11-13 08:00:00",0.1)',
  'Only active satellites');
CALL sp_expect_error('M4 manoeuvre planned after closest approach',
  'INSERT INTO avoidance_maneuvers (maneuver_id,event_id,object_id,planned_at,delta_v_mps) VALUES (5993,4006,1009,"2026-11-14 00:00:00",0.1)',
  'before the closest approach');
CALL sp_expect_error('M4 planned manoeuvre on a closed event',
  'INSERT INTO avoidance_maneuvers (maneuver_id,event_id,object_id,planned_at,delta_v_mps) VALUES (5994,4012,1009,"2026-11-04 12:00:00",0.1)',
  'need an open event');
CALL sp_expect_ok('M4 valid planned manoeuvre',
  'INSERT INTO avoidance_maneuvers (maneuver_id,event_id,object_id,planned_at,delta_v_mps) VALUES (5995,4003,1008,"2026-11-15 13:00:00",0.08)');
CALL sp_expect_ok('M4 executed + successful manoeuvre',
  'INSERT INTO avoidance_maneuvers (maneuver_id,event_id,object_id,planned_at,delta_v_mps,fuel_used_kg,maneuver_status,outcome,new_miss_distance_km) VALUES (5996,4006,1010,"2026-11-12 14:00:00",0.12,0.2,"Executed","Successful",20)');
CALL sp_expect_value('M4 event 4006 became Mitigated',
  'SELECT event_status INTO @t_val FROM collision_events WHERE event_id = 4006', 'Mitigated');

-- ---- Module 4: removal missions -----------------------------------------------------
CALL sp_expect_error('M4 active satellite as removal target',
  'INSERT INTO removal_missions (mission_id,mission_name,target_object_id,operator_id,removal_method) VALUES (5991,"T-M1",1001,10,"Net Capture")',
  'cannot be removal targets');
CALL sp_expect_error('M4 open mission on a Decayed target',
  'INSERT INTO removal_missions (mission_id,mission_name,target_object_id,operator_id,removal_method) VALUES (5992,"T-M2",1020,10,"Net Capture")',
  'target that is In Orbit');
CALL sp_expect_error('M4 change status of a Completed mission',
  'UPDATE removal_missions SET mission_status = "Proposed", progress_percent = 0 WHERE mission_id = 5501',
  'cannot change status');
CALL sp_expect_error('M4 progress decreases',
  'UPDATE removal_missions SET progress_percent = 40 WHERE mission_id = 5503',
  'progress cannot decrease');
CALL sp_expect_ok('M4 complete mission 5503',
  'UPDATE removal_missions SET mission_status = "Completed", progress_percent = 100, completion_date = "2026-11-12" WHERE mission_id = 5503');
CALL sp_expect_value('M4 target 1005 became Removed',
  'SELECT status INTO @t_val FROM space_objects WHERE object_id = 1005', 'Removed');
CALL sp_expect_ok('M4 insert Controlled Deorbit mission',
  'INSERT INTO removal_missions (mission_id,mission_name,target_object_id,operator_id,removal_method,launch_date,mission_status,progress_percent) VALUES (5993,"T-M3",1007,10,"Controlled Deorbit","2026-11-01","In Progress",50)');
CALL sp_expect_ok('M4 complete Controlled Deorbit mission',
  'UPDATE removal_missions SET mission_status = "Completed", progress_percent = 100, completion_date = "2026-11-12" WHERE mission_id = 5993');
CALL sp_expect_value('M4 target 1007 became Deorbited',
  'SELECT status INTO @t_val FROM space_objects WHERE object_id = 1007', 'Deorbited');

-- ---- Results ---------------------------------------------------------------------------
SELECT test_no, test_name, result, actual FROM trigger_test_results ORDER BY test_no;
SELECT SUM(result = 'PASS') AS passed, SUM(result = 'FAIL') AS failed, COUNT(*) AS total
FROM trigger_test_results;

ROLLBACK;                                   -- every test change is undone

DROP PROCEDURE IF EXISTS sp_expect_error;
DROP PROCEDURE IF EXISTS sp_expect_ok;
DROP PROCEDURE IF EXISTS sp_expect_value;
DROP TEMPORARY TABLE IF EXISTS trigger_test_results;
