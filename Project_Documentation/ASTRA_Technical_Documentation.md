# ASTRA – Technical Documentation

> **Scope:** This document covers the Flask application architecture, Python backend, database connectivity, frontend design system, and all major technical decisions. All orbital data is simulated. Risk thresholds are project-defined.

---

## 1. Technology Stack

| Layer | Technology | Version | Role |
|---|---|---|---|
| Language | Python | 3.10+ | All backend logic |
| Web Framework | Flask | 3.1.0 | App factory, routing, Jinja2 templating |
| DB Connector | mysql-connector-python | 9.1.0 | MySQL queries, stored procedure calls |
| Config Management | python-dotenv | 1.0.1 | Load `.env` into `os.environ` |
| Database | MySQL | 8.0.16+ | Persistent relational storage |
| CSS Framework | Bootstrap | 5.3 (CDN) | Responsive grid, components |
| Icons | Bootstrap Icons | 1.11 (CDN) | Scalable vector icons throughout UI |
| Charts | Chart.js | 4.4 (CDN) | Dashboard doughnut, bar, and line charts |
| Templating | Jinja2 | Flask built-in | Server-side HTML rendering with filters |
| Dev Server | Flask / Werkzeug | Flask built-in | Local HTTP server, debug mode |

**No external APIs, no JavaScript build toolchain, no ORM.** All SQL is hand-written; no SQLAlchemy is used.

---

## 2. Flask Application Factory

The app is created using the **application factory pattern** (`app/__init__.py`), which makes the app instance configurable and testable.

### Entry Point: `run.py`
```python
from app import create_app
app = create_app()
app.run(host='127.0.0.1', port=8080, debug=True)
```
> **Note:** The README incorrectly states port 5000. The actual port is **8080**.

### Factory: `app/__init__.py`
```python
def create_app():
    app = Flask(__name__)
    app.config.from_object(Config)
    app.teardown_appcontext(teardown_db)

    # Register 10 blueprints
    from app.routes.landing      import bp as landing_bp
    from app.routes.dashboard    import bp as dashboard_bp
    # ... (8 more)
    app.register_blueprint(landing_bp,      url_prefix='/')
    app.register_blueprint(dashboard_bp,    url_prefix='/dashboard')
    # ...

    # Register Jinja2 filters
    app.jinja_env.filters['dt']  = ...  # datetime → "17 Nov 2026 14:30"
    app.jinja_env.filters['d']   = ...  # date → "17 Nov 2026"
    app.jinja_env.filters['num'] = ...  # float → "1,234.56"

    # Context processor: inject AS_OF into every template
    @app.context_processor
    def inject_as_of():
        return dict(AS_OF=app.config['AS_OF_DATE'])

    return app
```

---

## 3. Configuration: `app/config.py`

```python
class Config:
    MYSQL_HOST     = os.getenv('MYSQL_HOST',     'localhost')
    MYSQL_PORT     = int(os.getenv('MYSQL_PORT', 3306))
    MYSQL_USER     = os.getenv('MYSQL_USER',     'root')
    MYSQL_PASSWORD = os.getenv('MYSQL_PASSWORD', '')
    MYSQL_DATABASE = os.getenv('MYSQL_DATABASE', 'orbital_debris_db')
    AS_OF_DATE     = os.getenv('AS_OF_DATE',     '2026-11-12')
    SECRET_KEY     = os.getenv('SECRET_KEY',     'dev')
```

### `.env` Variables (from `.env.example` — do NOT expose real values)
```
MYSQL_HOST=localhost
MYSQL_PORT=3306
MYSQL_USER=root
MYSQL_PASSWORD=<your_password>
MYSQL_DATABASE=orbital_debris_db
AS_OF_DATE=2026-11-12
SECRET_KEY=<your_secret_key>
```

`AS_OF_DATE = 2026-11-12` is used as the reference date so "upcoming 7-day events" in sample data are always in the future relative to that date.

---

## 4. Blueprint Routing Table

