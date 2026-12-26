# ASTRA – Database Documentation

> **Disclaimer:** All data is simulated. Risk scoring thresholds are project-defined (not aerospace standards). Schema version: Revision 2.1 (see `SCHEMA_CHANGELOG.md`).

---

## 1. Database Execution Order

Run SQL files in this exact sequence on a fresh MySQL 8.0.16+ server:

| Step | File | Purpose |
|---|---|---|
| 0 | `00_reset_database.sql` | Drops and recreates `orbital_debris_db` (destructive — run once) |
| 1 | `01_create_tables.sql` | Creates all 8 tables with constraints, generated columns, indexes |
| 2 | `02_common_sample_data.sql` | Shared baseline operators and objects |
| 3 | `module1_data.sql` | Objects and operators module sample data |
| 4 | `module2_data.sql` | Orbital parameters and observations sample data |
| 5 | `module3_data.sql` | Events and assessments sample data |
| 6 | `module4_data.sql` | Manoeuvres and missions sample data |
| 7 | `10_views.sql` | Creates all 6 views (requires tables and data) |
| 8 | `11_triggers.sql` | Creates all 17 triggers (run AFTER data to avoid retroactive conflicts) |
| 9 | `12_procedures.sql` | Creates all 4 stored procedures |
| 10 | `13_final_integration.sql` | Combined integration / verification script |

> **Safe re-run:** `01_create_tables.sql` uses `CREATE TABLE` (not `CREATE TABLE IF NOT EXISTS` for the main tables), so running it twice will raise "table already exists" and stop without data loss. Only `00_reset_database.sql` is destructive.

---

## 2. Tables (8 Total)

### 2.1 `operators`

Stores organisations that own or operate space objects.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `operator_id` | INT | PK, AUTO_INCREMENT | Surrogate key |
| `operator_name` | VARCHAR(120) | NOT NULL, UNIQUE | Official name |
| `operator_type` | ENUM | NOT NULL | 'Government Agency', 'Commercial', 'Military', 'Academic', 'Consortium' |
| `country` | VARCHAR(80) | NOT NULL | Country of registration |
| `contact_email` | VARCHAR(120) | NULLABLE | CHECK: must contain '@' |
| `created_at` | TIMESTAMP | DEFAULT CURRENT_TIMESTAMP | Auto-set on insert |

**Relationships:**
- Has many `space_objects` (FK: `operator_id` on `space_objects`)
- Has many `removal_missions` (FK: `operator_id` on `removal_missions`)
- DELETE: RESTRICT (cannot delete operator if they own objects or missions)

---

### 2.2 `space_objects`

Central table. All tracked objects — active satellites, inactive satellites, rocket bodies, debris.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `object_id` | INT | PK, AUTO_INCREMENT | Surrogate key |
| `object_code` | VARCHAR(20) | NOT NULL, UNIQUE | e.g., "SAT-001", "DEB-042" |
| `object_name` | VARCHAR(120) | NOT NULL | Descriptive name |
| `object_type` | ENUM | NOT NULL | 'Active Satellite', 'Inactive Satellite', 'Rocket Body', 'Debris' |
| `status` | ENUM | NOT NULL, DEFAULT 'In Orbit' | 'In Orbit', 'Decayed', 'Deorbited', 'Removed' |
| `operator_id` | INT | FK → operators, NULLABLE | NULL allowed for debris with unknown owner |
| `parent_object_id` | INT | FK → space_objects (self), NULLABLE, ON DELETE SET NULL | For fragmentation lineage |
| `launch_date` | DATE | NULLABLE | — |
| `mass_kg` | DECIMAL(10,2) | NULLABLE, CHECK > 0 | Object mass |
| `created_at` | TIMESTAMP | DEFAULT CURRENT_TIMESTAMP | — |

**Key Design Decisions:**
- No DELETE — use `status` changes instead. Deleting would cascade-delete orbits and observations.
- Self-referencing FK (`parent_object_id`) with `ON DELETE SET NULL` supports debris fragmentation trees.
- Cannot use CHECK for `parent_object_id ≠ object_id` (MySQL forbids CHECK on a SET NULL column) — enforced by trigger `trg_objects_bi` and `trg_objects_bu`.

