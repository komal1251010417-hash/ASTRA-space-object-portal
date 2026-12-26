# ASTRA – Advanced Space Tracking and Risk Assessment
## Project Overview

> **Data Disclaimer:** All orbital data in this project is **simulated** for academic demonstration. Risk thresholds and scoring weights are **project-defined** and do not represent official aerospace safety standards (ESA, NASA, or others).

---

## 1. What Is ASTRA?

ASTRA (Advanced Space Tracking and Risk Assessment) is a full-stack web application developed as an academic database management systems project. It simulates an orbital collision and space debris management system used by a fictional space surveillance agency.

The system tracks satellites, debris, orbital parameters, and conjunction events (close-approach situations where two objects may collide). It provides tools to assess collision risk, plan avoidance manoeuvres, and manage debris-removal missions — all backed by a relational MySQL database with advanced SQL features.

**Original project name:** Orbital Collision & Space Debris Management System  
**Rebranded as:** ASTRA – Advanced Space Tracking and Risk Assessment  
**Running URL:** `http://127.0.0.1:8080`

---

## 2. Why This Project Was Developed

Space debris is a real and growing concern. As of recent estimates, there are over 27,000 pieces of tracked orbital debris and millions of smaller fragments in Earth's orbit. Even a 1 cm fragment travelling at 7–8 km/s carries enough energy to disable a satellite.

This project was developed to:
- Demonstrate practical application of relational database design across a realistic, multi-entity domain.
- Apply advanced DBMS concepts (views, stored procedures, triggers, generated columns, transactions) in a coherent system.
- Simulate the data workflows of a real space surveillance organisation.
- Provide a web-based front end that makes the data accessible and interactive.

---

## 3. Problem Addressed

The core problem: **How do you manage risk when two space objects approach each other?**

ASTRA addresses this through a structured workflow:
1. Register all space objects (satellites, debris, rocket bodies) and their operators.
2. Record orbital parameters so positions can be contextualised.
3. Log ground-station observations.
4. Register conjunction events when two tracked objects are predicted to come within a close approach threshold.
5. Assess each event's collision risk using a quantitative scoring formula.
6. Plan and approve avoidance manoeuvres for active satellites.
7. Launch debris-removal missions for objects that cannot manoeuvre.

---

## 4. Objectives

| # | Objective |
|---|---|
| 1 | Design and implement a normalised 8-table relational database in MySQL 8.0 |
| 2 | Demonstrate advanced SQL: views, stored procedures, triggers, generated columns, CTEs, and transactions |
| 3 | Implement a quantitative risk scoring formula with computed columns |
| 4 | Build a Python Flask web application with Blueprints and Jinja2 templating |
| 5 | Provide CRUD operations for all major entities |
| 6 | Display key performance indicators and analytics on a live dashboard |
| 7 | Simulate orbital visualisation using HTML5 Canvas animation |

---

## 5. How It Works

### End-to-End Workflow

```
Operator registered
      ↓
Space Object registered (satellite / debris / rocket body)
      ↓
Orbital Parameters logged (epoch, semi-major axis, eccentricity, inclination…)
      ↓
Ground Observations tracked (altitude, velocity, sensor readings)
      ↓
Conjunction Event registered via sp_register_event
  → pair automatically ordered (smaller object_id first)
  → event_status = 'Predicted'
      ↓
Risk Assessment logged via sp_assess_event
  → distance_score, velocity_score, time_score auto-computed
  → risk_score = 0.50×dist + 0.25×vel + 0.25×time
  → risk_level = Critical / High / Medium / Low
      ↓
If Active Satellite involved:
  → Avoidance Manoeuvre planned and approved
  → On Executed + Successful → event auto-set to 'Mitigated' (trigger)
      ↓
If non-maneuverable debris:
  → Debris Removal Mission proposed, approved, launched
  → On Completed via sp_complete_mission:
       → target object status → 'Removed' (or 'Deorbited')
```

