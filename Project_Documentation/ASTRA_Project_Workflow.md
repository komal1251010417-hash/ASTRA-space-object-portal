# ASTRA – Project Workflow Documentation

> **Disclaimer:** All orbital data is simulated. Risk thresholds are project-defined. This document describes the actual end-to-end operational workflow of the ASTRA system as implemented in the source code.

---

## 1. End-to-End Operational Workflow

```mermaid
flowchart TD
    A["Register Operator\n(operators table)"] --> B["Register Space Object\n(space_objects table)"]
    B --> C["Log Orbital Parameters\n(orbital_parameters — generated cols auto-compute)"]
    B --> D["Log Tracking Observations\nsp_log_observation validates altitude"]
    C --> E["Register Conjunction Event\nsp_register_event auto-orders pair"]
    D --> E
    E --> F["Assess Collision Risk\nsp_assess_event computes hours_to_tca\nGenerated columns compute scores"]
    F --> G{Object Type?}
    G -->|Active Satellite| H["Plan Avoidance Manoeuvre\ntrg_maneuver_bi validates membership\nPlanned → Approved → Executed"]
    G -->|Debris / Rocket Body| I["Launch Removal Mission\nProposed → Approved → In Progress"]
    H --> J{Executed + Successful?}
    J -->|Yes| K["trg_maneuver_au\nAUTO: event_status = Mitigated"]
    J -->|No| L["Manoeuvre Failed/Cancelled\nEvent remains open"]
    I --> M["Complete Mission\nsp_complete_mission\nSTART TRANSACTION + FOR UPDATE"]
    M --> N["trg_mission_au\nAUTO: target object → Removed / Deorbited"]
```

---

## 2. Step-by-Step Workflow

### Step 1: Register an Operator

**URL:** `POST /operators/add`  
**Flask route:** `operators.py → add()`  
**SQL:**
```sql
INSERT INTO operators (operator_name, operator_type, country, contact_email)
VALUES (%s, %s, %s, %s)
```
**Validation:** Name, type, and country are required. Email is optional but must contain '@' (database CHECK constraint). Active Satellites cannot be registered without an operator.

---

### Step 2: Register a Space Object

**URL:** `POST /objects/add`  
**Flask route:** `objects.py → add()`  
**SQL:**
```sql
INSERT INTO space_objects
  (object_code, object_name, object_type, operator_id,
   parent_object_id, launch_date, mass_kg, status)
VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
```
**Trigger `trg_objects_bi` fires BEFORE INSERT and enforces:**
- Object cannot be its own parent.
- Active Satellites must have `operator_id` and `launch_date`.
- Active Satellites cannot have status 'Removed'.

**Default status:** 'In Orbit'

---

### Step 3: Log Orbital Parameters

**URL:** `POST /orbits/add`  
**SQL:**
```sql
INSERT INTO orbital_parameters
  (object_id, epoch_utc, semi_major_axis_km, eccentricity,
   inclination_deg, raan_deg, arg_of_perigee_deg, mean_anomaly_deg)
VALUES (...)
```
**Generated columns auto-computed by MySQL (never in INSERT):**
- `perigee_alt_km` = ROUND(a×(1−e) − 6371, 3)
- `apogee_alt_km` = ROUND(a×(1+e) − 6371, 3)
- `orbital_period_min` = ROUND(2π × √(a³/μ) / 60, 4)

**Trigger `trg_orbit_bi` fires BEFORE INSERT:**  
epoch_utc must not be before the object's launch_date.

**CHECK constraints validated by MySQL:**  
Perigee ≥ 160 km; apogee ≤ 120000 km; eccentricity 0 ≤ e < 1; inclination 0–180°.

---

### Step 4: Log Tracking Observations

**URL:** `POST /observations/add`  
**Method:** `sp_log_observation` (called via `call_proc()`)

**Stored Procedure Logic:**
```sql
-- Validate object is In Orbit
-- Get latest orbit from v_latest_orbit
-- Check altitude within [perigee - 50, apogee + 50] km
-- INSERT into tracking_observations
```