**Trigger rules (via trg_objects_bi / trg_objects_bu):**
- Object cannot be its own parent.
- Active Satellites must have an operator and a launch date.
- Active Satellites cannot have status 'Removed'.

---

### 2.3 `orbital_parameters`

Orbital elements logged per object per epoch. Each row is a snapshot at a point in time.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `orbit_id` | INT | PK, AUTO_INCREMENT | Surrogate key |
| `object_id` | INT | FK → space_objects, NOT NULL, ON DELETE CASCADE | — |
| `epoch_utc` | DATETIME | NOT NULL | When these elements were valid |
| `semi_major_axis_km` | DECIMAL(12,3) | NOT NULL, CHECK > 6371 | Distance from Earth's centre to orbit ellipse centre |
| `eccentricity` | DECIMAL(10,8) | NOT NULL, CHECK 0 ≤ e < 1 | 0 = circular, <1 = elliptical |
| `inclination_deg` | DECIMAL(7,4) | NOT NULL, CHECK 0–180 | Orbital plane tilt |
| `raan_deg` | DECIMAL(8,4) | NULLABLE, CHECK 0 ≤ x < 360 | Right Ascension of Ascending Node |
| `arg_of_perigee_deg` | DECIMAL(8,4) | NULLABLE, CHECK 0 ≤ x < 360 | Argument of perigee |
| `mean_anomaly_deg` | DECIMAL(8,4) | NULLABLE, CHECK 0 ≤ x < 360 | Mean anomaly |
| `perigee_alt_km` | DECIMAL(12,3) | **STORED GENERATED** | `= ROUND(semi_major_axis_km*(1-eccentricity) - 6371, 3)` |
| `apogee_alt_km` | DECIMAL(12,3) | **STORED GENERATED** | `= ROUND(semi_major_axis_km*(1+eccentricity) - 6371, 3)` |
| `orbital_period_min` | DECIMAL(10,4) | **STORED GENERATED** | `= ROUND(2π × √(a³/μ) / 60, 4)` where μ = 398600.4418 km³/s² |

**Unique constraint:** `uq_orbit_object_epoch` on (`object_id`, `epoch_utc`) — one set of elements per object per epoch.  
**Trigger rules:** epoch must not be before the object's `launch_date` (trg_orbit_bi / trg_orbit_bu).  
**CHECK constraints:** `chk_orbit_perigee` (perigee ≥ 160 km), `chk_orbit_apogee` (apogee ≤ 120000 km).

> **Important:** `perigee_alt_km`, `apogee_alt_km`, `orbital_period_min` are GENERATED — **never include them in INSERT statements**.

---

### 2.4 `tracking_observations`

Ground-station sensor readings for tracked objects.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `observation_id` | INT | PK, AUTO_INCREMENT | Surrogate key |
| `object_id` | INT | FK → space_objects, NOT NULL, ON DELETE CASCADE | — |
| `observed_at` | DATETIME | NOT NULL | Observation timestamp |
| `latitude_deg` | DECIMAL(9,6) | NULLABLE, CHECK -90 to 90 | Ground track latitude |
| `longitude_deg` | DECIMAL(10,6) | NULLABLE, CHECK -180 to 180 | Ground track longitude |
| `altitude_km` | DECIMAL(10,3) | NOT NULL, CHECK 160–120000 | Observed altitude |
| `velocity_kmps` | DECIMAL(8,4) | NOT NULL, CHECK 0–20 | Relative velocity |
| `sensor_name` | VARCHAR(80) | NULLABLE | Tracking station name |

**Stored procedure `sp_log_observation`** validates that altitude is within ±50 km of the object's latest known orbit band.  
**Trigger rule:** `observed_at` must not be before the object's `launch_date`.

---

### 2.5 `collision_events`

