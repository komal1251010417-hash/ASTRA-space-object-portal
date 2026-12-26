"""Risk Assessments blueprint — uses sp_assess_event.

The procedure derives hours_to_tca from assessed_at vs event.predicted_tca
and reads miss_distance_km / relative_velocity_kmps from the event row.
Forms only need to supply assessed_at (defaults to AS_OF_DATE).
"""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort, current_app
import mysql.connector
from app.db import query, call_proc

bp = Blueprint('assessments', __name__)


@bp.route('/<int:event_id>')
def list(event_id):
    ev = query("SELECT * FROM v_event_risk_latest WHERE event_id = %s", [event_id])
    if not ev:
        abort(404)
    assessments = query("""
        SELECT assessment_id, assessed_at, miss_distance_km, relative_velocity_kmps,
               hours_to_tca, distance_score, velocity_score, time_score, risk_score, risk_level
        FROM   risk_assessments
        WHERE  event_id = %s
        ORDER  BY assessed_at DESC
    """, [event_id])
    return render_template('assessments/list.html',
        ev=ev[0], assessments=assessments, active_page='events')


@bp.route('/<int:event_id>/add', methods=['GET', 'POST'])
def add(event_id):
    ev = query("SELECT * FROM v_event_risk_latest WHERE event_id = %s", [event_id])
    if not ev:
        abort(404)
    ev = ev[0]
    as_of = current_app.config['AS_OF_DATE']

    if request.method == 'POST':
        assessed_at = (request.form.get('assessed_at', '').strip().replace('T', ' ')
                       or None)
        try:
            new_id = call_proc('sp_assess_event',
                               [event_id, assessed_at, 0])
            flash(f'Assessment #{new_id} recorded.', 'success')
            return redirect(url_for('assessments.list', event_id=event_id))
        except mysql.connector.errors.DatabaseError as e:
            flash(e.msg, 'error')

    return render_template('assessments/form.html',
        ev=ev, as_of=as_of, active_page='events')
