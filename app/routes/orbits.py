"""Orbital Parameters blueprint.

Generated columns (perigee_alt_km, apogee_alt_km, orbital_period_min) are
never submitted — MySQL computes them from the base columns.
"""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort
import mysql.connector
from app.db import query, execute

bp = Blueprint('orbits', __name__)


@bp.route('/<int:obj_id>')
def list(obj_id):
    obj = query(
        "SELECT object_id, object_code, object_name, status FROM space_objects WHERE object_id=%s",
        [obj_id])
    if not obj:
        abort(404)
    orbits = query("""
        SELECT orbit_id, epoch_utc, semi_major_axis_km, eccentricity,
               inclination_deg, raan_deg, perigee_alt_km, apogee_alt_km, orbital_period_min
        FROM   orbital_parameters
        WHERE  object_id = %s
        ORDER  BY epoch_utc DESC
    """, [obj_id])
    return render_template('orbits/list.html',
        obj=obj[0], orbits=orbits, active_page='objects')


@bp.route('/<int:obj_id>/add', methods=['GET', 'POST'])
def add(obj_id):
    obj = query(
        "SELECT object_id, object_code, object_name, status FROM space_objects WHERE object_id=%s",
        [obj_id])
    if not obj:
        abort(404)
    obj = obj[0]

    if request.method == 'POST':
        epoch = request.form.get('epoch_utc',          '').strip().replace('T', ' ')
        sma   = request.form.get('semi_major_axis_km', '').strip()
        ecc   = request.form.get('eccentricity',       '').strip()
        inc   = request.form.get('inclination_deg',    '').strip()
        raan  = request.form.get('raan_deg',            '').strip() or None

        if not epoch or not sma or not ecc or not inc:
            flash('Epoch, SMA, eccentricity and inclination are required.', 'error')
        else:
            try:
                execute("""
                    INSERT INTO orbital_parameters
                      (object_id, epoch_utc, semi_major_axis_km, eccentricity,
                       inclination_deg, raan_deg)
                    VALUES (%s,%s,%s,%s,%s,%s)
                """, (obj_id, epoch, sma, ecc, inc, raan))
                flash('Orbit epoch recorded.', 'success')
                return redirect(url_for('orbits.list', obj_id=obj_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')

    return render_template('orbits/form.html', obj=obj, active_page='objects')