**Trigger `trg_obs_bi` fires BEFORE INSERT:**  
observed_at must not be before the object's launch_date.

---

### Step 5: Register a Conjunction Event

**URL:** `POST /events/add`  
**Method:** `sp_register_event` (called via `call_proc()`)

**Stored Procedure Full Logic:**
```sql
CREATE PROCEDURE sp_register_event(
    p_obj_a INT, p_obj_b INT, p_tca DATETIME,
    p_miss DECIMAL, p_vel DECIMAL, p_detected DATETIME,
    OUT p_event_id INT
)
BEGIN
    DECLARE v_primary INT;
    DECLARE v_secondary INT;

    -- Auto-order the pair (smaller ID first)
    SET v_primary   = LEAST(p_obj_a, p_obj_b);
    SET v_secondary = GREATEST(p_obj_a, p_obj_b);

    -- Validate both objects exist
    IF NOT EXISTS (SELECT 1 FROM space_objects WHERE object_id = v_primary) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Primary object not found';
    END IF;
    -- (similar check for secondary)

    INSERT INTO collision_events (
        primary_object_id, secondary_object_id, predicted_tca,
        miss_distance_km, relative_velocity_kmps, detected_at
    ) VALUES (v_primary, v_secondary, p_tca, p_miss, p_vel, p_detected);

    SET p_event_id = LAST_INSERT_ID();
END
```

**Trigger `trg_event_bi` fires BEFORE INSERT:**  
Both objects must have status 'In Orbit' for Predicted/Monitoring events.

---

### Step 6: Assess Collision Risk

**URL:** `POST /assessments/add`  
**Method:** `sp_assess_event` (called via `call_proc()`)

**Stored Procedure Full Logic:**
```sql
CREATE PROCEDURE sp_assess_event(
    p_event_id INT, p_assessed_at DATETIME,
    p_miss DECIMAL, p_vel DECIMAL,
    OUT p_assessment_id INT
)
BEGIN
    DECLARE v_tca DATETIME;
    DECLARE v_hours DECIMAL(8,4);
    DECLARE v_status VARCHAR(20);

    SELECT predicted_tca, event_status
    INTO   v_tca, v_status
    FROM   collision_events WHERE event_id = p_event_id;

    IF v_tca IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
    END IF;
    IF v_status NOT IN ('Predicted', 'Monitoring') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event is not open';
    END IF;

    SET v_hours = TIMESTAMPDIFF(SECOND, p_assessed_at, v_tca) / 3600;

    IF v_hours < 0 OR v_hours > 720 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'hours_to_tca out of range';
    END IF;

    -- Insert: risk scores are auto-computed by generated columns
    INSERT INTO risk_assessments (
        event_id, assessed_at, miss_distance_km,
        relative_velocity_kmps, hours_to_tca
    ) VALUES (p_event_id, p_assessed_at, p_miss, p_vel, v_hours);

    SET p_assessment_id = LAST_INSERT_ID();
END
```

**After INSERT**, the generated columns in `risk_assessments` auto-compute:
- `distance_score`, `velocity_score`, `time_score` (each 0–100)
- `risk_score` = 0.50 × dist + 0.25 × vel + 0.25 × time
- `risk_level` = Critical / High / Medium / Low

**Trigger `trg_assess_bi` fires BEFORE INSERT:**  
assessed_at ≤ predicted_tca; hours_to_tca must match the actual time difference (±0.01 h tolerance).

---

### Step 7a: Plan Avoidance Manoeuvre (for Active Satellites)

**URL:** `POST /maneuvers/add`  
**SQL:**
```sql
INSERT INTO avoidance_maneuvers
  (event_id, object_id, planned_at, delta_v_mps, fuel_used_kg, maneuver_status, remarks)
VALUES (...)
```

**Trigger `trg_maneuver_bi` fires BEFORE INSERT and validates:**
1. `object_id` must be the primary or secondary object of the event.
2. Object type must be 'Active Satellite'.
3. Object status must be 'In Orbit' (for Planned/Approved).
4. `planned_at` must be before the event's `predicted_tca`.
5. Event must be open (Predicted or Monitoring) for new Planned/Approved manoeuvres.

