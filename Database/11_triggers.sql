-- =====================================================================
-- 11_triggers.sql
-- Orbital Collision & Space Debris Management System
-- Business-rule triggers: rules that CHECK constraints cannot express
-- (they compare several tables, or MySQL forbids a CHECK on that column).
-- Run AFTER 01 and the data files (data is loaded first, triggers last).
-- Run 11_triggers_tests.sql afterwards to prove every rule.
--
-- Safe to re-run: each trigger is dropped and recreated (no table data touched).
-- All errors use SQLSTATE '45000' with a readable message.
--
-- Design choice: rules about a record's CURRENT state (for example 'target must
-- be In Orbit') apply only to OPEN records (Predicted/Monitoring events,
-- Planned/Approved manoeuvres, Proposed/Approved/In Progress missions).
-- Historical records (Executed, Failed, Completed, Passed ...) may refer to
-- objects whose status has since changed. This also lets the data files be
-- re-run safely after the triggers exist.
--
-- Owners: A = objects | B = orbits, observations | Lead = events, assessments
--         C = manoeuvres, missions
-- =====================================================================

USE orbital_debris_db;

DELIMITER $$

-- =====================================================================
-- MODULE 1 (Owner A): space_objects
-- Rules: an object cannot be its own parent; an Active Satellite needs an
-- operator and a launch date and can never have status Removed.
-- (A CHECK cannot do the parent rule: the column has ON DELETE SET NULL.)
-- =====================================================================
DROP TRIGGER IF EXISTS trg_objects_bi$$
CREATE TRIGGER trg_objects_bi BEFORE INSERT ON space_objects
FOR EACH ROW
BEGIN
  IF NEW.parent_object_id IS NOT NULL AND NEW.object_id <> 0
     AND NEW.parent_object_id = NEW.object_id THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An object cannot be its own parent';
  END IF;
  IF NEW.object_type = 'Active Satellite' THEN
    IF NEW.operator_id IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites must have an operator';
    END IF;
    IF NEW.launch_date IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites must have a launch date';
    END IF;
    IF NEW.status = 'Removed' THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites cannot have status Removed';
    END IF;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_objects_bu$$
CREATE TRIGGER trg_objects_bu BEFORE UPDATE ON space_objects
FOR EACH ROW
BEGIN
  IF NEW.parent_object_id IS NOT NULL AND NEW.parent_object_id = NEW.object_id THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'An object cannot be its own parent';
  END IF;
  IF NEW.object_type = 'Active Satellite' THEN
    IF NEW.operator_id IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites must have an operator';
    END IF;
    IF NEW.launch_date IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites must have a launch date';
    END IF;
    IF NEW.status = 'Removed' THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites cannot have status Removed';
    END IF;
  END IF;
END$$

-- =====================================================================
-- MODULE 2 (Owner B): orbital_parameters and tracking_observations
-- Rule: no orbit epoch or observation may be dated before the object's launch.
-- =====================================================================
DROP TRIGGER IF EXISTS trg_orbit_bi$$
CREATE TRIGGER trg_orbit_bi BEFORE INSERT ON orbital_parameters
FOR EACH ROW
BEGIN
  DECLARE v_launch DATE;
  SET v_launch = (SELECT launch_date FROM space_objects WHERE object_id = NEW.object_id);
  IF v_launch IS NOT NULL AND DATE(NEW.epoch_utc) < v_launch THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Orbit epoch is before the object launch date';
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_orbit_bu$$
CREATE TRIGGER trg_orbit_bu BEFORE UPDATE ON orbital_parameters
FOR EACH ROW
BEGIN
  DECLARE v_launch DATE;
  SET v_launch = (SELECT launch_date FROM space_objects WHERE object_id = NEW.object_id);
  IF v_launch IS NOT NULL AND DATE(NEW.epoch_utc) < v_launch THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Orbit epoch is before the object launch date';
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_obs_bi$$
CREATE TRIGGER trg_obs_bi BEFORE INSERT ON tracking_observations
FOR EACH ROW
BEGIN
  DECLARE v_launch DATE;
  SET v_launch = (SELECT launch_date FROM space_objects WHERE object_id = NEW.object_id);
  IF v_launch IS NOT NULL AND DATE(NEW.observed_at) < v_launch THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Observation time is before the object launch date';
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_obs_bu$$
CREATE TRIGGER trg_obs_bu BEFORE UPDATE ON tracking_observations
FOR EACH ROW
BEGIN
  DECLARE v_launch DATE;
  SET v_launch = (SELECT launch_date FROM space_objects WHERE object_id = NEW.object_id);
  IF v_launch IS NOT NULL AND DATE(NEW.observed_at) < v_launch THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Observation time is before the object launch date';
  END IF;