A predicted close approach (conjunction) between two tracked objects.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `event_id` | INT | PK, AUTO_INCREMENT | Surrogate key |
| `primary_object_id` | INT | FK → space_objects, NOT NULL, ON UPDATE RESTRICT | Lower object_id of the pair |
| `secondary_object_id` | INT | FK → space_objects, NOT NULL, ON UPDATE RESTRICT | Higher object_id of the pair |
| `predicted_tca` | DATETIME | NOT NULL | Time of Closest Approach |
| `miss_distance_km` | DECIMAL(10,3) | NOT NULL, CHECK 0–10000 | Predicted closest distance |
| `relative_velocity_kmps` | DECIMAL(8,4) | NOT NULL, CHECK 0–20 | Relative speed at TCA |
| `event_status` | ENUM | NOT NULL, DEFAULT 'Predicted' | 'Predicted', 'Monitoring', 'Mitigated', 'Passed', 'Cancelled' |
| `detected_at` | DATETIME | NULLABLE | When first detected |

**Constraints:**
- `chk_event_pair`: `primary_object_id < secondary_object_id` — pair must be ordered (smaller ID first).
- `uq_event_pair_tca`: UNIQUE on (`primary_object_id`, `secondary_object_id`, `predicted_tca`) — no duplicate events for the same pair at the same time.

**Always insert events using `sp_register_event`** — it applies `LEAST()`/`GREATEST()` to auto-order the pair.

**Trigger rules:**
- Open events (Predicted, Monitoring) require both objects to be In Orbit.
- Closed events (Passed, Cancelled) cannot be reopened.

---

### 2.6 `risk_assessments`

A risk assessment snapshot for a collision event. Stores three inputs; five values are auto-computed.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `assessment_id` | INT | PK, AUTO_INCREMENT | Surrogate key |
| `event_id` | INT | FK → collision_events, NOT NULL, ON DELETE CASCADE | — |
| `assessed_at` | DATETIME | NOT NULL | When assessment was made |
| `miss_distance_km` | DECIMAL(10,3) | NOT NULL, CHECK 0–10000 | Assessment-time prediction |
| `relative_velocity_kmps` | DECIMAL(8,4) | NOT NULL, CHECK 0–20 | Assessment-time velocity |
| `hours_to_tca` | DECIMAL(8,4) | NOT NULL, CHECK 0–720 | Time from assessment to TCA |
| `distance_score` | DECIMAL(6,2) | **STORED GENERATED** | `CLAMP(100×(50−d)/49, 0, 100)` |
| `velocity_score` | DECIMAL(6,2) | **STORED GENERATED** | `CLAMP(100×(v−1)/13, 0, 100)` |
| `time_score` | DECIMAL(6,2) | **STORED GENERATED** | `CLAMP(100×(168−t)/162, 0, 100)` |
| `risk_score` | DECIMAL(6,2) | **STORED GENERATED** | `0.50×dist + 0.25×vel + 0.25×time` |
| `risk_level` | VARCHAR(10) | **STORED GENERATED** | 'Critical'(≥75) / 'High'(≥50) / 'Medium'(≥25) / 'Low' |

**Risk Scoring Formula (project-defined — NOT an aerospace standard):**

| Factor | 0 points (safe) | 100 points (maximum danger) | Formula |
|---|---|---|---|
| Miss distance d (km) | d ≥ 50 km | d ≤ 1 km | `100 × (50 − d) / 49` |
| Relative velocity v (km/s) | v ≤ 1 km/s | v ≥ 14 km/s | `100 × (v − 1) / 13` |
| Time to approach t (hours) | t ≥ 168 h | t ≤ 6 h | `100 × (168 − t) / 162` |

`risk_score = 0.50 × distance_score + 0.25 × velocity_score + 0.25 × time_score`

**Trigger rules (trg_assess_bi / trg_assess_bu):**
- `assessed_at` must not be after the event's `predicted_tca`.
- `hours_to_tca` must equal `TIMESTAMPDIFF(SECOND, assessed_at, predicted_tca) / 3600` within ±0.01 h tolerance.

> **Always create assessments using `sp_assess_event`** — it validates timing and computes `hours_to_tca`.

---

### 2.7 `avoidance_maneuvers`

