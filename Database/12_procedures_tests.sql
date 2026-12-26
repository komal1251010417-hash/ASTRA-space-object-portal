-- =====================================================================
-- 12_procedures_tests.sql
-- Proves the four stored procedures with PASS/FAIL tables.
-- Run AFTER the data files, 10, 11 and 12:   SOURCE 12_procedures_tests.sql;
-- Part 1 runs inside a transaction that is rolled back.
-- Part 2 tests sp_complete_mission, which commits by design, so it uses its own
-- throw-away object 1992 and mission 5993 and deletes them afterwards.
-- The database ends exactly as it started (apart from skipped AUTO_INCREMENT numbers).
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
      GET DIAGNOSTICS v_n = NUMBER;
      GET DIAGNOSTICS CONDITION v_n v_msg = MESSAGE_TEXT;
    END;
  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;
  INSERT INTO proc_test_results (test_name, expected, actual, result)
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
      GET DIAGNOSTICS v_n = NUMBER;
      GET DIAGNOSTICS CONDITION v_n v_msg = MESSAGE_TEXT;
    END;
  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;
  INSERT INTO proc_test_results (test_name, expected, actual, result)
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
      GET DIAGNOSTICS v_n = NUMBER;
      GET DIAGNOSTICS CONDITION v_n v_msg = MESSAGE_TEXT;
    END;
  SET @t_val = NULL;
  SET @t_sql = p_sql;
  PREPARE t_stmt FROM @t_sql;
  EXECUTE t_stmt;
  DEALLOCATE PREPARE t_stmt;
  INSERT INTO proc_test_results (test_name, expected, actual, result)
  VALUES (p_name, CONCAT('value = ', p_expected), COALESCE(@t_val, COALESCE(LEFT(v_msg, 100), 'NULL')),
          IF(@t_val = p_expected, 'PASS', 'FAIL'));
END$$

DELIMITER ;

-- =====================================================================
-- PART 1: sp_register_event, sp_assess_event, sp_log_observation (rolled back)
-- =====================================================================
DROP TEMPORARY TABLE IF EXISTS proc_test_results;
CREATE TEMPORARY TABLE proc_test_results (
  test_no INT AUTO_INCREMENT PRIMARY KEY, test_name VARCHAR(100),
  expected VARCHAR(140), actual VARCHAR(120), result VARCHAR(4));

START TRANSACTION;

-- sp_register_event
CALL sp_expect_ok('REG register event (objects given in reverse order)',
  'CALL sp_register_event(1011, 1010, "2026-12-15 00:00:00", 5, 1, "2026-11-12 00:00:00", @new_event)');
CALL sp_expect_value('REG smaller object id stored as primary',
  'SELECT primary_object_id INTO @t_val FROM collision_events WHERE event_id = @new_event', '1010');
CALL sp_expect_error('REG same object twice',
  'CALL sp_register_event(1010, 1010, "2026-12-16 00:00:00", 5, 1, NULL, @x)', 'two different objects');
CALL sp_expect_error('REG pair with a Decayed object',
  'CALL sp_register_event(1004, 1020, "2026-12-17 00:00:00", 5, 1, "2026-11-12 00:00:00", @x)', 'In Orbit');

-- sp_assess_event
CALL sp_expect_ok('ASM assess unassessed event 4008',
  'CALL sp_assess_event(4008, "2026-11-12 12:00:00", @new_assessment)');
CALL sp_expect_value('ASM event 4008 level is Medium (score 36.73)',
  'SELECT risk_level INTO @t_val FROM risk_assessments WHERE assessment_id = @new_assessment', 'Medium');
CALL sp_expect_value('ASM hours_to_tca computed as 276',
  'SELECT hours_to_tca INTO @t_val FROM risk_assessments WHERE assessment_id = @new_assessment', '276.00');
CALL sp_expect_error('ASM unknown event',
  'CALL sp_assess_event(9999, "2026-11-12 12:00:00", @x)', 'Event not found');
CALL sp_expect_error('ASM closed (Passed) event',
  'CALL sp_assess_event(4011, "2026-11-07 12:00:00", @x)', 'Only open events');
CALL sp_expect_error('ASM approach already in the past',
  'CALL sp_assess_event(4001, "2026-11-14 00:00:00", @x)', 'already in the past');
CALL sp_expect_error('ASM approach more than 720 h away',
  'CALL sp_assess_event(4009, "2026-10-01 00:00:00", @x)', 'more than 720 hours');

