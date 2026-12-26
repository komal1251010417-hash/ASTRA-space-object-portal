"""Space Objects blueprint — register and view space objects.

Design note: no Delete button — a delete cascades orbits and observations.
Use status changes instead.  Generated columns (perigee, apogee, period) are
never submitted in forms.
"""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort
import mysql.connector
from app.db import query, execute

bp = Blueprint('objects', __name__)

OBJECT_TYPES = ['Active Satellite', 'Inactive Satellite', 'Rocket Body', 'Debris']
STATUSES     = ['In Orbit', 'Decayed', 'Deorbited', 'Removed']


@bp.route('/')
def list():
    type_f   = request.args.get('type',   '')
    status_f = request.args.get('status', '')
    q        = request.args.get('q',      '').strip()

    sql    = "SELECT * FROM v_object_overview WHERE 1=1"
    params = []
    if type_f:
        sql += " AND object_type = %s";  params.append(type_f)
    if status_f:
        sql += " AND status = %s";       params.append(status_f)
    if q:
        sql += " AND (object_code LIKE %s OR object_name LIKE %s)"
        params += [f'%{q}%', f'%{q}%']
    sql += " ORDER BY object_code"

    return render_template('objects/list.html',
        objects=query(sql, params),
        type_filter=type_f, status_filter=status_f, q=q,
        object_types=OBJECT_TYPES, statuses=STATUSES,
        active_page='objects')


@bp.route('/<int:obj_id>')
def detail(obj_id):
    # Include operator_id & parent_object_id for linking
    obj = query("""
        SELECT so.object_id, so.object_code, so.object_name, so.object_type,
               so.status, so.operator_id, so.parent_object_id,
               so.launch_date, so.mass_kg,
               COALESCE(o.operator_name,'Unknown owner') AS operator_name,
               o.country,
               p.object_code AS parent_code
        FROM   space_objects so
        LEFT   JOIN operators     o ON o.operator_id = so.operator_id
        LEFT   JOIN space_objects p ON p.object_id   = so.parent_object_id
        WHERE  so.object_id = %s
    """, [obj_id])
    if not obj:
        abort(404)
    obj = obj[0]

    latest_orbit = query(
        "SELECT * FROM v_latest_orbit WHERE object_id = %s", [obj_id])
    latest_orbit = latest_orbit[0] if latest_orbit else None

    orbit_history = query("""
        SELECT orbit_id, epoch_utc, semi_major_axis_km, eccentricity,
               inclination_deg, raan_deg, perigee_alt_km, apogee_alt_km, orbital_period_min
        FROM   orbital_parameters
        WHERE  object_id = %s
        ORDER  BY epoch_utc DESC LIMIT 10
    """, [obj_id])

    observations = query("""
        SELECT observation_id, observed_at, latitude_deg, longitude_deg,
               altitude_km, velocity_kmps, sensor_name
        FROM   tracking_observations
        WHERE  object_id = %s
        ORDER  BY observed_at DESC LIMIT 10
    """, [obj_id])

    events = query("""
        SELECT * FROM v_event_risk_latest
        WHERE  event_id IN (
            SELECT event_id FROM collision_events
            WHERE  primary_object_id = %s OR secondary_object_id = %s
        )
        ORDER  BY predicted_tca DESC LIMIT 10
    """, [obj_id, obj_id])

    fragments = query("""
        SELECT object_id, object_code, object_name, object_type, status
        FROM   space_objects WHERE parent_object_id = %s ORDER BY object_code
    """, [obj_id])

    return render_template('objects/detail.html',
        obj=obj, latest_orbit=latest_orbit,
        orbit_history=orbit_history, observations=observations,
        events=events, fragments=fragments,
        active_page='objects')


@bp.route('/add', methods=['GET', 'POST'])
def add():
    operators   = query("SELECT operator_id, operator_name FROM operators ORDER BY operator_name")
    all_objects = query("SELECT object_id, object_code, object_name FROM space_objects ORDER BY object_code")

    if request.method == 'POST':
        code      = request.form.get('object_code',      '').strip()
        name      = request.form.get('object_name',      '').strip()
        otype     = request.form.get('object_type',      '')
        op_id     = request.form.get('operator_id',      '') or None
        parent_id = request.form.get('parent_object_id', '') or None
        launch    = request.form.get('launch_date',      '') or None
        mass      = request.form.get('mass_kg',           '') or None
        status    = request.form.get('status', 'In Orbit')

        if not code or not name or not otype:
            flash('Code, name and type are required.', 'error')
        else:
            try:
                new_id = execute("""
                    INSERT INTO space_objects
                      (object_code, object_name, object_type, operator_id,
                       parent_object_id, launch_date, mass_kg, status)
                    VALUES (%s,%s,%s,%s,%s,%s,%s,%s)
                """, (code, name, otype, op_id, parent_id, launch, mass, status))
                flash(f'Object "{code}" registered.', 'success')
                return redirect(url_for('objects.detail', obj_id=new_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')

    return render_template('objects/form.html',
        obj=None, action='Add',
        operators=operators, all_objects=all_objects,
        object_types=OBJECT_TYPES, statuses=STATUSES,
        active_page='objects')


@bp.route('/<int:obj_id>/edit', methods=['GET', 'POST'])
def edit(obj_id):
    obj = query("SELECT * FROM space_objects WHERE object_id = %s", [obj_id])
    if not obj:
        abort(404)
    obj = obj[0]
    if request.method == 'POST':
        status = request.form.get('status', '')
        if status not in STATUSES:
            flash('Invalid status value.', 'error')
        else:
            try:
                execute("UPDATE space_objects SET status=%s WHERE object_id=%s",
                        (status, obj_id))
                flash('Status updated.', 'success')
                return redirect(url_for('objects.detail', obj_id=obj_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')
    return render_template('objects/form.html',
        obj=obj, action='EditStatus',
        statuses=STATUSES, active_page='objects')
