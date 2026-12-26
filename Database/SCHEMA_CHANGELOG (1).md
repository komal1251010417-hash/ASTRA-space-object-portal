# Schema Revision 2: Technical Review and Change Log

Files: `00_reset_database.sql` (new), `01_create_tables.sql` (revised), `er_diagram.mermaid` (revised).

**Verification performed:** revision 2 was executed on MySQL 8.0.46. All eight tables create cleanly, a second run of `01` stops with "table already exists" (non-destructive), and a test script confirmed that valid rows are accepted and the invalid cases I tried are rejected (perigee too low, apogee too high, reversed event pair, negative hours, velocity above 20 km/s, an outcome on a Planned manoeuvre, a new miss distance before execution, and the three mission-status rules). The ER diagram was compared programmatically with `information_schema`: all columns in all eight tables match. The test rows were thrown away; no sample data is part of this delivery.

All thresholds remain project-defined, not aerospace standards or validated collision probabilities.

---

## 1. Change Log

| # | Area | Change | Why |
|---|---|---|---|
| C1 | Reset | Removed `DROP DATABASE` from `01`. New `00_reset_database.sql` holds the destructive drop. `01` now uses `CREATE DATABASE IF NOT EXISTS` and plain `CREATE TABLE`. | Re-running `01` can no longer wipe a teammate's data. A rebuild is now a deliberate two-step: `00` then `01`. |
| C2 | Orbit | Replaced `chk_orbit_sma` (a > 6371) with `chk_orbit_perigee`: `a(1-e) >= 6531`, i.e. perigee altitude >= 160 km. | The old check only proved the orbit centre was above Earth's centre; an orbit with a 5 km perigee passed it. 160 km is the project floor for a sustained orbit. |
| C3 | Orbit | Added `chk_orbit_apogee`: `a(1+e) <= 126371`, i.e. apogee altitude <= 120000 km. | Keeps the data in the project scope (LEO to GEO and elliptical orbits above). Catches typos such as a missing decimal point. |
| C4 | Orbit | `chk_orbit_raan` now requires 0 <= RAAN < 360 (was <= 360). | 360 degrees equals 0 degrees; one representation only. |
| C5 | Orbit | Both new orbit checks use base columns, not the generated perigee/apogee columns. | Same result, and does not depend on checks reading generated columns. |
| C6 | Observations | `chk_obs_alt` now requires 160 <= altitude <= 120000 km; velocity capped at 20 km/s. | Observations must agree with the orbit assumptions in C2/C3. |
| C7 | Risk | `risk_assessments` redesigned: stores the three **inputs** (`miss_distance_km`, `relative_velocity_kmps`, `hours_to_tca`); `distance_score`, `velocity_score`, `time_score`, `risk_score`, `risk_level` are all **generated**. | See Section 2. Scores can no longer be typed in inconsistently, and every assessment is reproducible. |
| C8 | Risk | `fn_risk_score` (planned in the blueprint) is no longer needed. `sp_assess_event` becomes a simple insert of event_id, time and the three inputs. | The formula lives in the table definition. |
| C9 | Validation | Added range checks: miss distance 0 to 10000 km, velocity > 0 to 20 km/s, hours to approach 0 to 720, on `risk_assessments`. The same distance and velocity ranges are applied to `collision_events`. | Rejects negative, zero or impossible values. |
| C10 | Events | FKs `fk_event_primary` and `fk_event_secondary` changed from `ON UPDATE CASCADE` to `ON UPDATE RESTRICT`. | Found during testing: MySQL error 3823 forbids CASCADE actions on a column used in a CHECK (`chk_event_pair`). Surrogate IDs never change, so nothing is lost. |
| C11 | Manoeuvres | Added `chk_man_outcome` (a real outcome only when status is Executed or Failed) and `chk_man_newdist` (new miss distance only when Executed); new-distance range 0 to 10000. | Rules that involve only one row belong in CHECKs, not triggers. |
| C12 | Missions | Added `chk_mission_compdate` (completion date present exactly when Completed), `chk_mission_launch` (In Progress or Completed needs a launch date), `chk_mission_notstarted` (Proposed or Approved means 0% progress). | Same reason as C11. |
| C13 | Indexes | Dropped `idx_objects_type_status`, `idx_assess_level`, `idx_event_status`, `idx_man_status`, `idx_mission_status`. FK indexes are now declared inline and named. See Section 4. | Low-selectivity indexes on tiny tables add write cost and no benefit. |
| C14 | ER | Redrawn from the final SQL. Added the previously omitted `operators.created_at` and `avoidance_maneuvers.remarks`; the two nullable parent relationships are drawn as optional (`|o`); new risk columns; unique keys marked. | See Section 8. |
| C15 | Header | Script header now lists every project assumption (Earth radius, mu, perigee floor, apogee ceiling, ranges). | One place to read the assumptions. |

**Unchanged:** table list (eight tables), module division, surrogate keys, `parent_object_id` self-reference, the pair-order rule on events, status ENUMs, cascade/restrict choices apart from C10.