END$$

-- =====================================================================
-- MODULE 3 (Owner Lead): collision_events and risk_assessments
-- Events: an OPEN event needs both objects In Orbit; Passed/Cancelled are final.
-- The pair-order rule (smaller ID first) stays a CHECK; the application or
-- procedure must order the pair with LEAST()/GREATEST().
-- Assessments: not after the closest approach, and hours_to_tca must equal the
-- time between assessment and approach (tolerance 0.01 h).
-- =====================================================================
DROP TRIGGER IF EXISTS trg_event_bi$$
CREATE TRIGGER trg_event_bi BEFORE INSERT ON collision_events
FOR EACH ROW
BEGIN
  DECLARE v_bad INT;
  IF NEW.event_status IN ('Predicted', 'Monitoring') THEN
    SET v_bad = (SELECT COUNT(*) FROM space_objects
                 WHERE object_id IN (NEW.primary_object_id, NEW.secondary_object_id)
                   AND status <> 'In Orbit');
    IF v_bad > 0 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Open events require both objects to be In Orbit';
    END IF;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_event_bu$$
CREATE TRIGGER trg_event_bu BEFORE UPDATE ON collision_events
FOR EACH ROW
BEGIN
  IF OLD.event_status IN ('Passed', 'Cancelled') AND NEW.event_status <> OLD.event_status THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Closed events (Passed, Cancelled) cannot be reopened';
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_assess_bi$$
CREATE TRIGGER trg_assess_bi BEFORE INSERT ON risk_assessments
FOR EACH ROW
BEGIN
  DECLARE v_tca DATETIME;
  SET v_tca = (SELECT predicted_tca FROM collision_events WHERE event_id = NEW.event_id);
  IF v_tca IS NOT NULL THEN
    IF NEW.assessed_at > v_tca THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Assessment time is after the closest approach';
    END IF;
    IF ABS(NEW.hours_to_tca - TIMESTAMPDIFF(SECOND, NEW.assessed_at, v_tca) / 3600) > 0.01 THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'hours_to_tca does not match assessment time and closest approach';
    END IF;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_assess_bu$$
CREATE TRIGGER trg_assess_bu BEFORE UPDATE ON risk_assessments
FOR EACH ROW
BEGIN
  DECLARE v_tca DATETIME;
  SET v_tca = (SELECT predicted_tca FROM collision_events WHERE event_id = NEW.event_id);
  IF v_tca IS NOT NULL THEN
    IF NEW.assessed_at > v_tca THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Assessment time is after the closest approach';
    END IF;
    IF ABS(NEW.hours_to_tca - TIMESTAMPDIFF(SECOND, NEW.assessed_at, v_tca) / 3600) > 0.01 THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'hours_to_tca does not match assessment time and closest approach';
    END IF;
  END IF;
END$$

