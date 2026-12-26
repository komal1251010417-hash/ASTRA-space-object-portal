# ASTRA – Viva Preparation Guide

> **Data Disclaimer:** All orbital data is simulated. Risk thresholds are project-defined (not aerospace standards). Use this guide alongside the actual source files for revision.

---

## 1. Project Introduction (2–3 Sentences)

ASTRA (Advanced Space Tracking and Risk Assessment) is a full-stack web application that simulates an orbital collision and space debris management system. It is built with Python Flask and MySQL 8.0, covering all stages from registering space objects and their orbital parameters to assessing collision risk, planning avoidance manoeuvres, and managing debris removal missions. The database applies advanced SQL concepts including views, stored procedures, triggers, generated columns, CTEs, and explicit transactions.

---

## 2. Objectives Summary

| # | Objective |
|---|---|
| 1 | 8-table normalised relational database (MySQL 8.0) |
| 2 | Advanced SQL: views, stored procedures, triggers, generated columns, CTEs, transactions |
| 3 | Quantitative risk scoring using stored generated columns |
| 4 | Python Flask web app with Blueprints and Jinja2 |
| 5 | CRUD for all major entities |
| 6 | Live KPI dashboard with Chart.js analytics |
| 7 | Simulated orbital canvas visualisation (HTML5 Canvas) |

---

## 3. Architecture Explanation

```
Browser (HTML/CSS/JS + Bootstrap + Chart.js)
        ↕  HTTP (port 8080)
Flask Application (Python 3.10+)
  ├── App Factory (create_app)
  ├── 10 Blueprints (one per module)
  ├── Jinja2 Templates (server-side rendering)
  ├── db.py helpers: query(), execute(), call_proc()
  └── MySQL Connection (mysql-connector-python, autocommit=True)
        ↕
MySQL 8.0 Database (orbital_debris_db)
  ├── 8 Tables
  ├── 6 Views
  ├── 17 Triggers
  ├── 4 Stored Procedures
  └── 8 Generated Columns
```

**Flask Blueprints:** Each module (operators, objects, orbits, observations, events, assessments, manoeuvres, missions) is an independent Blueprint registered at a URL prefix. This separates routing logic into manageable files.

---

## 4. Database Design and ER Explanation

**8 tables, 11 foreign keys, 0 many-to-many relationships.**

The tables follow a logical dependency chain:
- `operators` ← own → `space_objects` ← have → `orbital_parameters` and `tracking_observations`
- Two `space_objects` ← pair → `collision_events` ← assessed by → `risk_assessments`
- `collision_events` ← mitigated by → `avoidance_maneuvers`
- `space_objects` ← targeted by → `removal_missions`