---

## 6. Main Features

### Dashboard
- Summary cards: total objects, active satellites, debris, conjunction events, critical/high events, pending manoeuvres, missions.
- Critical Events table (most urgent open events by risk score).
- Upcoming 7-Day Events table (events with TCA within the next 7 days).
- Pending Manoeuvres and Active Missions tables.
- Interactive orbital visualisation (HTML5 Canvas, simulated animation).
- Analytical charts: risk level distribution (doughnut), object type distribution (bar), monthly event trend (line).

### Space Objects Module
- Register satellites, debris, rocket bodies, inactive satellites.
- Filter by type and status.
- Object detail: orbital parameters history, tracking observations, related conjunction events, fragmentation children.

### Orbital Parameters & Observations
- Log orbital elements per epoch.
- Generated columns auto-compute perigee altitude, apogee altitude, orbital period.
- Track ground-station observations with altitude, velocity, lat/lon.

### Collision Events Module
- Register events using `sp_register_event` (auto-orders object pairs).
- Assess events using `sp_assess_event` (computed risk scoring).
- Filter by status and risk level.
- View full assessment history per event.

### Avoidance Manoeuvres Module
- Plan manoeuvres for active satellites involved in open events.
- Trigger auto-closes events when manoeuvre is Executed + Successful.
- Track delta-V, fuel consumption, new miss distance.

### Debris Removal Missions Module
- Create and track debris removal missions.
- Complete missions via `sp_complete_mission` (uses TRANSACTION + FOR UPDATE row lock).
- Target object status auto-updated on completion.

### Operators Module
- Manage satellite operators (Government, Commercial, Military, Academic, Consortium).
- Risk summary view per operator (objects owned, open events, critical/high counts).

---

## 7. Technology Stack

| Component | Technology | Version | Purpose |
|---|---|---|---|
| Backend language | Python | 3.10+ | Application logic |
| Web framework | Flask | 3.1.0 | HTTP routing, templating, app factory |
| Database connector | mysql-connector-python | 9.1.0 | MySQL queries, stored procedures |
| Environment config | python-dotenv | 1.0.1 | Load `.env` variables |
| Database | MySQL | 8.0.16+ | Relational data storage, SQL execution |
| Frontend framework | Bootstrap | 5.3 (CDN) | Responsive layout, components |
| Icons | Bootstrap Icons | 1.11 (CDN) | UI icons |
| Charts | Chart.js | 4.4 (CDN) | Dashboard analytics charts |
| Templating | Jinja2 | (Flask built-in) | Server-side HTML rendering |
| Development server | Flask built-in Werkzeug | (Flask built-in) | Local dev server on port 8080 |

---

## 8. Project Structure