-- =====================================================================
-- MODULE 4 (Owner C): avoidance_maneuvers
-- Rules: the manoeuvring object belongs to the event and is an Active Satellite;
-- it must be planned before the closest approach; Planned/Approved manoeuvres
-- need an OPEN event and an In Orbit satellite.
-- After a manoeuvre becomes Executed + Successful, an open event is Mitigated.
-- =====================================================================
DROP TRIGGER IF EXISTS trg_maneuver_bi$$
CREATE TRIGGER trg_maneuver_bi BEFORE INSERT ON avoidance_maneuvers
FOR EACH ROW
BEGIN
  DECLARE v_p INT; DECLARE v_s INT; DECLARE v_tca DATETIME; DECLARE v_es VARCHAR(20);
  DECLARE v_type VARCHAR(30); DECLARE v_ostatus VARCHAR(20);
  SET v_p   = (SELECT primary_object_id   FROM collision_events WHERE event_id = NEW.event_id);
  SET v_s   = (SELECT secondary_object_id FROM collision_events WHERE event_id = NEW.event_id);
  SET v_tca = (SELECT predicted_tca       FROM collision_events WHERE event_id = NEW.event_id);
  SET v_es  = (SELECT event_status        FROM collision_events WHERE event_id = NEW.event_id);
  SET v_type    = (SELECT object_type FROM space_objects WHERE object_id = NEW.object_id);
  SET v_ostatus = (SELECT status      FROM space_objects WHERE object_id = NEW.object_id);
  IF v_p IS NOT NULL THEN
    IF NEW.object_id NOT IN (v_p, v_s) THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Manoeuvring object is not part of this event';
    END IF;
    IF NEW.planned_at > v_tca THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Manoeuvre must be planned before the closest approach';
    END IF;
    IF NEW.maneuver_status IN ('Planned', 'Approved') AND v_es NOT IN ('Predicted', 'Monitoring') THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Planned or approved manoeuvres need an open event';
    END IF;
  END IF;
  IF v_type IS NOT NULL THEN
    IF v_type <> 'Active Satellite' THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only active satellites can manoeuvre';
    END IF;
    IF NEW.maneuver_status IN ('Planned', 'Approved') AND v_ostatus <> 'In Orbit' THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Planned or approved manoeuvres need an In Orbit satellite';
    END IF;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_maneuver_bu$$
CREATE TRIGGER trg_maneuver_bu BEFORE UPDATE ON avoidance_maneuvers
FOR EACH ROW
BEGIN
  DECLARE v_p INT; DECLARE v_s INT; DECLARE v_tca DATETIME; DECLARE v_es VARCHAR(20);
  DECLARE v_type VARCHAR(30); DECLARE v_ostatus VARCHAR(20);
  SET v_p   = (SELECT primary_object_id   FROM collision_events WHERE event_id = NEW.event_id);
  SET v_s   = (SELECT secondary_object_id FROM collision_events WHERE event_id = NEW.event_id);
  SET v_tca = (SELECT predicted_tca       FROM collision_events WHERE event_id = NEW.event_id);
  SET v_es  = (SELECT event_status        FROM collision_events WHERE event_id = NEW.event_id);
  SET v_type    = (SELECT object_type FROM space_objects WHERE object_id = NEW.object_id);
  SET v_ostatus = (SELECT status      FROM space_objects WHERE object_id = NEW.object_id);
  IF v_p IS NOT NULL THEN
    IF NEW.object_id NOT IN (v_p, v_s) THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Manoeuvring object is not part of this event';
    END IF;
    IF NEW.planned_at > v_tca THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Manoeuvre must be planned before the closest approach';
    END IF;
    IF NEW.maneuver_status IN ('Planned', 'Approved') AND v_es NOT IN ('Predicted', 'Monitoring') THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Planned or approved manoeuvres need an open event';
    END IF;
  END IF;
  IF v_type IS NOT NULL THEN
    IF v_type <> 'Active Satellite' THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only active satellites can manoeuvre';
    END IF;
    IF NEW.maneuver_status IN ('Planned', 'Approved') AND v_ostatus <> 'In Orbit' THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Planned or approved manoeuvres need an In Orbit satellite';
    END IF;
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_maneuver_ai$$
CREATE TRIGGER trg_maneuver_ai AFTER INSERT ON avoidance_maneuvers
FOR EACH ROW
BEGIN
  IF NEW.maneuver_status = 'Executed' AND NEW.outcome = 'Successful' THEN
    UPDATE collision_events SET event_status = 'Mitigated'
    WHERE event_id = NEW.event_id AND event_status IN ('Predicted', 'Monitoring');
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_maneuver_au$$
CREATE TRIGGER trg_maneuver_au AFTER UPDATE ON avoidance_maneuvers
FOR EACH ROW
BEGIN
  IF NEW.maneuver_status = 'Executed' AND NEW.outcome = 'Successful'
     AND (OLD.maneuver_status <> 'Executed' OR OLD.outcome <> 'Successful') THEN
    UPDATE collision_events SET event_status = 'Mitigated'
    WHERE event_id = NEW.event_id AND event_status IN ('Predicted', 'Monitoring');
  END IF;
