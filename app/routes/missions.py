"""Removal Missions blueprint — uses sp_complete_mission."""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort
import mysql.connector
from app.db import query, execute, call_proc

bp = Blueprint('missions', __name__)

REMOVAL_METHODS  = ['Robotic Arm', 'Net Capture', 'Harpoon',
                    'Drag Augmentation', 'Controlled Deorbit']
MISSION_STATUSES = ['Proposed', 'Approved', 'In Progress',
                    'Completed', 'Failed', 'Cancelled']


@bp.route('/')
def list():
    status_f = request.args.get('status', '')
    sql    = "SELECT * FROM v_mission_progress WHERE 1=1"
    params = []
    if status_f:
        sql += " AND mission_status = %s"; params.append(status_f)
    sql += (" ORDER BY FIELD(mission_status,"
            "'In Progress','Approved','Proposed','Failed','Cancelled','Completed'),"
            " progress_percent DESC")
    return render_template('missions/list.html',
        missions=query(sql, params),
        status_filter=status_f,
        mission_statuses=MISSION_STATUSES,
        active_page='missions')


@bp.route('/<int:mission_id>')
def detail(mission_id):
    mission = query("SELECT * FROM v_mission_progress WHERE mission_id = %s", [mission_id])
    if not mission:
        abort(404)
    raw = query("SELECT * FROM removal_missions WHERE mission_id = %s", [mission_id])
    return render_template('missions/detail.html',
        mission=mission[0], raw=raw[0] if raw else {},
        active_page='missions')


@bp.route('/add', methods=['GET', 'POST'])
def add():
    # Targets: non-active-satellite objects that are In Orbit
    targets = query("""
        SELECT object_id, object_code, object_name, object_type
        FROM   space_objects
        WHERE  status = 'In Orbit' AND object_type != 'Active Satellite'
        ORDER  BY object_type, object_code
    """)
    operators = query("SELECT operator_id, operator_name FROM operators ORDER BY operator_name")

    if request.method == 'POST':
        name      = request.form.get('mission_name',      '').strip()
        target_id = request.form.get('target_object_id',  '')
        op_id     = request.form.get('operator_id',        '')
        method    = request.form.get('removal_method',    '')
        launch    = request.form.get('launch_date',        '') or None
        status    = request.form.get('mission_status',    'Proposed')
        progress  = request.form.get('progress_percent',  '0') or '0'

        if not all([name, target_id, op_id, method]):
            flash('Name, target, operator and method are required.', 'error')
        else:
            try:
                new_id = execute("""
                    INSERT INTO removal_missions
                      (mission_name, target_object_id, operator_id, removal_method,
                       launch_date, mission_status, progress_percent)
                    VALUES (%s,%s,%s,%s,%s,%s,%s)
                """, (name, target_id, op_id, method, launch, status, progress))
                flash(f'Mission "{name}" created.', 'success')
                return redirect(url_for('missions.detail', mission_id=new_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')

    return render_template('missions/form.html',
        targets=targets, operators=operators,
        removal_methods=REMOVAL_METHODS, mission_statuses=MISSION_STATUSES,
        active_page='missions')


@bp.route('/<int:mission_id>/complete', methods=['POST'])
def complete(mission_id):
    completion_date = request.form.get('completion_date', '').strip() or None
    try:
        call_proc('sp_complete_mission', [mission_id, completion_date])
        flash('Mission marked as Completed. Target object status updated.', 'success')
    except mysql.connector.errors.DatabaseError as e:
        flash(e.msg, 'error')
    return redirect(url_for('missions.detail', mission_id=mission_id))
