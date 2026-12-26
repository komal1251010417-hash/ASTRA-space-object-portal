-- =====================================================================
-- 01_create_tables.sql 
-- Orbital Collision & Space Debris Management System (DBMS project)
-- Owner: Lead developer. Creates the shared schema for all four modules.
-- Requires MySQL 8.0.16+ (CHECK constraints are enforced from 8.0.16).
-- Run from the MySQL CLI inside the Database folder:
--     SOURCE 01_create_tables.sql;
--
-- This script is NON-DESTRUCTIVE: it never drops anything. If the tables
-- already exist it stops with an error. To rebuild, run 00_reset_database.sql
-- first (deliberate, separate step).
--
-- All data is simulated. Every threshold below is PROJECT-DEFINED and is
-- NOT an official aerospace safety standard or a validated collision
-- probability.
--
-- Project assumptions encoded in this schema
--   Earth radius ............................ 6371 km
--   Earth gravitational parameter (mu) ...... 398600.4418 km^3/s^2
--   Minimum perigee altitude (orbiting) ..... 160 km   (sustained-orbit floor)
--   Maximum apogee altitude (Earth-centred).. 120000 km (covers LEO..GEO..HEO)
--   Miss distance range ..................... 0 to 10000 km
--   Relative velocity range ................. >0 to 20 km/s
--   Assessment horizon ...................... 0 to 720 hours before approach
--   Risk scoring ............................ see risk_assessments below
-- =====================================================================

CREATE DATABASE IF NOT EXISTS orbital_debris_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;
USE orbital_debris_db;

-- ---------------------------------------------------------------------
-- MODULE 1: Space Object and Operator Management
-- ---------------------------------------------------------------------

CREATE TABLE operators (
  operator_id    INT AUTO_INCREMENT PRIMARY KEY,
  operator_name  VARCHAR(120) NOT NULL,
  operator_type  ENUM('Government Agency','Commercial','Military','Academic','Consortium') NOT NULL,
  country        VARCHAR(60)  NOT NULL,
  contact_email  VARCHAR(120) NULL,
  created_at     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT uq_operators_name UNIQUE (operator_name),
  CONSTRAINT chk_operators_email
    CHECK (contact_email IS NULL OR contact_email LIKE '%_@_%._%')
) ENGINE=InnoDB;

