"""MySQL connection and query helpers using mysql-connector-python.

Helpers
-------
get_db()          Return (and cache on g) a live connection.
query(sql, p)     SELECT → list[dict].
execute(sql, p)   INSERT / UPDATE / DELETE → lastrowid or rowcount.
call_proc(n, a)   CALL stored procedure → value of the OUT parameter (last arg).
teardown_db()     Close connection at end of request.
"""
import mysql.connector
from flask import g, current_app


def get_db():
    """Return a request-scoped MySQL connection (reconnects if dropped)."""
    if 'db' not in g:
        cfg = current_app.config
        g.db = mysql.connector.connect(
            host=cfg['MYSQL_HOST'],
            port=cfg['MYSQL_PORT'],
            user=cfg['MYSQL_USER'],
            password=cfg['MYSQL_PASSWORD'],
            database=cfg['MYSQL_DATABASE'],
            autocommit=True,          # each statement auto-committed
            connection_timeout=10,
        )
    db = g.db
    if not db.is_connected():
        db.reconnect(attempts=3, delay=1)
    return db


def query(sql, params=None):
    """Execute a SELECT and return a list of dicts."""
    conn = get_db()
    cur = conn.cursor(dictionary=True)
    cur.execute(sql, params or ())
    rows = cur.fetchall()
    cur.close()
    return rows


def execute(sql, params=None):
    """Execute a write statement. Returns lastrowid for INSERTs."""
    conn = get_db()
    cur = conn.cursor()
    cur.execute(sql, params or ())
    last_id = cur.lastrowid
    cur.close()
    return last_id


def call_proc(name, args):
    """Call a stored procedure.

    Convention: the OUT parameter is always the *last* element in args
    (initialise it to 0 / None for a placeholder).  Returns that element's
    value after the call.  Also consumes any result-sets the procedure
    emits so the connection stays in a clean state.
    """
    conn = get_db()
    cur = conn.cursor()
    result = cur.callproc(name, args)
    # Drain any result sets (e.g. sp_complete_mission SELECTs at the end)
    try:
        for _ in cur.stored_results():
            pass
    except Exception:
        pass
    cur.close()
    return result[-1] if result else None


def teardown_db(exc=None):
    """Close the MySQL connection at the end of the request context."""
    db = g.pop('db', None)
    if db is not None and db.is_connected():
        db.close()
