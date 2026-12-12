import os
import secrets
from functools import wraps

import psycopg2
import psycopg2.extras
from dotenv import load_dotenv
from flask import (Flask, abort, flash, g, redirect, render_template,
                   request, session, url_for)
from werkzeug.security import check_password_hash

load_dotenv()

app = Flask(__name__)
app.secret_key = os.environ["SECRET_KEY"]
app.config.update(SESSION_COOKIE_HTTPONLY=True, SESSION_COOKIE_SAMESITE="Lax")

STAFF_GROUPS = {"staff", "admin"}          # user_groups.group_name values allowed to edit
TEAM_STATUSES = ["Available", "Deployed", "On standby", "Off duty"]


# ---------- database helpers ----------
def get_db():
    if "db" not in g:
        g.db = psycopg2.connect(os.environ["DATABASE_URL"],
                                cursor_factory=psycopg2.extras.RealDictCursor)
    return g.db


@app.teardown_appcontext
def close_db(exc):
    db = g.pop("db", None)
    if db is not None:
        if exc:
            db.rollback()
        db.close()


def query(sql, params=(), one=False):
    with get_db().cursor() as cur:
        cur.execute(sql, params)
        rows = cur.fetchall()
    return (rows[0] if rows else None) if one else rows


def execute(sql, params=()):
    db = get_db()
    with db.cursor() as cur:
        cur.execute(sql, params)
    db.commit()


def to_int(value):
    """Form value -> int, or None when blank/invalid."""
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


# ---------- security ----------
def csrf_token():
    if "csrf" not in session:
        session["csrf"] = secrets.token_hex(16)
    return session["csrf"]


app.jinja_env.globals["csrf_token"] = csrf_token


@app.before_request
def check_csrf():
    if request.method == "POST":
        sent = request.form.get("csrf", "")
        if not secrets.compare_digest(sent, session.get("csrf", "")):
            abort(400)


def current_staff():
    """Return the logged-in staff user, or None. Re-checked on every request."""
    uid = session.get("user_id")
    if uid is None:
        return None
    user = query(
        "SELECT u.user_id, u.username, g.group_name "
        "FROM users u JOIN user_groups g ON g.group_id = u.group_id "
        "WHERE u.user_id = %s", (uid,), one=True)
    if user and user["group_name"].lower() in STAFF_GROUPS:
        return user
    return None


def staff_required(view):
    @wraps(view)
    def wrapper(*args, **kwargs):
        user = current_staff()
        if user is None:
            session.pop("user_id", None)
            flash("Please log in as staff.", "error")
            return redirect(url_for("login"))
        g.user = user
        return view(*args, **kwargs)
    return wrapper


@app.context_processor
def inject_user():
    return {"staff_user": current_staff() if "user_id" in session else None}


# ---------- shared data ----------
def load_teams():
    teams = query(
        "SELECT t.team_id, t.team_name, t.team_type, t.leader, t.contact, t.status, "
        "       t.disaster_id, d.disaster_name "
        "FROM response_teams t LEFT JOIN disasters d ON d.disaster_id = t.disaster_id "
        "ORDER BY t.team_name")
    members = query(
        "SELECT member_id, team_id, full_name, role, contact "
        "FROM team_members ORDER BY full_name")
    by_team = {t["team_id"]: [] for t in teams}
    for m in members:
        by_team[m["team_id"]].append(m)
    for t in teams:
        t["members"] = by_team[t["team_id"]]
    return teams


# ---------- public pages (read-only) ----------
@app.route("/")
def index():
    return render_template("public.html", teams=load_teams())


# ---------- login ----------
@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        user = query(
            "SELECT u.user_id, u.password_hash, g.group_name "
            "FROM users u JOIN user_groups g ON g.group_id = u.group_id "
            "WHERE u.username = %s", (request.form.get("username", "").strip(),), one=True)
        if (user and check_password_hash(user["password_hash"], request.form.get("password", ""))
                and user["group_name"].lower() in STAFF_GROUPS):
            session.clear()
            session["user_id"] = user["user_id"]
            return redirect(url_for("staff"))
        flash("Wrong username or password, or not a staff account.", "error")
    return render_template("login.html")


@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    return redirect(url_for("index"))


# ---------- staff pages (can edit) ----------
@app.route("/staff")
@staff_required
def staff():
    disasters = query("SELECT disaster_id, disaster_name FROM disasters ORDER BY disaster_name")
    return render_template("staff.html", teams=load_teams(), disasters=disasters,
                           statuses=TEAM_STATUSES)


@app.route("/staff/team/new", methods=["POST"])
@staff_required
def team_new():
    f = request.form
    name = f.get("team_name", "").strip()
    ttype = f.get("team_type", "").strip()
    status = f.get("status")
    if not name or not ttype or status not in TEAM_STATUSES:
        flash("Team name, type and a valid status are required.", "error")
        return redirect(url_for("staff"))
    execute(
        "INSERT INTO response_teams (team_name, team_type, disaster_id, leader, contact, status) "
        "VALUES (%s, %s, %s, %s, %s, %s)",
        (name, ttype, to_int(f.get("disaster_id")), f.get("leader", "").strip() or None,
         f.get("contact", "").strip() or None, status))
    flash(f"Team '{name}' created.", "ok")
    return redirect(url_for("staff"))


@app.route("/staff/team/<int:team_id>/update", methods=["POST"])
@staff_required
def team_update(team_id):
    f = request.form
    if f.get("status") not in TEAM_STATUSES:
        abort(400)
    execute(
        "UPDATE response_teams SET status = %s, disaster_id = %s, leader = %s "
        "WHERE team_id = %s",
        (f["status"], to_int(f.get("disaster_id")), f.get("leader", "").strip() or None, team_id))
    flash("Team updated.", "ok")
    return redirect(url_for("staff"))


@app.route("/staff/member/add", methods=["POST"])
@staff_required
def member_add():
    f = request.form
    team_id, name = to_int(f.get("team_id")), f.get("full_name", "").strip()
    if team_id is None or not name:
        flash("Team and full name are required.", "error")
        return redirect(url_for("staff"))
    execute(
        "INSERT INTO team_members (team_id, full_name, role, contact) VALUES (%s, %s, %s, %s)",
        (team_id, name, f.get("role", "").strip() or None, f.get("contact", "").strip() or None))
    flash(f"{name} added to the team.", "ok")
    return redirect(url_for("staff"))


@app.route("/staff/member/<int:member_id>/update", methods=["POST"])
@staff_required
def member_update(member_id):
    f = request.form
    team_id = to_int(f.get("team_id"))
    if team_id is None:
        abort(400)
    execute("UPDATE team_members SET team_id = %s, role = %s WHERE member_id = %s",
            (team_id, f.get("role", "").strip() or None, member_id))
    flash("Member updated.", "ok")
    return redirect(url_for("staff"))


@app.route("/staff/member/<int:member_id>/delete", methods=["POST"])
@staff_required
def member_delete(member_id):
    execute("DELETE FROM team_members WHERE member_id = %s", (member_id,))
    flash("Member removed.", "ok")
    return redirect(url_for("staff"))


if __name__ == "__main__":
    app.run(debug=True)