---

## 2. Risk Scoring Methodology (Request 3)

**One rule for all three factors.** Each factor has a "no concern" limit (0 points) and a "maximum concern" limit (100 points). The score is a straight-line interpolation between them, clamped to 0 to 100 and rounded to 2 decimals:

`score = clamp( 100 x (distance from no-concern limit) / (gap between the limits) , 0, 100 )`

| Factor | 0 points | 100 points | Formula |
|---|---|---|---|
| Closest approach distance d (km) | d >= 50 | d <= 1 | `100 x (50 - d) / 49` |
| Relative velocity v (km/s) | v <= 1 | v >= 14 | `100 x (v - 1) / 13` |
| Time to approach t (hours) | t >= 168 (7 days) | t <= 6 | `100 x (168 - t) / 162` |

`risk_score = 0.50 x distance_score + 0.25 x velocity_score + 0.25 x time_score`

| risk_score | Level |
|---|---|
| >= 75 | Critical |
| >= 50 and < 75 | High |
| >= 25 and < 50 | Medium |
| < 25 | Low |

**Why this design:**
- Linear interpolation is easy to explain at the viva and has no cliff edges, unlike the earlier band table (a 4.9 km miss and a 5.1 km miss no longer differ by 20 points).
- Distance has twice the weight because it is the most direct indicator; velocity and warning time share the rest equally.
- Each factor is clamped, so extreme inputs cannot push the score outside 0 to 100.

**Worked examples (verified on MySQL):**
| d (km) | v (km/s) | t (h) | Scores d / v / t | Total | Level |
|---|---|---|---|---|---|
| 5 | 10 | 12 | 91.84 / 69.23 / 96.30 | 87.30 | Critical |
| 30 | 5 | 100 | 40.82 / 30.77 / 41.98 | 38.60 | Medium |
| 60 | 0.5 | 200 | 0 / 0 / 0 | 0.00 | Low |
| 0.5 | 15 | 3 | 100 / 100 / 100 | 100.00 | Critical |

**Why inputs are stored in the assessment (C7):** a reassessment may use updated predictions. If only scores were stored, nobody could verify them later, and if inputs lived only in `collision_events`, an update there would silently contradict old scores. Storing the inputs makes each assessment self-contained. This is a deliberate time-varying snapshot, not a normalisation violation, because the values describe the assessment at a moment in time.

**Trade-off to know:** the limits (50 km, 14 km/s, 168 h, weights) are written into the table definition. Changing them means `ALTER TABLE`. A configuration table would avoid that but adds a ninth table, which I judged unnecessary for this project.

---

## 3. Rules That Need Triggers (Request 5)

Only rules that CHECK constraints cannot express are triggers: they compare several tables, or MySQL forbids a CHECK on that column. They will be written in `11_triggers.sql`; nothing is implemented yet.

### Avoidance manoeuvres (BEFORE INSERT and BEFORE UPDATE)
| Rule | Why a trigger |
|---|---|
| `object_id` must be the event's primary or secondary object. | Needs to read `collision_events`. |
| The manoeuvring object must be an Active Satellite with status In Orbit. | Needs `space_objects`. Debris and dead satellites cannot manoeuvre. |
| The event must not be Passed or Cancelled when a Planned or Approved manoeuvre is added. | Needs the event status. |
| `planned_at` must not be later than the event's `predicted_tca`. | A manoeuvre after the approach is meaningless. |
| (Optional, AFTER UPDATE) An Executed manoeuvre with outcome Successful sets the event status to Mitigated. | Keeps the two tables consistent automatically. |

Alternative considered: replace `object_id` with a role column (Primary or Secondary) so membership is guaranteed by the schema. Rejected: it makes the most common joins (manoeuvre to object) awkward, and the Active Satellite rule would still need a trigger.

### Debris-removal missions
| Rule | Why a trigger |
|---|---|
| Target must not be an Active Satellite. | Needs `space_objects`. |
| Target must have status In Orbit when a mission is created. | A removed or decayed object cannot be a target. |
| Completed, Failed and Cancelled are final: status cannot change afterwards. | Needs the old row value (OLD vs NEW). |
| `progress_percent` cannot decrease. | Needs OLD vs NEW. |
| On change to Completed: set target status to Deorbited if the method is Controlled Deorbit, otherwise Removed. | Cross-table update; the matching procedure `sp_complete_mission` wraps it in a transaction. |

### Other
| Table | Rule |
|---|---|
| `space_objects` | `parent_object_id <> object_id` (CHECK is forbidden here because the column has `ON DELETE SET NULL`). |
| `risk_assessments` | `assessed_at <= event.predicted_tca`, and `hours_to_tca` must equal the time between `assessed_at` and the event's TCA (tolerance 0.01 h). |
| `orbital_parameters`, `tracking_observations` | Epoch/observation time must not be before the object's `launch_date`. |
| `collision_events` | The pair-order rule is a CHECK, so the procedure or Flask code must order the pair with `LEAST()` and `GREATEST()` before inserting. Both objects should be In Orbit when the event is created. |