A planned or executed collision avoidance burn by an active satellite.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `maneuver_id` | INT | PK, AUTO_INCREMENT | — |
| `event_id` | INT | FK → collision_events, NOT NULL, ON DELETE RESTRICT | — |
| `object_id` | INT | FK → space_objects, NOT NULL, ON DELETE RESTRICT | Must be a primary or secondary object of the event |
| `planned_at` | DATETIME | NOT NULL | Scheduled burn time |
| `delta_v_mps` | DECIMAL(10,4) | NOT NULL, CHECK > 0 | Velocity change in m/s |
| `fuel_used_kg` | DECIMAL(10,3) | NULLABLE, CHECK ≥ 0 | Fuel consumed |
| `new_miss_distance_km` | DECIMAL(10,3) | NULLABLE, CHECK 0–10000 | Achieved miss distance |
| `maneuver_status` | ENUM | NOT NULL | 'Planned', 'Approved', 'Executed', 'Failed', 'Cancelled' |
| `outcome` | ENUM | NULLABLE | 'Successful', 'Partial', 'Failed' |
| `remarks` | TEXT | NULLABLE | Free text notes |

**CHECK constraints:**
- `chk_man_outcome`: outcome only allowed when status is Executed or Failed.
- `chk_man_newdist`: new_miss_distance_km only allowed when Executed.

**Trigger rules (trg_maneuver_bi / trg_maneuver_bu):**
- `object_id` must be a primary or secondary object of the referenced event.
- Object must be an Active Satellite with status In Orbit (for Planned/Approved status).
- `planned_at` must be before the event's TCA.
- Event must be open (Predicted or Monitoring) for new Planned/Approved manoeuvres.

**AFTER trigger (trg_maneuver_ai / trg_maneuver_au):**
When a manoeuvre becomes Executed + Successful, the linked event's `event_status` is automatically set to 'Mitigated'.

---

### 2.8 `removal_missions`

A debris removal mission targeting a non-satellite object.

| Column | Type | Constraints | Notes |
|---|---|---|---|
| `mission_id` | INT | PK, AUTO_INCREMENT | — |
| `mission_name` | VARCHAR(120) | NOT NULL | Descriptive name |
| `target_object_id` | INT | FK → space_objects, NOT NULL, ON DELETE RESTRICT | Must NOT be an Active Satellite |
| `operator_id` | INT | FK → operators, NOT NULL, ON DELETE RESTRICT | Conducting agency |
| `removal_method` | ENUM | NOT NULL | 'Robotic Arm', 'Net Capture', 'Harpoon', 'Drag Augmentation', 'Controlled Deorbit' |
| `launch_date` | DATE | NULLABLE | CHECK: required when In Progress or Completed |
| `completion_date` | DATE | NULLABLE | CHECK: present exactly when Completed |
| `mission_status` | ENUM | NOT NULL, DEFAULT 'Proposed' | 'Proposed', 'Approved', 'In Progress', 'Completed', 'Failed', 'Cancelled' |
| `progress_percent` | DECIMAL(5,2) | NOT NULL, DEFAULT 0, CHECK 0–100 | CHECK: 0% when Proposed or Approved |

**Trigger rules (trg_mission_bi / trg_mission_bu / trg_mission_au):**
- Target must not be an Active Satellite.
- Target must be In Orbit when mission is open (Proposed, Approved, In Progress).
- Completed, Failed, and Cancelled missions cannot change status.
- `progress_percent` cannot decrease.
- **AFTER UPDATE:** when a mission becomes Completed, the target object's status is automatically set to 'Removed' (or 'Deorbited' for Controlled Deorbit method).

---

## 3. Views (6 Total)

### `v_object_overview`
**Purpose:** Join `space_objects` with `operators` and the parent object for a convenient list view.

```sql
SELECT so.*, o.operator_name, o.country,
       p.object_code AS parent_code
FROM   space_objects so
LEFT   JOIN operators     o ON o.operator_id   = so.operator_id
LEFT   JOIN space_objects p ON p.object_id     = so.parent_object_id
```
**Used by:** Objects list page, Operators detail page.

---

### `v_latest_orbit`
**Purpose:** Latest orbital parameters per object (most recent epoch), plus an `orbit_regime` label.

```sql
SELECT op.*, so.object_code, so.object_name, so.object_type, so.status,
       CASE
         WHEN perigee_alt_km < 2000 THEN 'LEO'
         WHEN perigee_alt_km < 35000 THEN 'MEO'
         WHEN ABS(perigee_alt_km - 35786) < 500 THEN 'GEO'
         ELSE 'HEO'
       END AS orbit_regime
FROM   orbital_parameters op
JOIN   space_objects so ON so.object_id = op.object_id
WHERE  op.orbit_id = (
    SELECT MAX(orbit_id) FROM orbital_parameters
    WHERE object_id = op.object_id
)
```
**Key technique:** Correlated subquery to get the latest row per object.  
**Used by:** Object detail page (latest orbit card).