CREATE TABLE space_objects (
  object_id         INT AUTO_INCREMENT PRIMARY KEY,
  object_code       VARCHAR(20)  NOT NULL,              -- simulated code, e.g. SIM-SAT-001
  object_name       VARCHAR(120) NOT NULL,
  object_type       ENUM('Active Satellite','Inactive Satellite','Rocket Body','Debris') NOT NULL,
  operator_id       INT NULL,                           -- NULL = unknown owner (typical for debris)
  parent_object_id  INT NULL,                           -- fragmentation parent (self-reference)
  launch_date       DATE NULL,
  mass_kg           DECIMAL(10,2) NULL,
  status            ENUM('In Orbit','Decayed','Deorbited','Removed') NOT NULL DEFAULT 'In Orbit',
  CONSTRAINT uq_objects_code UNIQUE (object_code),
  CONSTRAINT chk_objects_mass CHECK (mass_kg IS NULL OR mass_kg > 0),
  -- Indexes that support the two foreign keys (named explicitly, no duplicates)
  INDEX idx_objects_operator (operator_id),
  INDEX idx_objects_parent (parent_object_id),
  CONSTRAINT fk_objects_operator
    FOREIGN KEY (operator_id) REFERENCES operators(operator_id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_objects_parent
    FOREIGN KEY (parent_object_id) REFERENCES space_objects(object_id)
    ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- MODULE 2: Orbital Parameters and Tracking Management
-- ---------------------------------------------------------------------

CREATE TABLE orbital_parameters (
  orbit_id            INT AUTO_INCREMENT PRIMARY KEY,
  object_id           INT NOT NULL,
  epoch_utc           DATETIME NOT NULL,
  semi_major_axis_km  DECIMAL(10,3) NOT NULL,           -- measured from Earth's centre
  eccentricity        DECIMAL(8,6)  NOT NULL,
  inclination_deg     DECIMAL(6,3)  NOT NULL,
  raan_deg            DECIMAL(6,3)  NULL,
  -- Derived columns (always consistent with the base columns)
  perigee_alt_km      DECIMAL(10,3) AS (semi_major_axis_km * (1 - eccentricity) - 6371) STORED,
  apogee_alt_km       DECIMAL(10,3) AS (semi_major_axis_km * (1 + eccentricity) - 6371) STORED,
  orbital_period_min  DECIMAL(10,2) AS
      (ROUND(2 * PI() * SQRT(POW(semi_major_axis_km, 3) / 398600.4418) / 60, 2)) STORED,
  -- UNIQUE (object_id, epoch_utc) also serves as the index for fk_orbit_object
  CONSTRAINT uq_orbit_object_epoch UNIQUE (object_id, epoch_utc),
  CONSTRAINT chk_orbit_ecc  CHECK (eccentricity >= 0 AND eccentricity < 1),
  CONSTRAINT chk_orbit_inc  CHECK (inclination_deg >= 0 AND inclination_deg <= 180),
  CONSTRAINT chk_orbit_raan CHECK (raan_deg IS NULL OR (raan_deg >= 0 AND raan_deg < 360)),
  -- Perigee altitude >= 160 km  <=>  a(1-e) >= 6371 + 160
  CONSTRAINT chk_orbit_perigee CHECK (semi_major_axis_km * (1 - eccentricity) >= 6531),
  -- Apogee altitude <= 120000 km  <=>  a(1+e) <= 6371 + 120000
  CONSTRAINT chk_orbit_apogee  CHECK (semi_major_axis_km * (1 + eccentricity) <= 126371),
  CONSTRAINT fk_orbit_object
    FOREIGN KEY (object_id) REFERENCES space_objects(object_id)
    ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE TABLE tracking_observations (
  observation_id  INT AUTO_INCREMENT PRIMARY KEY,
  object_id       INT NOT NULL,
  observed_at     DATETIME NOT NULL,
  latitude_deg    DECIMAL(8,5) NOT NULL,
  longitude_deg   DECIMAL(8,5) NOT NULL,
  altitude_km     DECIMAL(9,3) NOT NULL,
  velocity_kmps   DECIMAL(7,4) NOT NULL,
  sensor_name     VARCHAR(80)  NOT NULL,               -- simulated station name
  -- UNIQUE (object_id, observed_at) also serves as the index for fk_obs_object
  CONSTRAINT uq_obs_object_time UNIQUE (object_id, observed_at),
  CONSTRAINT chk_obs_lat CHECK (latitude_deg BETWEEN -90 AND 90),
  CONSTRAINT chk_obs_lon CHECK (longitude_deg BETWEEN -180 AND 180),
  CONSTRAINT chk_obs_alt CHECK (altitude_km >= 160 AND altitude_km <= 120000),
  CONSTRAINT chk_obs_vel CHECK (velocity_kmps > 0 AND velocity_kmps <= 20),
  -- Time-range searches across all objects (not a foreign-key index)
  INDEX idx_obs_time (observed_at),
  CONSTRAINT fk_obs_object
    FOREIGN KEY (object_id) REFERENCES space_objects(object_id)
    ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- MODULE 3: Collision Events and Risk Assessment
-- ---------------------------------------------------------------------

CREATE TABLE collision_events (
  event_id                INT AUTO_INCREMENT PRIMARY KEY,
  primary_object_id       INT NOT NULL,
  secondary_object_id     INT NOT NULL,
  predicted_tca           DATETIME NOT NULL,            -- time of closest approach
  miss_distance_km        DECIMAL(10,3) NOT NULL,
  relative_velocity_kmps  DECIMAL(8,4)  NOT NULL,
  detected_at             DATETIME NOT NULL,
  event_status            ENUM('Predicted','Monitoring','Mitigated','Passed','Cancelled')
                          NOT NULL DEFAULT 'Predicted',
  -- Pair-order rule: the smaller object_id is always the primary object.
  -- Forbids self-pairs AND mirrored duplicates (A,B)/(B,A). The application
  -- or procedure must order the pair with LEAST()/GREATEST().
  CONSTRAINT chk_event_pair     CHECK (primary_object_id < secondary_object_id),
  CONSTRAINT chk_event_distance CHECK (miss_distance_km >= 0 AND miss_distance_km <= 10000),
  CONSTRAINT chk_event_velocity CHECK (relative_velocity_kmps > 0 AND relative_velocity_kmps <= 20),
  CONSTRAINT chk_event_detect   CHECK (detected_at <= predicted_tca),
  -- Leftmost column primary_object_id also serves as the index for fk_event_primary
  CONSTRAINT uq_event_pair_time UNIQUE (primary_object_id, secondary_object_id, predicted_tca),
  INDEX idx_event_secondary (secondary_object_id),      -- index for fk_event_secondary
  INDEX idx_event_tca (predicted_tca),                  -- "upcoming events" range queries
  -- ON UPDATE RESTRICT (not CASCADE): MySQL forbids CASCADE/SET NULL actions on
  -- columns used in a CHECK constraint (error 3823). IDs never change anyway.
  CONSTRAINT fk_event_primary
    FOREIGN KEY (primary_object_id) REFERENCES space_objects(object_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_event_secondary
    FOREIGN KEY (secondary_object_id) REFERENCES space_objects(object_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB;

-- Risk scoring methodology (project-defined, linear interpolation)
-- Each factor x is converted to a 0-100 score with ONE shared rule:
--     score = clamp( 100 * (distance of x from its "no concern" limit)
--                        / (distance between "no concern" and "maximum concern" limits), 0, 100 )
--   Factor            0 points ("no concern")   100 points ("maximum concern")
--   miss distance     >= 50 km                  <= 1 km
--   relative velocity <= 1 km/s                 >= 14 km/s
--   hours to approach >= 168 h (7 days)         <= 6 h
--   risk_score = 0.50*distance_score + 0.25*velocity_score + 0.25*time_score
--   Level: >=75 Critical, >=50 High, >=25 Medium, otherwise Low.
-- Each assessment stores the three INPUT values it was computed from, so it
-- stays reproducible even if the event's predictions are updated later.
-- The scores, total and level are generated columns and cannot be inserted
-- inconsistently.
CREATE TABLE risk_assessments (
  assessment_id           INT AUTO_INCREMENT PRIMARY KEY,
  event_id                INT NOT NULL,
  assessed_at             DATETIME NOT NULL,
  miss_distance_km        DECIMAL(10,3) NOT NULL,       -- input snapshot
  relative_velocity_kmps  DECIMAL(8,4)  NOT NULL,       -- input snapshot
  hours_to_tca            DECIMAL(8,2)  NOT NULL,       -- input snapshot
  distance_score  DECIMAL(5,2) AS
      (GREATEST(0, LEAST(100, ROUND(100 * (50 - miss_distance_km) / 49, 2)))) STORED,
  velocity_score  DECIMAL(5,2) AS
      (GREATEST(0, LEAST(100, ROUND(100 * (relative_velocity_kmps - 1) / 13, 2)))) STORED,
  time_score      DECIMAL(5,2) AS
      (GREATEST(0, LEAST(100, ROUND(100 * (168 - hours_to_tca) / 162, 2)))) STORED,
  risk_score      DECIMAL(5,2) AS
      (ROUND(0.50 * distance_score + 0.25 * velocity_score + 0.25 * time_score, 2)) STORED,
  risk_level      VARCHAR(8) AS
      (CASE WHEN risk_score >= 75 THEN 'Critical'
            WHEN risk_score >= 50 THEN 'High'
            WHEN risk_score >= 25 THEN 'Medium'
            ELSE 'Low' END) STORED,
  -- UNIQUE (event_id, assessed_at) also serves as the index for fk_assess_event
  CONSTRAINT uq_assess_event_time UNIQUE (event_id, assessed_at),
  CONSTRAINT chk_assess_distance CHECK (miss_distance_km >= 0 AND miss_distance_km <= 10000),
  CONSTRAINT chk_assess_velocity CHECK (relative_velocity_kmps > 0 AND relative_velocity_kmps <= 20),
  CONSTRAINT chk_assess_hours    CHECK (hours_to_tca >= 0 AND hours_to_tca <= 720),
  CONSTRAINT fk_assess_event
    FOREIGN KEY (event_id) REFERENCES collision_events(event_id)
    ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- MODULE 4: Collision Avoidance and Debris Removal
-- ---------------------------------------------------------------------

CREATE TABLE avoidance_maneuvers (
  maneuver_id           INT AUTO_INCREMENT PRIMARY KEY,
  event_id              INT NOT NULL,
  object_id             INT NOT NULL,                   -- the object that manoeuvres
  planned_at            DATETIME NOT NULL,
  delta_v_mps           DECIMAL(8,3) NOT NULL,
  fuel_used_kg          DECIMAL(8,3) NOT NULL DEFAULT 0,
  maneuver_status       ENUM('Planned','Approved','Executed','Failed','Cancelled')
                        NOT NULL DEFAULT 'Planned',
  outcome               ENUM('Pending','Successful','Partial','Unsuccessful')
                        NOT NULL DEFAULT 'Pending',
  new_miss_distance_km  DECIMAL(10,3) NULL,
  remarks               VARCHAR(255) NULL,
  CONSTRAINT chk_man_dv   CHECK (delta_v_mps > 0),
  CONSTRAINT chk_man_fuel CHECK (fuel_used_kg >= 0),
  CONSTRAINT chk_man_dist CHECK (new_miss_distance_km IS NULL
                                 OR (new_miss_distance_km >= 0 AND new_miss_distance_km <= 10000)),
  -- A real outcome exists only once the manoeuvre has been carried out or has failed
  CONSTRAINT chk_man_outcome CHECK (outcome = 'Pending' OR maneuver_status IN ('Executed','Failed')),
  -- A new miss distance exists only after execution
  CONSTRAINT chk_man_newdist CHECK (new_miss_distance_km IS NULL OR maneuver_status = 'Executed'),
  INDEX idx_man_event (event_id),                       -- index for fk_man_event
  INDEX idx_man_object (object_id),                     -- index for fk_man_object
  CONSTRAINT fk_man_event
    FOREIGN KEY (event_id) REFERENCES collision_events(event_id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_man_object
    FOREIGN KEY (object_id) REFERENCES space_objects(object_id)
    ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

CREATE TABLE removal_missions (
  mission_id        INT AUTO_INCREMENT PRIMARY KEY,
  mission_name      VARCHAR(120) NOT NULL,
  target_object_id  INT NOT NULL,
  operator_id       INT NOT NULL,                       -- operator conducting the mission
  removal_method    ENUM('Robotic Arm','Net Capture','Harpoon','Drag Augmentation','Controlled Deorbit') NOT NULL,
  launch_date       DATE NULL,
  mission_status    ENUM('Proposed','Approved','In Progress','Completed','Failed','Cancelled')
                    NOT NULL DEFAULT 'Proposed',
  progress_percent  TINYINT UNSIGNED NOT NULL DEFAULT 0,
  completion_date   DATE NULL,
  CONSTRAINT uq_mission_name UNIQUE (mission_name),
  CONSTRAINT chk_mission_progress CHECK (progress_percent <= 100),
  CONSTRAINT chk_mission_complete CHECK (mission_status <> 'Completed' OR progress_percent = 100),
  -- completion_date is filled if and only if the mission is Completed
  CONSTRAINT chk_mission_compdate CHECK ((mission_status = 'Completed') = (completion_date IS NOT NULL)),
  -- A mission cannot be running or finished without a launch date
  CONSTRAINT chk_mission_launch CHECK (mission_status NOT IN ('In Progress','Completed') OR launch_date IS NOT NULL),
  -- Missions that have not started have no progress
  CONSTRAINT chk_mission_notstarted CHECK (mission_status NOT IN ('Proposed','Approved') OR progress_percent = 0),
  CONSTRAINT chk_mission_dates
    CHECK (completion_date IS NULL OR launch_date IS NULL OR completion_date >= launch_date),
  INDEX idx_mission_target (target_object_id),          -- index for fk_mission_target
  INDEX idx_mission_operator (operator_id),             -- index for fk_mission_operator
  CONSTRAINT fk_mission_target
    FOREIGN KEY (target_object_id) REFERENCES space_objects(object_id)
    ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT fk_mission_operator
    FOREIGN KEY (operator_id) REFERENCES operators(operator_id)
    ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- Rules that need triggers (written later in 11_triggers.sql) because they
-- compare several tables, or MySQL forbids a CHECK on that column:
--   space_objects:  parent_object_id <> object_id
--   risk_assessments: assessed_at <= event.predicted_tca and
--                     hours_to_tca matches event.predicted_tca - assessed_at
--   avoidance_maneuvers: object belongs to the event; object is an In-Orbit
--                     Active Satellite; event is not Passed/Cancelled;
--                     planned_at <= event.predicted_tca
--   removal_missions: target is not an Active Satellite and is In Orbit;
--                     terminal statuses cannot change; progress cannot go down;
--                     completion sets target status to Removed/Deorbited
-- ---------------------------------------------------------------------

SHOW TABLES;