---

## 4. Index Review (Request 6)

InnoDB needs an index on every foreign-key column. It creates one automatically if none exists, and any index whose **first** column is the FK column is enough. So an explicit single-column index duplicates a UNIQUE key that already starts with that column.

| Table | Index | Verdict |
|---|---|---|
| space_objects | `idx_objects_operator`, `idx_objects_parent` | Kept; these are the FK indexes (named explicitly so nothing is hidden). |
| space_objects | `idx_objects_type_status` | Removed (low selectivity, tiny table). |
| orbital_parameters | none extra | `uq_orbit_object_epoch` already serves `object_id`. |
| tracking_observations | `idx_obs_time` | Kept; not an FK index; supports time-range queries across all objects. |
| collision_events | `idx_event_secondary` | Kept; the UNIQUE key starts with the primary column only, so the secondary FK needs its own index. |
| collision_events | `idx_event_tca` | Kept; "upcoming events" range queries. |
| collision_events | `idx_event_status` | Removed (5 values). |
| risk_assessments | `idx_assess_level` | Removed (4 values); `uq_assess_event_time` already serves `event_id`. |
| avoidance_maneuvers | `idx_man_event`, `idx_man_object` | Kept; FK indexes. `idx_man_status` removed. |
| removal_missions | `idx_mission_target`, `idx_mission_operator` | Kept; FK indexes. `idx_mission_status` removed. |

Result checked on the live schema: no two indexes share the same leading columns, and no foreign key lacks an index. Module 2's "CREATE INDEX plus EXPLAIN" demonstration can use a new index on a column such as `space_objects(object_type, status)`, so the demo still has something to create.

---

## 5. Logical Verification of the Eight Tables (Request 7)

| Relationship | Cardinality | On delete | Check result |
|---|---|---|---|
| operators to space_objects | 1 to 0..N, operator optional | RESTRICT | Correct. Debris with unknown owner stays valid. |
| space_objects to space_objects (parent) | 1 to 0..N, parent optional | SET NULL | Correct. Self-join source. Self-parent blocked by trigger. |
| space_objects to orbital_parameters | 1 to 0..N | CASCADE | Correct. Orbit rows are dependent data. |
| space_objects to tracking_observations | 1 to 0..N | CASCADE | Correct. |
| space_objects to collision_events (primary) and (secondary) | 1 to 0..N each | RESTRICT | Correct. Two FKs; pair order enforced. |
| collision_events to risk_assessments | 1 to 0..N | CASCADE | Correct. Assessments have no meaning without the event. |
| collision_events to avoidance_maneuvers | 1 to 0..N | RESTRICT | Correct. An event with manoeuvres cannot be deleted. |
| space_objects to avoidance_maneuvers | 1 to 0..N | RESTRICT | Correct, with membership rule via trigger. |
| space_objects to removal_missions | 1 to 0..N | RESTRICT | Correct. An object may be targeted by several missions over time. |
| operators to removal_missions | 1 to 0..N | RESTRICT | Correct. |

Findings: there are 11 foreign keys, no many-to-many relationship (so no junction table is needed), no circular dependency, and the creation order (operators, objects, orbits, observations, events, assessments, manoeuvres, missions) is a valid load order. Because orbit and observation rows cascade, deleting an object removes its history; in practice use `status` to retire an object rather than deleting it. Safe in the application: do not expose a Delete button for space objects.

---

## 6. ER Diagram vs SQL (Request 8)

`er_diagram.mermaid` was regenerated from the final SQL and compared programmatically: every column of every table appears in both, with no extras either way. Corrections to the first version: two missing columns (C14), optional parent relationships drawn as optional, and the new risk columns. Composite unique keys appear as comments (for example "UK with epoch_utc").

---

## 7. Blueprint Documents Affected

Section 8.6, 11, 15 and 17 of the blueprint doc still describe stored sub-scores and `fn_risk_score`. They should be updated to match C7 and C8 (inputs stored, scores generated, no scoring function). Say the word and I will update the doc.

---

## 8. Scope Check (Request 9)

Eight tables, four modules, same ownership of tables per module. No tables, features or application code were added. Sample data has not been created.

---

## 9. Revision 2.1 (added with the views and triggers)

| # | Change | Why |
|---|---|---|
| C16 | `perigee_alt_km` and `apogee_alt_km` are now `ROUND(..., 3)` in `01_create_tables.sql`. | The unrounded product had more decimals than the column holds, so every insert raised a harmless "data truncated" warning that also masked trigger error messages in tests. Stored values are unchanged. |
| C17 | `Module_3/module3_queries.sql` Q3.9 now uses six throw-away events with matching approach times. | The new assessment trigger requires `hours_to_tca` to equal the time between assessment and approach. |
| C18 | `Module_4/module4_queries.sql` Q4.6 now demonstrates the `trg_mission_au` side effect with a `SAVEPOINT`. | Completing a mission now updates the target object automatically, and rolling back to the savepoint undoes both tables. |