---

### `v_event_risk_latest`
**Purpose:** Each collision event with its latest risk assessment (most recent `assessment_id`).

```sql
SELECT ce.*, so1.object_code AS primary_code,  so2.object_code AS secondary_code,
       ra.risk_score, ra.risk_level, ra.assessed_at,
       ra.distance_score, ra.velocity_score, ra.time_score,
       ra.miss_distance_km AS assessed_miss_km,
       ra.relative_velocity_kmps AS assessed_velocity_kmps
FROM   collision_events ce
JOIN   space_objects so1 ON so1.object_id = ce.primary_object_id
JOIN   space_objects so2 ON so2.object_id = ce.secondary_object_id
LEFT   JOIN risk_assessments ra ON ra.assessment_id = (
    SELECT MAX(assessment_id) FROM risk_assessments
    WHERE event_id = ce.event_id
)
```
**Key technique:** Correlated subquery for latest-per-group.  
**Used by:** Events list, dashboard critical events, dashboard upcoming events.

---

### `v_operator_risk_summary`
**Purpose:** Per-operator summary of objects owned and open event counts, using a CTE.

```sql
WITH involved AS (
    SELECT ce.event_id, ce.event_status,
           COALESCE(s1.operator_id, s2.operator_id) AS operator_id,
           ...
    FROM   collision_events ce
    JOIN   space_objects s1 ON s1.object_id = ce.primary_object_id
    JOIN   space_objects s2 ON s2.object_id = ce.secondary_object_id
    WHERE  ce.event_status IN ('Predicted', 'Monitoring')
)
SELECT o.operator_id, o.operator_name, o.country,
       COUNT(DISTINCT so.object_id)                                     AS objects_owned,
       COUNT(DISTINCT i.event_id)                                       AS open_events,
       COUNT(DISTINCT CASE WHEN ra.risk_level = 'Critical'
             THEN i.event_id END)                                       AS critical_open_events,
       COUNT(DISTINCT CASE WHEN ra.risk_level = 'High'
             THEN i.event_id END)                                       AS high_open_events
FROM   operators o
LEFT   JOIN space_objects so ON so.operator_id = o.operator_id
LEFT   JOIN involved i       ON i.operator_id  = o.operator_id
LEFT   JOIN risk_assessments ra ON ...
GROUP  BY o.operator_id, o.operator_name, o.country
```
**Key techniques:** CTE (`WITH`), conditional aggregation (`COUNT(DISTINCT CASE WHEN ...)`).  
**Columns returned:** `operator_id`, `operator_name`, `country`, `objects_owned`, `open_events`, `critical_open_events`, `high_open_events`  
**Used by:** Operators list page, Operators detail page.

> **Note:** `avg_risk_score` is NOT a column in this view. The operators list template references `high_open_events` in the last visible column (labelled "Avg Risk" in an older template version — this was corrected to match actual view columns).

---

### `v_mission_progress`
**Purpose:** Missions joined with target object and operator for display.

```sql
SELECT rm.*, so.object_code AS target_code, so.object_name AS target_name,
       so.object_type AS target_type, o.operator_name
FROM   removal_missions rm
JOIN   space_objects so ON so.object_id = rm.target_object_id
JOIN   operators     o  ON o.operator_id = rm.operator_id
```
**Used by:** Missions list and detail pages, dashboard active missions.

---

### `v_dashboard_kpis`
**Purpose:** Returns a single row of 11 scalar KPI values for the dashboard summary cards.