-- sp_log_observation
CALL sp_expect_ok('OBS log valid observation',
  'CALL sp_log_observation(1001, "2026-11-12 10:00:00", 10, 20, 705, 7.5, "SIM-Station Alpha", @new_obs)');
CALL sp_expect_error('OBS object not In Orbit',
  'CALL sp_log_observation(1020, "2026-11-12 10:00:00", 10, 20, 300, 7.5, "SIM-Station Alpha", @x)', 'In Orbit');
CALL sp_expect_error('OBS altitude outside orbit band',
  'CALL sp_log_observation(1001, "2026-11-12 11:00:00", 10, 20, 2000, 7.5, "SIM-Station Alpha", @x)', 'outside the object orbit band');
CALL sp_expect_error('OBS unknown object',
  'CALL sp_log_observation(9999, "2026-11-12 10:00:00", 10, 20, 705, 7.5, "SIM-Station Alpha", @x)', 'Object not found');

SELECT test_no, test_name, result, actual FROM proc_test_results ORDER BY test_no;
SELECT SUM(result = 'PASS') AS part1_passed, SUM(result = 'FAIL') AS part1_failed, COUNT(*) AS part1_total
FROM proc_test_results;

ROLLBACK;

-- =====================================================================
-- PART 2: sp_complete_mission (commits by design; throw-away rows are deleted)
-- =====================================================================
DROP TEMPORARY TABLE IF EXISTS proc_test_results;
CREATE TEMPORARY TABLE proc_test_results (
  test_no INT AUTO_INCREMENT PRIMARY KEY, test_name VARCHAR(100),
  expected VARCHAR(140), actual VARCHAR(120), result VARCHAR(4));

INSERT INTO space_objects (object_id, object_code, object_name, object_type)
VALUES (1992, 'T-PROC', 'procedure test debris', 'Debris');
INSERT INTO removal_missions
  (mission_id, mission_name, target_object_id, operator_id, removal_method, launch_date, mission_status, progress_percent)
VALUES (5993, 'T-PROC mission', 1992, 10, 'Net Capture', '2026-11-01', 'In Progress', 50);

CALL sp_expect_error('CMP unknown mission',
  'CALL sp_complete_mission(9999, "2026-11-12")', 'Mission not found');
CALL sp_expect_error('CMP mission already Failed',
  'CALL sp_complete_mission(5502, "2026-11-12")', 'Only In Progress');
CALL sp_expect_error('CMP completion date before launch',
  'CALL sp_complete_mission(5993, "2026-10-01")', 'before the launch date');
CALL sp_expect_value('CMP failed call left the mission In Progress',
  'SELECT mission_status INTO @t_val FROM removal_missions WHERE mission_id = 5993', 'In Progress');
CALL sp_expect_ok('CMP complete mission 5993',
  'CALL sp_complete_mission(5993, "2026-11-12")');
CALL sp_expect_value('CMP mission is Completed',
  'SELECT mission_status INTO @t_val FROM removal_missions WHERE mission_id = 5993', 'Completed');
CALL sp_expect_value('CMP target 1992 became Removed',
  'SELECT status INTO @t_val FROM space_objects WHERE object_id = 1992', 'Removed');
CALL sp_expect_error('CMP complete the same mission again',
  'CALL sp_complete_mission(5993, "2026-11-13")', 'Only In Progress');

SELECT test_no, test_name, result, actual FROM proc_test_results ORDER BY test_no;
SELECT SUM(result = 'PASS') AS part2_passed, SUM(result = 'FAIL') AS part2_failed, COUNT(*) AS part2_total
FROM proc_test_results;

-- Clean up the throw-away rows
DELETE FROM removal_missions WHERE mission_id = 5993;
DELETE FROM space_objects    WHERE object_id  = 1992;

SELECT (SELECT COUNT(*) FROM space_objects)  AS space_objects_after_cleanup,   -- 28
       (SELECT COUNT(*) FROM removal_missions) AS missions_after_cleanup,      -- 7
       (SELECT COUNT(*) FROM collision_events) AS events_after_cleanup,        -- 15
       (SELECT COUNT(*) FROM risk_assessments) AS assessments_after_cleanup;   -- 24

DROP PROCEDURE IF EXISTS sp_expect_error;
DROP PROCEDURE IF EXISTS sp_expect_ok;
DROP PROCEDURE IF EXISTS sp_expect_value;
DROP TEMPORARY TABLE IF EXISTS proc_test_results;