**Self-referencing FK:** `space_objects.parent_object_id` supports fragmentation lineage (a debris cloud's parent explosion).

**Key design rule:** No hard-delete on space objects — use `status` changes (Decayed, Deorbited, Removed) to preserve historical FK references.

---

## 5. Module-Wise Explanation

### Module 1: Objects & Operators
- Operators: 5 ENUM types, email CHECK constraint, FK-restricted deletion.
- Space Objects: 4 ENUM types, 4 ENUM statuses, self-referencing parent FK, mass CHECK > 0.
- Flask: Register (POST → INSERT), view list with filter, view detail, edit status.

### Module 2: Orbits & Observations
- Orbital Parameters: 6 classical elements + 3 STORED GENERATED columns (perigee/apogee/period).
- Observations: altitude/velocity range CHECKs; `sp_log_observation` validates altitude plausibility.
- Triggers enforce epoch/observed_at ≥ object's launch_date.

### Module 3: Events & Assessments
- Events: pair-order CHECK (primary_id < secondary_id); UNIQUE on (pair, TCA); 5 ENUM statuses.
- Assessments: 3 inputs stored; 5 scores GENERATED; risk formula enforced by DB definition.
- `sp_register_event`: auto-orders pair with LEAST/GREATEST.
- `sp_assess_event`: computes hours_to_tca, inserts assessment (scores auto-computed).

### Module 4: Manoeuvres & Missions
- Avoidance Manoeuvres: object must belong to event pair; AFTER trigger auto-closes events.
- Removal Missions: target cannot be Active Satellite; AFTER trigger sets object to Removed/Deorbited.
- `sp_complete_mission`: uses explicit TRANSACTION with FOR UPDATE and EXIT HANDLER.

---

## 6. Important SQL Constructs

### View with CTE (v_operator_risk_summary)
```sql
WITH involved AS (
    SELECT ce.event_id, ce.event_status,
           COALESCE(s1.operator_id, s2.operator_id) AS operator_id
    FROM   collision_events ce
    JOIN   space_objects s1 ON s1.object_id = ce.primary_object_id
    JOIN   space_objects s2 ON s2.object_id = ce.secondary_object_id
    WHERE  ce.event_status IN ('Predicted','Monitoring')
)
SELECT o.operator_id,
       COUNT(DISTINCT i.event_id) AS open_events,
       COUNT(DISTINCT CASE WHEN ra.risk_level = 'Critical' THEN i.event_id END) AS critical_open_events
FROM   operators o
LEFT   JOIN involved i ON i.operator_id = o.operator_id
...
GROUP  BY o.operator_id
```

### Correlated Subquery (v_latest_orbit)
```sql
WHERE op.orbit_id = (
    SELECT MAX(orbit_id) FROM orbital_parameters
    WHERE object_id = op.object_id
)
```

### Generated Column (risk_assessments)
```sql
risk_score DECIMAL(6,2) GENERATED ALWAYS AS (
    ROUND(
        0.50 * LEAST(100, GREATEST(0, 100*(50 - miss_distance_km)/49))
      + 0.25 * LEAST(100, GREATEST(0, 100*(relative_velocity_kmps - 1)/13))
      + 0.25 * LEAST(100, GREATEST(0, 100*(168 - hours_to_tca)/162))
    , 2)
) STORED
```

### Transaction in Stored Procedure (sp_complete_mission)
```sql
DECLARE EXIT HANDLER FOR SQLSTATE '45000'
BEGIN ROLLBACK; RESIGNAL; END;

START TRANSACTION;
SELECT * FROM removal_missions WHERE mission_id = p_mission_id FOR UPDATE;
-- validation...
UPDATE removal_missions SET mission_status='Completed', completion_date=p_completion_date
WHERE  mission_id = p_mission_id;
COMMIT;
```

### Trigger with Cross-Table Update (trg_maneuver_au)
```sql
IF NEW.maneuver_status = 'Executed' AND NEW.outcome = 'Successful'
   AND (OLD.maneuver_status <> 'Executed' OR OLD.outcome <> 'Successful') THEN
    UPDATE collision_events SET event_status = 'Mitigated'
    WHERE  event_id = NEW.event_id AND event_status IN ('Predicted','Monitoring');
END IF;
```

---

## 7. DBMS Concepts Used

| Concept | Level | Location |
|---|---|---|
| **Views** | Intermediate | `10_views.sql` — 6 views |
| **Stored Procedures** | Advanced | `12_procedures.sql` — 4 procedures |
| **Triggers** | Advanced | `11_triggers.sql` — 17 triggers |
| **Generated/Computed Columns** | Advanced | `orbital_parameters` (3), `risk_assessments` (5) |
| **CTE (Common Table Expression)** | Advanced | `v_operator_risk_summary` |
| **Correlated Subqueries** | Advanced | `v_latest_orbit`, `v_event_risk_latest` |
| **Explicit TRANSACTION / COMMIT / ROLLBACK** | Advanced | `sp_complete_mission` |
| **FOR UPDATE row locking** | Advanced | `sp_complete_mission` |
| **SIGNAL SQLSTATE custom errors** | Advanced | All 4 procedures + all BEFORE triggers |
| **EXIT HANDLER** | Advanced | `sp_complete_mission` |
| **Conditional Aggregation** | Intermediate | `v_operator_risk_summary` (COUNT CASE WHEN) |
| **CHECK Constraints** | Intermediate | Multiple tables |
| **ENUM Data Types** | Basic | `operators`, `space_objects`, `collision_events`, `avoidance_maneuvers`, `removal_missions` |
| **Composite UNIQUE Constraints** | Intermediate | `uq_orbit_object_epoch`, `uq_event_pair_tca` |
| **Self-Referencing FK** | Intermediate | `space_objects.parent_object_id` |
| **ON DELETE CASCADE / RESTRICT / SET NULL** | Intermediate | Multiple FKs |
| **LEFT JOIN** | Basic | Multiple views |
| **INNER JOIN** | Basic | Multiple views and routes |
| **GROUP BY + COUNT(DISTINCT ...)** | Intermediate | `v_operator_risk_summary` |
| **Scalar Subqueries in SELECT** | Intermediate | `v_dashboard_kpis` |
| **LEAST() / GREATEST()** | Basic | `sp_register_event`, risk formulas |
| **AUTO_INCREMENT** | Basic | All 8 tables |

---

## 8. 30 Likely Viva Questions & Answers

### Project & Architecture

**Q1. What does ASTRA stand for and what does it do?**
ASTRA stands for Advanced Space Tracking and Risk Assessment. It is a Flask + MySQL web application that tracks space objects, assesses collision risk between them, plans avoidance manoeuvres, and manages debris removal missions. All data is simulated for academic purposes.

**Q2. Why did you choose Flask and not Django?**
Flask is a micro-framework that lets you control every component. Since this project needed direct SQL (no ORM), a lightweight framework fit better. Django's ORM would add abstraction that conflicts with writing raw SQL for demonstration purposes.

**Q3. What is the application factory pattern?**
Instead of creating the Flask `app` object at module level, it is created inside a `create_app()` function. This allows the app to be configured differently for testing vs production, and avoids circular import problems when blueprints import from the app package.

**Q4. What are Flask Blueprints and why did you use 10 of them?**
A Blueprint is a collection of routes, templates, and static files that can be registered on the main app with a URL prefix. Using one Blueprint per module (operators, objects, events, etc.) keeps the code organised and makes each module independently maintainable. 10 Blueprints matches the 10 logical sections of the application.

**Q5. What is `autocommit=True` in db.py and why is it used?**
With `autocommit=True`, every DML statement (INSERT/UPDATE/DELETE) is committed immediately without needing an explicit `COMMIT`. This suits read-heavy form-submit workflows. The exception is `sp_complete_mission`, which manages its own transaction explicitly.

---

### Database Design

**Q6. Why are there 8 tables and not more or fewer?**
8 tables cover all the domain entities: operators, space objects, orbital parameters, observations, events, assessments, manoeuvres, and missions. No many-to-many relationship required a junction table. Adding fewer tables would violate normalisation (e.g., putting orbit data in the objects table creates repeating groups).

**Q7. Explain the self-referencing foreign key in space_objects.**
`parent_object_id` references `object_id` in the same table. This models debris fragmentation: when a satellite explodes, the resulting debris objects have the original object as their `parent_object_id`. `ON DELETE SET NULL` means if a parent object is deleted, the children's reference is nullified rather than also being deleted.

**Q8. Why is `ON UPDATE RESTRICT` used for the event-object FKs?**
MySQL 8.0 error 3823 forbids `ON UPDATE CASCADE` on a column that participates in a CHECK constraint (`chk_event_pair` checks `primary_object_id < secondary_object_id`). Since surrogate PKs never change anyway, `RESTRICT` has no practical effect but is required for the schema to compile.

**Q9. What is the pair-order rule in collision_events?**
`chk_event_pair`: `primary_object_id < secondary_object_id`. This prevents duplicate events where the same two objects appear in both orders. The stored procedure `sp_register_event` applies `LEAST()`/`GREATEST()` to automatically enforce the order regardless of which object the user picks first.

**Q10. Why is there no Delete button for space objects?**
Deleting a space object cascades to delete all its orbital parameters and observations — historical data would be lost. Instead, the system uses status changes (Decayed, Deorbited, Removed) to retire objects while preserving their history. Soft-delete via status is a deliberate design decision documented in the README.

---

### Views

**Q11. What is a view and how many do you have?**
A view is a saved SELECT query that can be queried like a table. ASTRA has 6 views: `v_object_overview`, `v_latest_orbit`, `v_event_risk_latest`, `v_operator_risk_summary`, `v_mission_progress`, and `v_dashboard_kpis`.

**Q12. How does `v_latest_orbit` get the most recent orbit per object?**
It uses a correlated subquery: `WHERE op.orbit_id = (SELECT MAX(orbit_id) FROM orbital_parameters WHERE object_id = op.object_id)`. For each row of `orbital_parameters`, the subquery checks whether its `orbit_id` is the maximum for that object — keeping only the most recent entry.

**Q13. What is a CTE and where do you use it?**
A CTE (Common Table Expression) is a named temporary result set defined with `WITH name AS (SELECT ...)`. It is used in `v_operator_risk_summary` to first collect all open events and their involved operators (the `involved` CTE), then join that result back to the operators table for aggregation. CTEs improve readability compared to nested subqueries.

**Q14. How does `v_dashboard_kpis` work?**
It returns a single row using scalar subqueries in the SELECT list. Each KPI (e.g., `active_satellites`, `open_events`) is computed by an independent `(SELECT COUNT(*) FROM ... WHERE ...)` subquery. This avoids JOINs between unrelated tables and returns all 11 KPIs in one database round-trip.

**Q15. What is conditional aggregation and where do you use it?**
Conditional aggregation computes aggregate values on a subset of rows using `COUNT(CASE WHEN condition THEN column END)`. In `v_operator_risk_summary`, it counts `critical_open_events` and `high_open_events` per operator in a single GROUP BY query without needing separate queries per risk level.

---

### Generated Columns

**Q16. What are stored generated columns and where are they used?**
A stored generated column computes its value from other columns in the same row using a formula defined in the table schema (`GENERATED ALWAYS AS (...) STORED`). The value is physically stored and updated automatically on INSERT/UPDATE. ASTRA uses 3 in `orbital_parameters` (perigee, apogee, period) and 5 in `risk_assessments` (3 component scores + risk_score + risk_level).

**Q17. Why can you never include perigee_alt_km in an INSERT statement?**
Generated columns are computed by MySQL from other column values. Including them in an INSERT or UPDATE raises a MySQL error. The Flask routes explicitly exclude these columns from all INSERT statements.

**Q18. What formula computes the orbital period?**
`orbital_period_min = ROUND(2π × √(a³/μ) / 60, 4)` where `a` is the semi-major axis in km and `μ = 398600.4418 km³/s²` (Earth's gravitational parameter). This is Kepler's third law.

---

### Stored Procedures

**Q19. What is a stored procedure and when should you use one?**
A stored procedure is a named block of SQL code stored in the database that can be called by name. Use one when: (a) you need multi-step logic inside a single database transaction, (b) you want to enforce business rules at the database level, (c) you need to compute OUT parameters. ASTRA uses 4 procedures for event registration, risk assessment, observation logging, and mission completion.

**Q20. What does sp_register_event do that a plain INSERT cannot?**
It applies `LEAST()`/`GREATEST()` to auto-order the object pair before inserting, preventing duplicate events with reversed IDs. It also validates that both objects exist and returns the new `event_id` via an OUT parameter.

**Q21. Why does sp_complete_mission use a transaction but other procedures don't?**
Mission completion is a multi-table update that must be atomic: the mission row is set to Completed AND the target object's status is updated (via trigger). If the object update fails after the mission update, the data would be inconsistent. The explicit `START TRANSACTION / COMMIT / ROLLBACK` ensures both changes succeed or neither does.

**Q22. What is FOR UPDATE and why is it used?**
`SELECT ... FOR UPDATE` acquires a row-level exclusive lock on the selected row. In `sp_complete_mission`, this prevents two concurrent requests from completing the same mission simultaneously, ensuring only one transaction succeeds.

---

### Triggers

**Q23. What is a trigger and how many do you have?**
A trigger is a database object that executes automatically in response to an INSERT, UPDATE, or DELETE on a table, either BEFORE or AFTER the event. ASTRA has 17 triggers across 6 tables.

**Q24. Why use a trigger for the self-parent check instead of a CHECK constraint?**
MySQL forbids CHECK constraints that reference a column defined with `ON DELETE SET NULL` (the FK column). Triggers have no such restriction and can read `NEW.object_id` and `NEW.parent_object_id` to compare them directly.

**Q25. How does the manoeuvre trigger auto-close events?**
`trg_maneuver_au` is an AFTER UPDATE trigger on `avoidance_maneuvers`. When a manoeuvre's status changes to 'Executed' and outcome to 'Successful', it runs: `UPDATE collision_events SET event_status = 'Mitigated' WHERE event_id = NEW.event_id`. The condition `OLD.maneuver_status <> 'Executed' OR OLD.outcome <> 'Successful'` prevents firing again if the row is updated without the status actually changing.

**Q26. What SQLSTATE is used for custom trigger errors and how does Flask handle it?**
`SIGNAL SQLSTATE '45000'` raises a user-defined error with a custom `MESSAGE_TEXT`. Flask catches it as `mysql.connector.errors.DatabaseError` and displays `e.msg` to the user via flash messages. This gives domain-specific error messages like "Active satellites must have an operator" rather than generic database errors.

---

### Risk Scoring

**Q27. Explain the risk scoring formula.**
Three inputs are stored: miss distance (d km), relative velocity (v km/s), and time to approach (t hours). Each is linearly scaled to 0–100:
- distance_score = clamp(100 × (50 − d) / 49, 0, 100)
- velocity_score = clamp(100 × (v − 1) / 13, 0, 100)
- time_score = clamp(100 × (168 − t) / 162, 0, 100)
- risk_score = 0.50 × dist + 0.25 × vel + 0.25 × time

Distance has twice the weight because it is the most direct collision indicator. Scores ≥ 75 → Critical, ≥ 50 → High, ≥ 25 → Medium, < 25 → Low.

**Q28. Why are inputs stored instead of just the final score?**
Storing inputs makes each assessment reproducible and verifiable. If only the score were stored, nobody could check how it was computed. Using `risk_assessments.miss_distance_km` as a snapshot (not the event's original value) lets each assessment reflect the most current prediction at the time of assessment.

**Q29. Why are the thresholds "project-defined"?**
The limits (50 km safe, 1 km max concern, etc.) were chosen to produce a range of risk levels in the simulated data and to be explainable at a viva. They are not based on official ESA or NASA collision probability standards. This distinction is important for academic honesty.

---

### Front End

**Q30. Is the orbital canvas showing real satellite positions?**
No. It is a visual simulation using `requestAnimationFrame` and trigonometric functions to animate dots on circular and elliptical paths. Object counts (how many satellite vs debris dots appear) are drawn from the database query results, but the positions are computed mathematically for demonstration purposes only. The UI labels it clearly as "Simulated / Project Data."

---

## 9. Quick Reference Table

| Item | Value |
|---|---|
| Running URL | http://127.0.0.1:**8080** |
| Reference date | 2026-11-12 (AS_OF_DATE in .env) |
| Tables | 8 |
| Views | 6 |
| Triggers | **17** |
| Stored Procedures | 4 |
| Generated Columns | 8 (3 in orbital_parameters, 5 in risk_assessments) |
| Flask Blueprints | 10 |
| Python dependencies | 3 (Flask 3.1.0, mysql-connector-python 9.1.0, python-dotenv 1.0.1) |
| DB autocommit | True (except sp_complete_mission which uses its own TRANSACTION) |

---

*Document generated: 2026-11-17 | For academic viva preparation.*