```
Orbital_Debris_Management/
│
├── run.py                          # Entry point: starts Flask on 127.0.0.1:8080
├── requirements.txt                # 3 pip dependencies
├── .env.example                    # Environment variable template (no real password)
├── .env                            # Actual config (not committed — contains DB password)
├── README.md                       # Quick-start instructions
│
├── app/                            # Flask application package
│   ├── __init__.py                 # App factory: creates Flask app, registers 10 blueprints
│   ├── config.py                   # Config class: reads .env, sets AS_OF_DATE
│   ├── db.py                       # DB helpers: query(), execute(), call_proc(), teardown_db()
│   │
│   ├── routes/                     # One Blueprint per module
│   │   ├── landing.py              # / → landing page
│   │   ├── dashboard.py            # /dashboard → KPIs, charts, events, manoeuvres
│   │   ├── operators.py            # /operators/ → CRUD
│   │   ├── objects.py              # /objects/ → CRUD
│   │   ├── orbits.py               # /orbits/ → orbital parameters
│   │   ├── observations.py         # /observations/ → tracking observations
│   │   ├── events.py               # /events/ → conjunction events, risk assessments
│   │   ├── assessments.py          # /assessments/ → standalone assessment entry
│   │   ├── maneuvers.py            # /maneuvers/ → avoidance manoeuvres
│   │   └── missions.py             # /missions/ → debris removal missions
│   │
│   ├── templates/                  # Jinja2 HTML templates
│   │   ├── base.html               # Shared layout: navbar, flash messages, Bootstrap
│   │   ├── landing/index.html      # ASTRA landing page with Launch ASTRA button
│   │   ├── dashboard/index.html    # Dashboard with KPIs, tables, charts, orbital canvas
│   │   ├── operators/              # list.html, detail.html, form.html
│   │   ├── objects/                # list.html, detail.html, form.html
│   │   ├── orbits/                 # list.html, detail.html, form.html
│   │   ├── observations/           # list.html, form.html
│   │   ├── events/                 # list.html, detail.html, form.html
│   │   ├── assessments/            # form.html
│   │   ├── maneuvers/              # list.html, detail.html, form.html
│   │   └── missions/               # list.html, detail.html, form.html
│   │
│   └── static/
│       ├── css/style.css           # Custom space-themed CSS (dark navy, cyan palette)
│       └── js/app.js               # Chart.js configs, orbital canvas animation
│
└── Database/
    ├── 00_reset_database.sql       # Destructive DROP + CREATE DATABASE (run once only)
    ├── 01_create_tables.sql        # 8 tables with all constraints, generated columns
    ├── 02_common_sample_data.sql   # Shared baseline data
    ├── module1_data.sql            # Objects & operators sample data
    ├── module2_data.sql            # Orbits & observations sample data
    ├── module3_data.sql            # Events & assessments sample data
    ├── module4_data.sql            # Manoeuvres & missions sample data
    ├── 10_views.sql                # 6 views
    ├── 11_triggers.sql             # 17 triggers
    ├── 12_procedures.sql           # 4 stored procedures
    ├── 13_final_integration.sql    # Combined integration script
    ├── module1_queries.sql         # Module 1 demonstration queries
    ├── module2_queries.sql         # Module 2 demonstration queries
    ├── module3_queries.sql         # Module 3 demonstration queries
    ├── module4_queries.sql         # Module 4 demonstration queries
    ├── er_diagram (1).mermaid      # Entity-relationship diagram (Mermaid format)
    └── SCHEMA_CHANGELOG (1).md    # Design decisions, revision history
```

---

## 9. Limitations and Assumptions

| Limitation | Detail |
|---|---|
| Simulated data | All orbital elements, risk values, and event data are fictional and for demonstration only |
| No real-time tracking | The orbital canvas animation is a visual simulation, not live satellite tracking |
| Project-defined thresholds | Risk scoring limits (50 km, 14 km/s, 168 h, weights) are chosen for demonstrability, not based on aerospace standards |
| No object deletion | Objects use status changes (Decayed, Deorbited, Removed) rather than hard DELETE, to preserve historical FK references |
| AS_OF_DATE fixed | The reference date (`AS_OF_DATE = 2026-11-12`) is set in `.env` to keep "upcoming" sample events in the future |
| Local only | The application runs locally on 127.0.0.1:8080; no deployment or authentication is implemented |
| No real probability | Risk scores are not collision probabilities — they are a weighted index for ranking purposes only |

---

## 10. README vs Actual Discrepancies

| Item | README States | Actual Code |
|---|---|---|
| Port | 5000 | **8080** (run.py line 7) |
| Landing page | Not mentioned in workflow | Full ASTRA landing page at `/`; dashboard at `/dashboard` |
| Database execution | Lists main SQL files | Also requires `module_data.sql` files and `13_final_integration.sql` |
| Scoring function | Mentions `fn_risk_score` | **Not implemented**; scores are MySQL generated columns in `risk_assessments` |

---

*Document generated: 2026-11-17 | Audited from source files only — no functionality invented.*
