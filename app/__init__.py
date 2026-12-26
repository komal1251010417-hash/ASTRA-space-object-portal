"""Flask application factory."""
from flask import Flask
from .config import Config


def create_app():
    app = Flask(__name__)
    app.config.from_object(Config)

    # ── Tear-down DB connection after every request ──────────────────────
    from .db import teardown_db
    app.teardown_appcontext(teardown_db)

    # ── Template filters ─────────────────────────────────────────────────
    @app.template_filter('dt')
    def fmt_datetime(value, fmt='%Y-%m-%d %H:%M'):
        if value is None:
            return '—'
        if isinstance(value, str):
            return value[:16]
        return value.strftime(fmt)

    @app.template_filter('d')
    def fmt_date(value, fmt='%Y-%m-%d'):
        if value is None:
            return '—'
        if isinstance(value, str):
            return value[:10]
        return value.strftime(fmt)

    @app.template_filter('num')
    def fmt_num(value, decimals=2):
        if value is None:
            return '—'
        return f'{float(value):,.{decimals}f}'

    # ── Context processor: inject AS_OF date into every template ─────────
    @app.context_processor
    def inject_globals():
        return {'AS_OF': app.config['AS_OF_DATE']}

    # ── Blueprints ────────────────────────────────────────────────────────
    from .routes import (
        landing, dashboard, operators, objects, orbits,
        observations, events, assessments, maneuvers, missions
    )
    app.register_blueprint(landing.bp)
    app.register_blueprint(dashboard.bp)
    app.register_blueprint(operators.bp,    url_prefix='/operators')
    app.register_blueprint(objects.bp,      url_prefix='/objects')
    app.register_blueprint(orbits.bp,       url_prefix='/orbits')
    app.register_blueprint(observations.bp, url_prefix='/observations')
    app.register_blueprint(events.bp,       url_prefix='/events')
    app.register_blueprint(assessments.bp,  url_prefix='/assessments')
    app.register_blueprint(maneuvers.bp,    url_prefix='/maneuvers')
    app.register_blueprint(missions.bp,     url_prefix='/missions')

    return app