**Status progression:** Planned → Approved → Executed  
**URL for status update:** `POST /maneuvers/<id>/edit-status`

**On Executed + Successful:**  
Trigger `trg_maneuver_au` AFTER UPDATE automatically sets:
```sql
UPDATE collision_events SET event_status = 'Mitigated'
WHERE  event_id = NEW.event_id AND event_status IN ('Predicted','Monitoring');
```

---

### Step 7b: Create Debris Removal Mission (for non-maneuverable objects)

**URL:** `POST /missions/add`  
**SQL:**
```sql
INSERT INTO removal_missions
  (mission_name, target_object_id, operator_id, removal_method,
   launch_date, mission_status, progress_percent)
VALUES (...)
```

**Trigger `trg_mission_bi` fires BEFORE INSERT:**
1. Target cannot be an Active Satellite.
2. Target must have status 'In Orbit' for open missions.

**Status progression:** Proposed → Approved → In Progress → Completed

---

### Step 8: Complete Removal Mission

**URL:** `POST /missions/<id>/complete`  
**Method:** `sp_complete_mission` (called via `call_proc()`)

**Stored Procedure Full Logic:**
```sql
CREATE PROCEDURE sp_complete_mission(p_mission_id INT, p_completion_date DATE)
BEGIN
    DECLARE EXIT HANDLER FOR SQLSTATE '45000'
    BEGIN ROLLBACK; RESIGNAL; END;

    START TRANSACTION;

    -- Lock the row to prevent concurrent completion
    SELECT * FROM removal_missions
    WHERE  mission_id = p_mission_id FOR UPDATE;

    -- Validate mission is In Progress
    IF (SELECT mission_status FROM removal_missions
        WHERE mission_id = p_mission_id) <> 'In Progress' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Mission must be In Progress to complete';
    END IF;

    -- Update mission
    UPDATE removal_missions
    SET    mission_status   = 'Completed',
           completion_date  = p_completion_date,
           progress_percent = 100
    WHERE  mission_id = p_mission_id;

    -- trg_mission_au AFTER UPDATE trigger fires here automatically:
    -- Sets target object status = 'Deorbited' (Controlled Deorbit)
    -- or 'Removed' (all other methods)

    COMMIT;
END
```

**Key SQL features demonstrated:**
- `START TRANSACTION` / `COMMIT` / `ROLLBACK`
- `FOR UPDATE` row locking
- `DECLARE EXIT HANDLER FOR SQLSTATE '45000'`
- Cross-table cascade via `trg_mission_au` AFTER UPDATE trigger

---

## 3. Data Flow Diagram

```mermaid
flowchart LR
    subgraph Input["User Input (Flask Forms)"]
        F1["/operators/add"]
        F2["/objects/add"]
        F3["/orbits/add"]
        F4["/observations/add"]
        F5["/events/add"]
        F6["/assessments/add"]
        F7["/maneuvers/add"]
        F8["/missions/add"]
        F9["/missions/id/complete"]
    end

    subgraph DB["MySQL Database"]
        T1["operators"]
        T2["space_objects"]
        T3["orbital_parameters\n(3 generated cols)"]
        T4["tracking_observations"]
        T5["collision_events"]
        T6["risk_assessments\n(5 generated cols)"]
        T7["avoidance_maneuvers"]
        T8["removal_missions"]
    end

    subgraph Output["Views (Read by Flask)"]
        V1["v_object_overview"]
        V2["v_latest_orbit"]
        V3["v_event_risk_latest"]
        V4["v_operator_risk_summary"]
        V5["v_mission_progress"]
        V6["v_dashboard_kpis"]
    end

    F1 --> T1
    F2 --> T2
    F3 --> T3
    F4 --> |sp_log_observation| T4
    F5 --> |sp_register_event| T5
    F6 --> |sp_assess_event| T6
    F7 --> T7
    F8 --> T8
    F9 --> |sp_complete_mission| T8

    T1 & T2 --> V1
    T2 & T3 --> V2
    T5 & T6 --> V3
    T1 & T2 & T5 & T6 --> V4
    T2 & T1 & T8 --> V5
    T2 & T5 & T6 & T7 & T8 --> V6
```

