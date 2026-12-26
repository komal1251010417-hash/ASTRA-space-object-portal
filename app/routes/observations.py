"""Tracking Observations blueprint — uses sp_log_observation."""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort, current_app
import mysql.connector
from app.db import query, call_proc

bp = Blueprint('observations', __name__)


@bp.route('/<int:obj_id>')
def list(obj_id):
    obj = query(
        "SELECT object_id, object_code, object_name, status FROM space_objects WHERE object_id=%s",
        [obj_id])
    if not obj:
        abort(404)
    obs = query("""
        SELECT observation_id, observed_at, latitude_deg, longitude_deg,
               altitude_km, velocity_kmps, sensor_name
        FROM   tracking_observations
        WHERE  object_id = %s
        ORDER  BY observed_at DESC
    """, [obj_id])
    return render_template('observations/list.html',
        obj=obj[0], observations=obs, active_page='objects')


@bp.route('/<int:obj_id>/add', methods=['GET', 'POST'])
def add(obj_id):
    obj = query(
        "SELECT object_id, object_code, object_name, status FROM space_objects WHERE object_id=%s",
        [obj_id])
    if not obj:
        abort(404)
    obj = obj[0]
    as_of = current_app.config['AS_OF_DATE']

    if request.method == 'POST':
        observed_at = request.form.get('observed_at',   '').strip().replace('T', ' ')
        lat         = request.form.get('latitude_deg',  '').strip()
        lon         = request.form.get('longitude_deg', '').strip()
        alt         = request.form.get('altitude_km',   '').strip()
        vel         = request.form.get('velocity_kmps', '').strip()
        sensor      = request.form.get('sensor_name',   '').strip()

        if not all([observed_at, lat, lon, alt, vel, sensor]):
            flash('All fields are required.', 'error')
        else:
            try:
                new_id = call_proc('sp_log_observation', [
                    obj_id, observed_at,
                    float(lat), float(lon), float(alt), float(vel),
                    sensor, 0,            # 0 = OUT placeholder
                ])
                flash(f'Observation #{new_id} logged.', 'success')
                return redirect(url_for('observations.list', obj_id=obj_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')
            except ValueError:
                flash('Lat, lon, altitude and velocity must be numbers.', 'error')

    return render_template('observations/form.html',
        obj=obj, as_of=as_of, active_page='objects')
