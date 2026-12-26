"""Dashboard blueprint — reads v_dashboard_kpis and alert tables."""
from flask import Blueprint, render_template, current_app
from app.db import query

bp = Blueprint('dashboard', __name__)


@bp.route('/dashboard')
def index():
    as_of = current_app.config['AS_OF_DATE']

    kpis = query("SELECT * FROM v_dashboard_kpis")[0]

    critical_events = query("""
        SELECT event_id, predicted_tca, event_status,
               primary_code, secondary_code,
               miss_distance_km, relative_velocity_kmps,
               risk_score, risk_level
        FROM   v_event_risk_latest
        WHERE  event_status IN ('Predicted','Monitoring')
          AND  risk_level   = 'Critical'
        ORDER  BY risk_score DESC, predicted_tca
        LIMIT  8
    """)

    upcoming_events = query("""
        SELECT event_id, predicted_tca, event_status,
               primary_code, secondary_code,
               miss_distance_km, risk_level, risk_score
        FROM   v_event_risk_latest
        WHERE  event_status IN ('Predicted','Monitoring')
          AND  predicted_tca BETWEEN %s AND DATE_ADD(%s, INTERVAL 7 DAY)
        ORDER  BY predicted_tca
        LIMIT  8
    """, (as_of, as_of))

    pending_maneuvers = query("""
        SELECT am.maneuver_id, am.maneuver_status, am.planned_at,
               am.delta_v_mps, s.object_code, am.event_id
        FROM   avoidance_maneuvers am
        JOIN   space_objects      s  ON s.object_id  = am.object_id
        WHERE  am.maneuver_status IN ('Planned','Approved')
        ORDER  BY am.planned_at
        LIMIT  8
    """)

    active_missions = query("""
        SELECT mission_id, mission_name, mission_status,
               target_code, operator_name, progress_percent
        FROM   v_mission_progress
        WHERE  mission_status IN ('In Progress','Approved')
        ORDER  BY progress_percent DESC
        LIMIT  5
    """)

    # ── Chart data ────────────────────────────────────────────────────────
    risk_dist = query("""
        SELECT risk_level, COUNT(*) AS cnt
        FROM   v_event_risk_latest
        WHERE  event_status IN ('Predicted','Monitoring')
          AND  risk_level IS NOT NULL
        GROUP  BY risk_level
        ORDER  BY FIELD(risk_level,'Critical','High','Medium','Low')
    """)

    obj_dist = query("""
        SELECT object_type, COUNT(*) AS cnt
        FROM   space_objects
        GROUP  BY object_type
        ORDER  BY cnt DESC
    """)

    # DATE_FORMAT with %%Y-%%m via mysql-connector returns the literal string
    # '%Y-%m' as the column value. Workaround: pull year+month as integers,
    # then format month labels in Python.
    raw_trends = query("""
        SELECT YEAR(predicted_tca)  AS yr,
               MONTH(predicted_tca) AS mo,
               COUNT(*)             AS cnt
        FROM   collision_events
        GROUP  BY yr, mo
        ORDER  BY yr DESC, mo DESC
        LIMIT  6
    """)
    import calendar
    event_trends = list(reversed([
        {
            'mon': f"{calendar.month_abbr[int(r['mo'])]} {str(r['yr'])[2:]}",
            'cnt': r['cnt']
        }
        for r in raw_trends
    ]))

    return render_template('dashboard/index.html',
        kpis=kpis,
        critical_events=critical_events,
        upcoming_events=upcoming_events,
        pending_maneuvers=pending_maneuvers,
        active_missions=active_missions,
        as_of=as_of,
        active_page='dashboard',
        risk_dist=risk_dist,
        obj_dist=obj_dist,
        event_trends=event_trends,
    )