END$$

-- =====================================================================
-- MODULE 4 (Owner C): removal_missions
-- Rules: an Active Satellite is never a target; an OPEN mission (Proposed,
-- Approved, In Progress) needs a target that is In Orbit; Completed, Failed and
-- Cancelled are final; progress never decreases.
-- When a mission becomes Completed the target becomes Removed (or Deorbited for
-- the Controlled Deorbit method), inside the same transaction.
-- =====================================================================
DROP TRIGGER IF EXISTS trg_mission_bi$$
CREATE TRIGGER trg_mission_bi BEFORE INSERT ON removal_missions
FOR EACH ROW
BEGIN
  DECLARE v_type VARCHAR(30); DECLARE v_ostatus VARCHAR(20);
  SET v_type    = (SELECT object_type FROM space_objects WHERE object_id = NEW.target_object_id);
  SET v_ostatus = (SELECT status      FROM space_objects WHERE object_id = NEW.target_object_id);
  IF v_type = 'Active Satellite' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites cannot be removal targets';
  END IF;
  IF v_type IS NOT NULL AND NEW.mission_status IN ('Proposed', 'Approved', 'In Progress')
     AND v_ostatus <> 'In Orbit' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Open missions need a target that is In Orbit';
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_mission_bu$$
CREATE TRIGGER trg_mission_bu BEFORE UPDATE ON removal_missions
FOR EACH ROW
BEGIN
  DECLARE v_type VARCHAR(30); DECLARE v_ostatus VARCHAR(20);
  IF OLD.mission_status IN ('Completed', 'Failed', 'Cancelled')
     AND NEW.mission_status <> OLD.mission_status THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Completed, failed and cancelled missions cannot change status';
  END IF;
  IF NEW.progress_percent < OLD.progress_percent THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Mission progress cannot decrease';
  END IF;
  SET v_type    = (SELECT object_type FROM space_objects WHERE object_id = NEW.target_object_id);
  SET v_ostatus = (SELECT status      FROM space_objects WHERE object_id = NEW.target_object_id);
  IF v_type = 'Active Satellite' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Active satellites cannot be removal targets';
  END IF;
  IF v_type IS NOT NULL AND NEW.mission_status IN ('Proposed', 'Approved', 'In Progress')
     AND v_ostatus <> 'In Orbit' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Open missions need a target that is In Orbit';
  END IF;
END$$

DROP TRIGGER IF EXISTS trg_mission_au$$
CREATE TRIGGER trg_mission_au AFTER UPDATE ON removal_missions
FOR EACH ROW
BEGIN
  IF OLD.mission_status <> 'Completed' AND NEW.mission_status = 'Completed' THEN
    UPDATE space_objects
    SET status = CASE WHEN NEW.removal_method = 'Controlled Deorbit' THEN 'Deorbited' ELSE 'Removed' END
    WHERE object_id = NEW.target_object_id;
  END IF;
END$$

DELIMITER ;

-- Quick verification: lists the triggers (expected: 17)
SELECT event_object_table AS table_name, trigger_name, action_timing, event_manipulation
FROM information_schema.triggers
WHERE trigger_schema = DATABASE()
ORDER BY event_object_table, trigger_name;