| Blueprint | URL Prefix | File | Key Routes |
|---|---|---|---|
| landing | `/` | `landing.py` | `GET /` → landing page |
| dashboard | `/dashboard` | `dashboard.py` | `GET /dashboard` → KPI dashboard |
| operators | `/operators` | `operators.py` | `GET /operators/`, `GET /operators/<id>`, `GET/POST /operators/add`, `GET/POST /operators/<id>/edit` |
| objects | `/objects` | `objects.py` | `GET /objects/`, `GET /objects/<id>`, `GET/POST /objects/add`, `GET/POST /objects/<id>/edit` |
| orbits | `/orbits` | `orbits.py` | `GET /orbits/`, `GET/POST /orbits/add` |
| observations | `/observations` | `observations.py` | `GET /observations/`, `GET/POST /observations/add` |
| events | `/events` | `events.py` | `GET /events/`, `GET /events/<id>`, `GET/POST /events/add`, `POST /events/<id>/update-status` |
| assessments | `/assessments` | `assessments.py` | `GET/POST /assessments/add` (calls `sp_assess_event`) |
| maneuvers | `/maneuvers` | `maneuvers.py` | `GET /maneuvers/`, `GET /maneuvers/<id>`, `GET/POST /maneuvers/add`, `POST /maneuvers/<id>/edit-status` |
| missions | `/missions` | `missions.py` | `GET /missions/`, `GET /missions/<id>`, `GET/POST /missions/add`, `POST /missions/<id>/complete` |

---

## 5. Database Connectivity: `app/db.py`

The database layer uses **four helper functions** with a request-scoped connection cached on Flask's `g` object.

### `get_db()`
```python
def get_db():
    if 'db' not in g:
        g.db = mysql.connector.connect(
            host=..., port=..., user=..., password=...,
            database=..., autocommit=True, connection_timeout=10
        )
    if not g.db.is_connected():
        g.db.reconnect(attempts=3, delay=1)
    return g.db
```
- `autocommit=True` means every INSERT/UPDATE/DELETE outside a stored procedure is immediately committed.
- Exception: `sp_complete_mission` manages its own `START TRANSACTION / COMMIT / ROLLBACK` internally.

### `query(sql, params=None) → list[dict]`
- Uses `cursor(dictionary=True)` so each row is a plain Python `dict`.
- Jinja2 accesses dict keys as attributes: `{{ o.operator_name }}`.

