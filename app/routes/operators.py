"""Operators blueprint — CRUD for the operators table."""
from flask import Blueprint, render_template, request, redirect, url_for, flash, abort
import mysql.connector
from app.db import query, execute

bp = Blueprint('operators', __name__)

_TYPES = ['Government Agency', 'Commercial', 'Military', 'Academic', 'Consortium']


@bp.route('/')
def list():
    q = request.args.get('q', '').strip()
    if q:
        rows = query("""
            SELECT * FROM v_operator_risk_summary
            WHERE  operator_name LIKE %s OR country LIKE %s
            ORDER  BY operator_name
        """, (f'%{q}%', f'%{q}%'))
    else:
        rows = query("SELECT * FROM v_operator_risk_summary ORDER BY operator_name")
    return render_template('operators/list.html',
        operators=rows, q=q, active_page='operators')


@bp.route('/<int:op_id>')
def detail(op_id):
    op = query("SELECT * FROM operators WHERE operator_id = %s", [op_id])
    if not op:
        abort(404)
    op = op[0]
    objects = query("""
        SELECT voo.object_id, voo.object_code, voo.object_name,
               voo.object_type, voo.status, voo.launch_date, voo.mass_kg
        FROM   v_object_overview voo
        JOIN   space_objects     so  ON so.object_id = voo.object_id
        WHERE  so.operator_id = %s
        ORDER  BY voo.object_code
    """, [op_id])
    risk = query("SELECT * FROM v_operator_risk_summary WHERE operator_id = %s", [op_id])
    return render_template('operators/detail.html',
        op=op, objects=objects,
        risk=risk[0] if risk else {},
        active_page='operators')


@bp.route('/add', methods=['GET', 'POST'])
def add():
    if request.method == 'POST':
        name    = request.form.get('operator_name',  '').strip()
        otype   = request.form.get('operator_type',  '')
        country = request.form.get('country',         '').strip()
        email   = request.form.get('contact_email',  '').strip() or None
        if not name or not otype or not country:
            flash('Name, type and country are required.', 'error')
        else:
            try:
                new_id = execute("""
                    INSERT INTO operators (operator_name, operator_type, country, contact_email)
                    VALUES (%s, %s, %s, %s)
                """, (name, otype, country, email))
                flash(f'Operator "{name}" added.', 'success')
                return redirect(url_for('operators.detail', op_id=new_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')
    return render_template('operators/form.html',
        op=None, action='Add', op_types=_TYPES, active_page='operators')


@bp.route('/<int:op_id>/edit', methods=['GET', 'POST'])
def edit(op_id):
    op = query("SELECT * FROM operators WHERE operator_id = %s", [op_id])
    if not op:
        abort(404)
    op = op[0]
    if request.method == 'POST':
        name    = request.form.get('operator_name',  '').strip()
        otype   = request.form.get('operator_type',  '')
        country = request.form.get('country',         '').strip()
        email   = request.form.get('contact_email',  '').strip() or None
        if not name or not otype or not country:
            flash('Name, type and country are required.', 'error')
        else:
            try:
                execute("""
                    UPDATE operators
                    SET    operator_name=%s, operator_type=%s, country=%s, contact_email=%s
                    WHERE  operator_id=%s
                """, (name, otype, country, email, op_id))
                flash('Operator updated.', 'success')
                return redirect(url_for('operators.detail', op_id=op_id))
            except mysql.connector.errors.DatabaseError as e:
                flash(e.msg, 'error')
    return render_template('operators/form.html',
        op=op, action='Edit', op_types=_TYPES, active_page='operators')