```sql
SELECT
  (SELECT COUNT(*) FROM space_objects)                                 AS total_objects,
  (SELECT COUNT(*) FROM space_objects WHERE status = 'In Orbit')      AS objects_in_orbit,
  (SELECT COUNT(*) FROM space_objects WHERE object_type='Active Satellite' AND status='In Orbit') AS active_satellites,
  (SELECT COUNT(*) FROM space_objects WHERE object_type='Debris' AND status='In Orbit')          AS debris_in_orbit,
  (SELECT COUNT(*) FROM collision_events WHERE event_status IN ('Predicted','Monitoring'))        AS open_events,
  (SELECT COUNT(*) FROM v_event_risk_latest WHERE risk_level='Critical' AND event_status IN ('Predicted','Monitoring')) AS critical_open_events,
  (SELECT COUNT(*) FROM v_event_risk_latest WHERE risk_level='High'     AND event_status IN ('Predicted','Monitoring')) AS high_open_events,
  (SELECT COUNT(*) FROM v_event_risk_latest WHERE risk_level IS NULL    AND event_status IN ('Predicted','Monitoring')) AS unassessed_open_events,
  (SELECT COUNT(*) FROM avoidance_maneuvers WHERE maneuver_status IN ('Planned','Approved'))      AS pending_maneuvers,
  (SELECT COUNT(*) FROM removal_missions WHERE mission_status = 'In Progress')                    AS missions_in_progress,
  (SELECT COUNT(*) FROM removal_missions WHERE mission_status = 'Completed')                      AS missions_completed
```
**Key technique:** Scalar subqueries in SELECT.

---

## 4. Stored Procedures (4 Total)

### `sp_register_event(p_obj_a, p_obj_b, p_tca, p_miss, p_vel, p_detected, OUT p_event_id)`

**Purpose:** Register a new conjunction event, automatically ordering the object pair.

**Logic:**
1. Apply `LEAST(p_obj_a, p_obj_b)` as primary, `GREATEST(...)` as secondary.
2. Validate both objects exist (SIGNAL SQLSTATE '45000' if not).
3. INSERT into `collision_events`.
4. Set `p_event_id` OUT parameter to `LAST_INSERT_ID()`.

**Flask call:**
```python
new_id = call_proc('sp_register_event', [
    int(obj_a), int(obj_b), tca, float(miss), float(vel), detected, 0
])
```

---

### `sp_assess_event(p_event_id, p_assessed_at, p_miss, p_vel, OUT p_assessment_id)`

**Purpose:** Add a risk assessment for an open event.

**Logic:**
1. Fetch `predicted_tca` for the event.
2. Validate event exists and is open (Predicted or Monitoring).
3. Compute `hours_to_tca = TIMESTAMPDIFF(SECOND, p_assessed_at, predicted_tca) / 3600`.
4. Validate 0 ≤ hours_to_tca ≤ 720 (the trigger also checks this).
5. INSERT into `risk_assessments` (scores auto-generated by MySQL).
6. Set `p_assessment_id` OUT parameter.

**Note:** `risk_score` and `risk_level` are STORED GENERATED columns — the INSERT statement does **not** include them.

---

### `sp_log_observation(p_object_id, p_observed_at, p_lat, p_lon, p_alt, p_vel, p_sensor, OUT p_obs_id)`

**Purpose:** Log a tracking observation with altitude plausibility validation.

**Logic:**
1. Validate object exists and has status 'In Orbit'.
2. Fetch latest orbit's perigee and apogee from `v_latest_orbit`.
3. If latest orbit exists: validate that `p_alt` is within `[perigee − 50, apogee + 50]` km.
4. INSERT into `tracking_observations`.
5. Set `p_obs_id` OUT parameter.

---

### `sp_complete_mission(p_mission_id, p_completion_date)`

**Purpose:** Mark a removal mission as Completed and update the target object's status.

**Logic (uses explicit TRANSACTION):**
```sql
START TRANSACTION;
-- Lock the mission row
SELECT * FROM removal_missions WHERE mission_id = p_mission_id FOR UPDATE;
-- Validate mission is In Progress
-- Set mission_status = 'Completed', completion_date = p_completion_date
-- The trg_mission_au AFTER UPDATE trigger auto-sets target object status
COMMIT;
-- EXIT HANDLER for SQLSTATE calls ROLLBACK on any error
```

**Key features:**
- `FOR UPDATE` row locking prevents concurrent updates.
- `EXIT HANDLER FOR SQLSTATE '45000'` catches errors and rolls back.
- The `trg_mission_au` trigger performs the cascade: target object → 'Removed' or 'Deorbited'.