### `execute(sql, params=None) → int`
- Used for INSERT/UPDATE/DELETE.
- Returns `cursor.lastrowid` (useful after INSERT to redirect to the new object's detail page).

### `call_proc(name, args) → any`
- Calls a MySQL stored procedure using `cursor.callproc()`.
- Drains all result sets to keep the connection clean.
- Returns `result[-1]` — the last argument (by convention, the OUT parameter placeholder).

### `teardown_db(exc=None)`
- Registered with `app.teardown_appcontext`.
- Closes the MySQL connection at the end of every HTTP request.

---

## 6. Jinja2 Filters and Context Processor

### Registered Filters

| Filter | Usage | Example |
|---|---|---|
| `dt` | Format a `datetime` → human-readable | `{{ o.planned_at \| dt }}` → "17 Nov 2026 14:30" |
| `d` | Format a `date` → human-readable | `{{ o.launch_date \| d }}` → "17 Nov 2026" |
| `num` | Format a float with comma separators | `{{ o.mass_kg \| num(1) }}` → "1,234.5" |

### Context Processor
`AS_OF` is injected into every template automatically:
```python
@app.context_processor
def inject_as_of():
    return dict(AS_OF=app.config['AS_OF_DATE'])
```
Used in templates as `{{ AS_OF }}` (e.g., "As of 2026-11-12").

---

## 7. Dashboard Route: `dashboard.py`

The dashboard is the most complex route. It runs multiple queries and passes all results to the template.

### Data Sources
| Variable | Source | Purpose |
|---|---|---|
| `kpis` | `v_dashboard_kpis` view | 11 scalar KPI values |
| `critical_events` | `v_event_risk_latest` WHERE risk_level='Critical' AND open | Critical events table |
| `upcoming_events` | `v_event_risk_latest` WHERE TCA within 7 days | Upcoming events table |
| `pending_maneuvers` | JOIN `avoidance_maneuvers` + `space_objects` + `collision_events` | Pending manoeuvres table |
| `active_missions` | `v_mission_progress` WHERE in_progress | Active missions table |
| `risk_chart_data` | `risk_assessments` GROUP BY risk_level | Doughnut chart |
| `type_chart_data` | `space_objects` GROUP BY object_type, status | Bar chart |
| `trend_data` | `collision_events` GROUP BY YEAR, MONTH | Line chart |

> **Known Fix Applied:** `DATE_FORMAT(col, '%%Y-%%m')` returned literal `'%Y-%m'` via mysql-connector-python due to `%` escaping. Fixed by using `YEAR()` + `MONTH()` integer columns and formatting in Python with `calendar.month_abbr`.

---

## 8. Frontend Design System

### Colour Palette (from `style.css`)
```css
:root {
  --bg-primary:    #0a0e1a;   /* Deep space black */
  --bg-secondary:  #111827;   /* Dark navy card background */
  --bg-tertiary:   #1f2937;   /* Card borders, subtle elements */
  --accent-cyan:   #00D9FF;   /* Primary accent — electric cyan */
  --accent-blue:   #3185FF;   /* Secondary accent — electric blue */
  --text-primary:  #E2E8F0;   /* Main text */
  --text-secondary:#B7C5DA;   /* Muted text */
}
```

### Component Classes
- `.section-heading` — Page-level headings with cyan icon
- `.card` — Dark navy card with border (overrides Bootstrap default)
- `.badge` — Status indicators with colour-coded risk levels
- `.table` — Dark-themed table with alternating row backgrounds

### Landing Page (`templates/landing/index.html`)
- Full-screen dark hero with ASTRA branding
- "Launch ASTRA" button → `/dashboard`

### Dashboard (`templates/dashboard/index.html`)
- **Row 1:** Three summary cards (Objects in Catalogue, Conjunction Events, Operations)
- **Row 2:** Critical Events table + Upcoming 7-Day Events table (two columns)
- **Row 3:** Pending Manoeuvres table + Active Missions table (two columns)
- **Row 4:** Orbital Canvas visualisation (HTML5 `<canvas>`)
- **Row 5:** Three Chart.js analytics charts

---

## 9. Orbital Canvas Visualisation (`app/static/js/app.js`)

The dashboard includes an **HTML5 Canvas animation** simulating Earth, orbital paths, satellites, and debris.

**Important:** This is a **visual simulation only** — it is not real-time satellite tracking. Object counts are drawn from the database (total satellites, total debris) but positions are computed mathematically for visual effect.

The animation:
- Draws a dark space background with a blue Earth circle.
- Animates satellite dots (cyan) on circular orbital paths.
- Animates debris dots (orange/red) on elliptical paths.
- Loops continuously using `requestAnimationFrame`.
- Is labelled clearly in the UI as "Simulated / Project Data."

---

## 10. Chart.js Analytics

Three charts are rendered on the dashboard:

| Chart | Type | Data Source | Description |
|---|---|---|---|
| Risk Distribution | Doughnut | `risk_assessments` GROUP BY risk_level | Shows proportion of Critical / High / Medium / Low assessments |
| Object Distribution | Bar | `space_objects` GROUP BY type + status | Stacked bar showing In-Orbit vs other statuses per object type |
| Event Trend | Line | `collision_events` GROUP BY year, month | Monthly count of registered events over time |

Data is passed from the Flask route as JSON-serialisable Python lists/dicts and rendered via `json_data` in the Jinja2 template, then picked up by Chart.js in `app.js`.

---

## 11. Error Handling

- **Flask flash messages** display success and error feedback to users after form submissions.
- `mysql.connector.errors.DatabaseError` is caught in all POST handlers; `e.msg` (the MySQL server message, including trigger SIGNAL text) is flashed to the user.
- `abort(404)` is called when a requested object ID does not exist.
- Trigger and CHECK constraint violations surface naturally as user-readable flash messages (e.g., "Active satellites must have an operator").

---

*Document generated: 2026-11-17 | Based on inspection of all source files.*
