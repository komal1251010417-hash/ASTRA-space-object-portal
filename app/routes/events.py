"""Collision Events blueprint.

Creates events via sp_register_event (auto-orders the pair).
Status updates go through a plain UPDATE; trigger and CHECK errors are caught.
"""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort
import mysql.connector
from app.db import query, execute, call_proc

bp = Blueprint('events', __name__)

EVENT_STATUSES = ['Predicted', 'Monitoring', 'Mitigated', 'Passed', 'Cancelled']
RISK_LEVELS    = ['Critical', 'High', 'Medium', 'Low']


@bp.route('/')
def list():
    status_f = request.args.get('status', '')
    risk_f   = request.args.get('risk',   '')
    q        = request.args.get('q',      '').strip()

    sql    = "SELECT * FROM v_event_risk_latest WHERE 1=1"
    params = []
    if status_f:
        sql += " AND event_status = %s"; params.append(status_f)
    if risk_f:
        sql += " AND risk_level = %s";   params.append(risk_f)
    if q:
        sql += " AND (primary_code LIKE %s OR secondary_code LIKE %s)"
        params += [f'%{q}%', f'%{q}%']
    sql += " ORDER BY predicted_tca DESC"

    return render_template('events/list.html',
        events=query(sql, params),
        status_filter=status_f, risk_filter=risk_f, q=q,
        event_statuses=EVENT_STATUSES, risk_levels=RISK_LEVELS,
        active_page='events')


@bp.route('/<int:event_id>')
def detail(event_id):
    ev = query("SELECT * FROM v_event_risk_latest WHERE event_id = %s", [event_id])
    if not ev:
        abort(404)
    ev = ev[0]

    ev_full = query("SELECT * FROM collision_events WHERE event_id = %s", [event_id])
    ev_full = ev_full[0] if ev_full else {}

    assessments = query("""
        SELECT assessment_id, assessed_at, miss_distance_km, relative_velocity_kmps,
               hours_to_tca, distance_score, velocity_score, time_score, risk_score, risk_level
        FROM   risk_assessments
        WHERE  event_id = %s
        ORDER  BY assessed_at DESC
    """, [event_id])

    maneuvers = query("""
        SELECT am.maneuver_id, am.maneuver_status, am.outcome, am.planned_at,
               am.delta_v_mps, am.fuel_used_kg, am.new_miss_distance_km,
               am.remarks, s.object_code
        FROM   avoidance_maneuvers am
        JOIN   space_objects s ON s.object_id = am.object_id
        WHERE  am.event_id = %s
        ORDER  BY am.planned_at
    """, [event_id])

    return render_template('events/detail.html',
        ev=ev, ev_full=ev_full,
        assessments=assessments, maneuvers=maneuvers,
        event_statuses=EVENT_STATUSES,
        active_page='events')


@bp.route('/add', methods=['GET', 'POST'])
def add():
    in_orbit = query("""
        SELECT object_id, object_code, object_name, object_type
        FROM   space_objects WHERE status = 'In Orbit' ORDER BY object_code
    """)

    if request.method == 'POST':
        obj_a    = request.form.get('object_a',               '')
        obj_b    = request.form.get('object_b',               '')
        tca      = request.form.get('predicted_tca',          '').strip().replace('T', ' ')
        miss     = request.form.get('miss_distance_km',       '').strip()
        vel      = request.form.get('relative_velocity_kmps', '').strip()
        detected = request.form.get('detected_at',            '').strip().replace('T', ' ') or None

        if not all([obj_a, obj_b, tca, miss, vel]):
            flash('All required fields must be filled.', 'error')
        elif obj_a == obj_b:
            flash('Primary and secondary objects must be different.', 'error')
        else:
            try:
                new_id = call_proc('sp_register_event', [
                    int(obj_a), int(obj_b), tca,
                    float(miss), float(vel), detected,
                    0,              # OUT placeholder
                ])
                flash(f'Event #{new_id} registered.', 'success')
                return redirect(url_for('events.detail', event_id=new_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')
            except ValueError:
                flash('Miss distance and velocity must be numbers.', 'error')

    return render_template('events/form.html',
        in_orbit_objects=in_orbit, active_page='events')


@bp.route('/<int:event_id>/update-status', methods=['POST'])
def update_status(event_id):
    new_status = request.form.get('event_status', '')
    if new_status not in EVENT_STATUSES:
        flash('Invalid status.', 'error')
    else:
        try:
            execute("UPDATE collision_events SET event_status=%s WHERE event_id=%s",
                    (new_status, event_id))
            flash(f'Status changed to {new_status}.', 'success')
        except mysql.connector.errors.DatabaseError as e:
            flash(e.msg, 'error')
    return redirect(url_for('events.detail', event_id=event_id))