---

## 4. README vs Actual Discrepancies

| # | Item | README States | Actual Code | Source |
|---|---|---|---|---|
| 1 | Port | 5000 | **8080** | `run.py` line 7 |
| 2 | Landing page | Not mentioned | Full ASTRA landing page at `/`; dashboard at `/dashboard` | `app/routes/landing.py`, `templates/landing/index.html` |
| 3 | Database execution order | Lists main SQL files | Also requires `module1_data.sql` through `module4_data.sql` and `13_final_integration.sql` | Inspection of Database/ folder |
| 4 | Scoring function `fn_risk_score` | Mentioned | **Not implemented** — scores are MySQL STORED GENERATED columns | `01_create_tables.sql`, `SCHEMA_CHANGELOG.md` (C7, C8) |
| 5 | Schema revision | Not mentioned | Schema is at Revision 2.1 | `SCHEMA_CHANGELOG (1).md` |
| 6 | Trigger count | Not mentioned | 17 triggers across 6 tables | `11_triggers.sql` (line 342 comment) |

---

## 5. Stored Procedure Reference Card

| Procedure | Called From | Inputs | OUT | Key Side-Effect |
|---|---|---|---|---|
| `sp_register_event` | events.py add() | obj_a, obj_b, tca, miss, vel, detected | event_id | Auto-orders pair with LEAST/GREATEST |
| `sp_assess_event` | assessments.py add() | event_id, assessed_at, miss, vel | assessment_id | Computes hours_to_tca; generated cols compute scores |
| `sp_log_observation` | observations.py add() | object_id, observed_at, lat, lon, alt, vel, sensor | obs_id | Validates altitude within orbit band ±50 km |
| `sp_complete_mission` | missions.py complete() | mission_id, completion_date | (none) | TRANSACTION; FOR UPDATE; trg_mission_au updates target object status |

---

## 6. Trigger Reference Card

| Trigger | Table | Timing | Event | Side-Effect / Validation |
|---|---|---|---|---|
| trg_objects_bi | space_objects | BEFORE | INSERT | No self-parent; Active Sat rules |
| trg_objects_bu | space_objects | BEFORE | UPDATE | Same |
| trg_orbit_bi | orbital_parameters | BEFORE | INSERT | epoch ≥ launch_date |
| trg_orbit_bu | orbital_parameters | BEFORE | UPDATE | Same |
| trg_obs_bi | tracking_observations | BEFORE | INSERT | observed_at ≥ launch_date |
| trg_obs_bu | tracking_observations | BEFORE | UPDATE | Same |
| trg_event_bi | collision_events | BEFORE | INSERT | Both objects In Orbit |
| trg_event_bu | collision_events | BEFORE | UPDATE | Closed events locked |
| trg_assess_bi | risk_assessments | BEFORE | INSERT | assessed_at ≤ TCA; hours match |
| trg_assess_bu | risk_assessments | BEFORE | UPDATE | Same |
| trg_maneuver_bi | avoidance_maneuvers | BEFORE | INSERT | object ∈ pair; Active Sat; In Orbit; before TCA |
| trg_maneuver_bu | avoidance_maneuvers | BEFORE | UPDATE | Same |
| **trg_maneuver_ai** | avoidance_maneuvers | **AFTER** | INSERT | Executed + Successful → event 'Mitigated' |
| **trg_maneuver_au** | avoidance_maneuvers | **AFTER** | UPDATE | Same (guards against re-firing) |
| trg_mission_bi | removal_missions | BEFORE | INSERT | Not Active Sat; target In Orbit |
| trg_mission_bu | removal_missions | BEFORE | UPDATE | Final status locked; progress ↑ only; target rules |
| **trg_mission_au** | removal_missions | **AFTER** | UPDATE | Completed → target object 'Removed'/'Deorbited' |

---

*Document generated: 2026-11-17 | Based on inspection of all source files. No functionality invented.*