---

## 5. Triggers (17 Total)

| Trigger | Table | Timing | Event | Rule Enforced |
|---|---|---|---|---|
| `trg_objects_bi` | space_objects | BEFORE | INSERT | No self-parent; Active Satellite needs operator + launch date; can't be Removed |
| `trg_objects_bu` | space_objects | BEFORE | UPDATE | Same rules as above |
| `trg_orbit_bi` | orbital_parameters | BEFORE | INSERT | Epoch must be ≥ object's launch_date |
| `trg_orbit_bu` | orbital_parameters | BEFORE | UPDATE | Same as above |
| `trg_obs_bi` | tracking_observations | BEFORE | INSERT | Observation time must be ≥ launch_date |
| `trg_obs_bu` | tracking_observations | BEFORE | UPDATE | Same as above |
| `trg_event_bi` | collision_events | BEFORE | INSERT | Open events need both objects In Orbit |
| `trg_event_bu` | collision_events | BEFORE | UPDATE | Closed events (Passed, Cancelled) cannot be reopened |
| `trg_assess_bi` | risk_assessments | BEFORE | INSERT | assessed_at ≤ TCA; hours_to_tca must match (±0.01 h) |
| `trg_assess_bu` | risk_assessments | BEFORE | UPDATE | Same as above |
| `trg_maneuver_bi` | avoidance_maneuvers | BEFORE | INSERT | object_id ∈ event pair; Active Satellite; In Orbit; planned_at < TCA; event must be open |
| `trg_maneuver_bu` | avoidance_maneuvers | BEFORE | UPDATE | Same as above |
| `trg_maneuver_ai` | avoidance_maneuvers | AFTER | INSERT | Executed + Successful → event status = 'Mitigated' |
| `trg_maneuver_au` | avoidance_maneuvers | AFTER | UPDATE | Same (only fires when status/outcome actually changed) |
| `trg_mission_bi` | removal_missions | BEFORE | INSERT | Target not an Active Satellite; target must be In Orbit for open missions |
| `trg_mission_bu` | removal_missions | BEFORE | UPDATE | Final statuses locked; progress can't decrease; target rules |
| `trg_mission_au` | removal_missions | AFTER | UPDATE | On Completed: set target → 'Removed' or 'Deorbited' |

**All trigger errors** use `SIGNAL SQLSTATE '45000'` with a readable `MESSAGE_TEXT`. Flask catches these as `mysql.connector.errors.DatabaseError` and displays `e.msg` to the user.

---

## 6. Indexes

| Table | Index Name | Columns | Purpose |
|---|---|---|---|
| space_objects | `idx_objects_operator` | operator_id | FK index |
| space_objects | `idx_objects_parent` | parent_object_id | FK index (self-join) |
| tracking_observations | `idx_obs_time` | observed_at | Time-range queries |
| collision_events | `idx_event_secondary` | secondary_object_id | FK index (not covered by UNIQUE) |
| collision_events | `idx_event_tca` | predicted_tca | Upcoming-events range queries |
| avoidance_maneuvers | `idx_man_event` | event_id | FK index |
| avoidance_maneuvers | `idx_man_object` | object_id | FK index |
| removal_missions | `idx_mission_target` | target_object_id | FK index |
| removal_missions | `idx_mission_operator` | operator_id | FK index |

**Removed indexes (Revision 2 — low-selectivity):** `idx_objects_type_status`, `idx_assess_level`, `idx_event_status`, `idx_man_status`, `idx_mission_status`.

---

## 7. Generated Columns Summary

| Table | Column | Type | Formula |
|---|---|---|---|
| orbital_parameters | `perigee_alt_km` | STORED | `ROUND(a×(1−e) − 6371, 3)` |
| orbital_parameters | `apogee_alt_km` | STORED | `ROUND(a×(1+e) − 6371, 3)` |
| orbital_parameters | `orbital_period_min` | STORED | `ROUND(2π×√(a³/398600.4418)/60, 4)` |
| risk_assessments | `distance_score` | STORED | `CLAMP(100×(50−d)/49, 0, 100)` |
| risk_assessments | `velocity_score` | STORED | `CLAMP(100×(v−1)/13, 0, 100)` |
| risk_assessments | `time_score` | STORED | `CLAMP(100×(168−t)/162, 0, 100)` |
| risk_assessments | `risk_score` | STORED | `0.50×dist + 0.25×vel + 0.25×time` |
| risk_assessments | `risk_level` | STORED | CASE: Critical/High/Medium/Low |

