"""Avoidance Manoeuvres blueprint."""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort
import mysql.connector
from app.db import query, execute

bp = Blueprint('maneuvers', __name__)

MANEUVER_STATUSES = ['Planned', 'Approved', 'Executed', 'Failed', 'Cancelled']


@bp.route('/')
def list():
    status_f = request.args.get('status', '')
    sql    = """
        SELECT am.maneuver_id, am.maneuver_status, am.outcome, am.planned_at,
               am.delta_v_mps, am.fuel_used_kg, am.new_miss_distance_km,
               am.object_id, s.object_code, s.object_name, am.event_id
        FROM   avoidance_maneuvers am
        JOIN   space_objects s ON s.object_id = am.object_id
    """
    params = []
    if status_f:
        sql += " WHERE am.maneuver_status = %s"; params.append(status_f)
    sql += " ORDER BY am.planned_at DESC"
    return render_template('maneuvers/list.html',
        maneuvers=query(sql, params),
        status_filter=status_f,
        maneuver_statuses=MANEUVER_STATUSES,
        active_page='maneuvers')


@bp.route('/<int:man_id>')
def detail(man_id):
    man = query("""
        SELECT am.*, s.object_code, s.object_name, s.object_type,
               ce.predicted_tca, ce.event_status, ce.miss_distance_km
        FROM   avoidance_maneuvers am
        JOIN   space_objects      s  ON s.object_id  = am.object_id
        JOIN   collision_events   ce ON ce.event_id  = am.event_id
        WHERE  am.maneuver_id = %s
    """, [man_id])
    if not man:
        abort(404)
    return render_template('maneuvers/detail.html',
        man=man[0], maneuver_statuses=MANEUVER_STATUSES, active_page='maneuvers')


@bp.route('/add', methods=['GET', 'POST'])
def add():
    open_events = query("""
        SELECT event_id, predicted_tca, primary_code, secondary_code
        FROM   v_event_risk_latest
        WHERE  event_status IN ('Predicted','Monitoring')
        ORDER  BY predicted_tca
    """)
    active_sats = query("""
        SELECT object_id, object_code, object_name
        FROM   space_objects
        WHERE  object_type = 'Active Satellite' AND status = 'In Orbit'
        ORDER  BY object_code
    """)

    if request.method == 'POST':
        event_id  = request.form.get('event_id',         '')
        object_id = request.form.get('object_id',        '')
        planned   = request.form.get('planned_at',       '').strip().replace('T', ' ')
        delta_v   = request.form.get('delta_v_mps',      '').strip()
        fuel      = request.form.get('fuel_used_kg',      '0').strip() or '0'
        status    = request.form.get('maneuver_status',  'Planned')
        remarks   = request.form.get('remarks',           '').strip() or None

        if not all([event_id, object_id, planned, delta_v]):
            flash('Event, object, planned time and ΔV are required.', 'error')
        else:
            try:
                new_id = execute("""
                    INSERT INTO avoidance_maneuvers
                      (event_id, object_id, planned_at, delta_v_mps,
                       fuel_used_kg, maneuver_status, remarks)
                    VALUES (%s,%s,%s,%s,%s,%s,%s)
                """, (event_id, object_id, planned, delta_v, fuel, status, remarks))
                flash(f'Manoeuvre #{new_id} logged.', 'success')
                return redirect(url_for('maneuvers.detail', man_id=new_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')

    return render_template('maneuvers/form.html',
        open_events=open_events, active_sats=active_sats,
        maneuver_statuses=MANEUVER_STATUSES, active_page='maneuvers')


@bp.route('/<int:man_id>/edit-status', methods=['POST'])
def edit_status(man_id):
    new_status = request.form.get('maneuver_status', '')
    if new_status not in MANEUVER_STATUSES:
        flash('Invalid status.', 'error')
    else:
        try:
            execute("UPDATE avoidance_maneuvers SET maneuver_status=%s WHERE maneuver_id=%s",
                    (new_status, man_id))
            flash(f'Status updated to {new_status}.', 'success')
        except mysql.connector.errors.DatabaseError as e:
            flash(e.msg, 'error')
    return redirect(url_for('maneuvers.detail', man_id=man_id))