---

## 8. Entity-Relationship Diagram

```mermaid
erDiagram
    operators {
        int operator_id PK
        varchar operator_name
        enum operator_type
        varchar country
        varchar contact_email
        timestamp created_at
    }
    space_objects {
        int object_id PK
        varchar object_code
        varchar object_name
        enum object_type
        enum status
        int operator_id FK
        int parent_object_id FK
        date launch_date
        decimal mass_kg
    }
    orbital_parameters {
        int orbit_id PK
        int object_id FK
        datetime epoch_utc
        decimal semi_major_axis_km
        decimal eccentricity
        decimal inclination_deg
        decimal raan_deg
        decimal perigee_alt_km
        decimal apogee_alt_km
        decimal orbital_period_min
    }
    tracking_observations {
        int observation_id PK
        int object_id FK
        datetime observed_at
        decimal latitude_deg
        decimal longitude_deg
        decimal altitude_km
        decimal velocity_kmps
        varchar sensor_name
    }
    collision_events {
        int event_id PK
        int primary_object_id FK
        int secondary_object_id FK
        datetime predicted_tca
        decimal miss_distance_km
        decimal relative_velocity_kmps
        enum event_status
        datetime detected_at
    }
    risk_assessments {
        int assessment_id PK
        int event_id FK
        datetime assessed_at
        decimal miss_distance_km
        decimal relative_velocity_kmps
        decimal hours_to_tca
        decimal distance_score
        decimal velocity_score
        decimal time_score
        decimal risk_score
        varchar risk_level
    }
    avoidance_maneuvers {
        int maneuver_id PK
        int event_id FK
        int object_id FK
        datetime planned_at
        decimal delta_v_mps
        decimal fuel_used_kg
        decimal new_miss_distance_km
        enum maneuver_status
        enum outcome
        text remarks
    }
    removal_missions {
        int mission_id PK
        varchar mission_name
        int target_object_id FK
        int operator_id FK
        enum removal_method
        date launch_date
        date completion_date
        enum mission_status
        decimal progress_percent
    }

    operators ||--o{ space_objects : "owns"
    operators ||--o{ removal_missions : "conducts"
    space_objects ||--o{ space_objects : "parent of"
    space_objects ||--o{ orbital_parameters : "has"
    space_objects ||--o{ tracking_observations : "observed as"
    space_objects ||--o{ collision_events : "primary in"
    space_objects ||--o{ collision_events : "secondary in"
    space_objects ||--o{ avoidance_maneuvers : "manoeuvres"
    space_objects ||--o{ removal_missions : "targeted by"
    collision_events ||--o{ risk_assessments : "assessed by"
    collision_events ||--o{ avoidance_maneuvers : "mitigated by"
```

---

## 9. Referential Integrity Summary

| Relationship | Cardinality | On Delete |
|---|---|---|
| operators → space_objects | 1 to 0..N | RESTRICT |
| operators → removal_missions | 1 to 0..N | RESTRICT |
| space_objects → space_objects (parent) | 1 to 0..N | SET NULL |
| space_objects → orbital_parameters | 1 to 0..N | CASCADE |
| space_objects → tracking_observations | 1 to 0..N | CASCADE |
| space_objects → collision_events (primary) | 1 to 0..N | RESTRICT |
| space_objects → collision_events (secondary) | 1 to 0..N | RESTRICT |
| space_objects → avoidance_maneuvers | 1 to 0..N | RESTRICT |
| space_objects → removal_missions | 1 to 0..N | RESTRICT |
| collision_events → risk_assessments | 1 to 0..N | CASCADE |
| collision_events → avoidance_maneuvers | 1 to 0..N | RESTRICT |

**Total foreign keys:** 11 | **Many-to-many relationships:** 0 (no junction tables needed)

---

*Document generated: 2026-11-17 | Schema: Revision 2.1 | Verified against source SQL files.*
