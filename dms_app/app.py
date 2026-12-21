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
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
    SESSION_COOKIE_SECURE=bool(os.environ.get("RENDER")),   # HTTPS-only cookie once hosted on Render
)

STAFF_GROUPS = {"staff", "admin"}          # user_groups.group_name values allowed to edit
TEAM_STATUSES = ["Available", "Deployed", "On standby", "Off duty"]
TASK_STATUSES = ["Pending", "In progress", "Done"]
SEVERITIES = ["Low", "Medium", "High", "Critical"]
DISASTER_STATUSES = ["Active", "Contained", "Resolved"]
INJURY_STATUSES = ["None", "Minor", "Serious", "Critical"]
ASSISTANCE_STATUSES = ["Not assisted", "In progress", "Assisted"]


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


def run(sql, params, ok=None, err="That change could not be saved."):
    """Execute a write; on a database error roll back and show a message instead of crashing."""
    try:
        execute(sql, params)
    except psycopg2.errors.RaiseException as exc:
        # a rule written in the database (trigger or procedure) refused the change: show its message
        get_db().rollback()
        flash(exc.diag.message_primary, "error")
        return False
    except psycopg2.Error:
        get_db().rollback()
        flash(err, "error")
        return False
    if ok:
        flash(ok, "ok")
    return True


def call(sql, params=()):
    """Run a stored procedure (CALL ...) and return its OUT parameters as a dict.
    Raises psycopg2.errors.RaiseException when the procedure refuses the request.
    Does NOT commit: the caller commits, so several steps can share one transaction."""
    with get_db().cursor() as cur:
        cur.execute(sql, params)
        return cur.fetchone() if cur.description else {}


def to_int(value):
    """Form value -> int, or None when blank/invalid."""
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def text(name):
    """Stripped form value, or None when blank."""
    return request.form.get(name, "").strip() or None


def one_of(name, allowed):
    """Form value if it is in the allowed list, else None."""
    value = request.form.get(name)
    return value if value in allowed else None


def back(endpoint, message=None, category="error"):
    if message:
        flash(message, category)
    return redirect(url_for(endpoint))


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
    tasks = query(
        "SELECT k.task_id, k.team_id, k.title, k.description, k.status, k.assigned_to, "
        "       m.full_name AS assignee "
        "FROM tasks k LEFT JOIN team_members m ON m.member_id = k.assigned_to "
        "ORDER BY (k.status = 'Done'), k.created_at")
    members_by_team = {t["team_id"]: [] for t in teams}
    tasks_by_team = {t["team_id"]: [] for t in teams}
    for m in members:
        members_by_team[m["team_id"]].append(m)
    for k in tasks:
        tasks_by_team[k["team_id"]].append(k)
    for t in teams:
        t["members"] = members_by_team[t["team_id"]]
        t["tasks"] = tasks_by_team[t["team_id"]]
    return teams


def disaster_choices():
    return query("SELECT disaster_id, disaster_name FROM disasters ORDER BY disaster_name")


# ---------- public pages (read-only) ----------
@app.route("/")
def index():
    disasters = query(
        "SELECT d.disaster_id, d.disaster_name, d.disaster_type, d.location, d.severity, "
        "  risk_level(d.severity) AS risk, "
        "  (SELECT COUNT(*) FROM victims v WHERE v.disaster_id = d.disaster_id) AS victims, "
        "  (SELECT COUNT(*) FROM victims v WHERE v.disaster_id = d.disaster_id "
        "     AND v.assistance_status = 'Assisted') AS assisted "
        "FROM disasters d WHERE d.status = 'Active' ORDER BY d.date_reported DESC")
    return render_template("public.html", teams=load_teams(), disasters=disasters)


@app.route("/shelters")
def public_shelters():
    shelters = query(
        "SELECT s.shelter_id, s.shelter_name, s.location, s.capacity, s.current_occupancy, "
        "       shelter_available(s.shelter_id) AS free_places, d.disaster_name "
        "FROM shelters s JOIN disasters d ON d.disaster_id = s.disaster_id "
        "ORDER BY d.disaster_name, s.shelter_name")
    return render_template("public_shelters.html", shelters=shelters)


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


# ---------- staff: teams, members, tasks ----------
@app.route("/staff")
@staff_required
def staff():
    return render_template("staff.html", teams=load_teams(), disasters=disaster_choices(),
                           statuses=TEAM_STATUSES, task_statuses=TASK_STATUSES)


@app.route("/staff/team/new", methods=["POST"])
@staff_required
def team_new():
    name, ttype, status = text("team_name"), text("team_type"), one_of("status", TEAM_STATUSES)
    if not name or not ttype or status is None:
        return back("staff", "Team name, type and a valid status are required.")
    run("INSERT INTO response_teams (team_name, team_type, disaster_id, leader, contact, status) "
        "VALUES (%s, %s, %s, %s, %s, %s)",
        (name, ttype, to_int(request.form.get("disaster_id")), text("leader"),
         text("contact"), status), ok=f"Team '{name}' created.")
    return redirect(url_for("staff"))


@app.route("/staff/team/<int:team_id>/update", methods=["POST"])
@staff_required
def team_update(team_id):
    status = one_of("status", TEAM_STATUSES)
    if status is None:
        abort(400)
    run("UPDATE response_teams SET status = %s, disaster_id = %s, leader = %s "
        "WHERE team_id = %s",
        (status, to_int(request.form.get("disaster_id")), text("leader"), team_id),
        ok="Team updated.")
    return redirect(url_for("staff"))


@app.route("/staff/member/add", methods=["POST"])
@staff_required
def member_add():
    team_id, name = to_int(request.form.get("team_id")), text("full_name")
    if team_id is None or not name:
        return back("staff", "Team and full name are required.")
    run("INSERT INTO team_members (team_id, full_name, role, contact) VALUES (%s, %s, %s, %s)",
        (team_id, name, text("role"), text("contact")), ok=f"{name} added to the team.")
    return redirect(url_for("staff"))


@app.route("/staff/member/<int:member_id>/update", methods=["POST"])
@staff_required
def member_update(member_id):
    team_id = to_int(request.form.get("team_id"))
    if team_id is None:
        abort(400)
    db = get_db()
    try:
        with db.cursor() as cur:
            cur.execute("UPDATE team_members SET team_id = %s, role = %s WHERE member_id = %s",
                        (team_id, text("role"), member_id))
            # a task can only be assigned to someone on the task's own team
            cur.execute("UPDATE tasks SET assigned_to = NULL "
                        "WHERE assigned_to = %s AND team_id <> %s", (member_id, team_id))
        db.commit()
    except psycopg2.Error:
        db.rollback()
        return back("staff", "Could not update that member.")
    return back("staff", "Member updated.", "ok")


@app.route("/staff/member/<int:member_id>/delete", methods=["POST"])
@staff_required
def member_delete(member_id):
    run("DELETE FROM team_members WHERE member_id = %s", (member_id,), ok="Member removed.")
    return redirect(url_for("staff"))


def member_on_team(member_id, team_id):
    return query("SELECT 1 FROM team_members WHERE member_id = %s AND team_id = %s",
                 (member_id, team_id), one=True) is not None


@app.route("/staff/task/add", methods=["POST"])
@staff_required
def task_add():
    team_id, title = to_int(request.form.get("team_id")), text("title")
    assignee = to_int(request.form.get("assigned_to"))
    if team_id is None or not title:
        return back("staff", "A task needs a title.")
    if assignee is not None and not member_on_team(assignee, team_id):
        return back("staff", "That person is not on this team.")
    run("INSERT INTO tasks (team_id, assigned_to, created_by, title, description) "
        "VALUES (%s, %s, %s, %s, %s)",
        (team_id, assignee, g.user["user_id"], title, text("description")),
        ok="Task added.", err="Could not add the task (is the title under 150 characters?).")
    return redirect(url_for("staff"))


@app.route("/staff/task/<int:task_id>/update", methods=["POST"])
@staff_required
def task_update(task_id):
    task = query("SELECT team_id FROM tasks WHERE task_id = %s", (task_id,), one=True)
    status = one_of("status", TASK_STATUSES)
    if task is None:
        abort(404)
    if status is None:
        abort(400)
    assignee = to_int(request.form.get("assigned_to"))
    if assignee is not None and not member_on_team(assignee, task["team_id"]):
        return back("staff", "That person is not on this team.")
    run("UPDATE tasks SET status = %s, assigned_to = %s WHERE task_id = %s",
        (status, assignee, task_id), ok="Task updated.")
    return redirect(url_for("staff"))


@app.route("/staff/task/<int:task_id>/delete", methods=["POST"])
@staff_required
def task_delete(task_id):
    run("DELETE FROM tasks WHERE task_id = %s", (task_id,), ok="Task deleted.")
    return redirect(url_for("staff"))


# ---------- staff: disasters ----------
@app.route("/staff/disasters")
@staff_required
def staff_disasters():
    disasters = query("SELECT * FROM disasters ORDER BY date_reported DESC")
    return render_template("staff_disasters.html", disasters=disasters,
                           severities=SEVERITIES, statuses=DISASTER_STATUSES)


@app.route("/staff/disaster/new", methods=["POST"])
@staff_required
def disaster_new():
    name, dtype, location = text("disaster_name"), text("disaster_type"), text("location")
    severity, status = one_of("severity", SEVERITIES), one_of("status", DISASTER_STATUSES)
    if not (name and dtype and location and severity and status):
        return back("staff_disasters", "Name, type, location, severity and status are required.")
    run("INSERT INTO disasters (reported_by, disaster_name, disaster_type, location, severity, status) "
        "VALUES (%s, %s, %s, %s, %s, %s)",
        (g.user["user_id"], name, dtype, location, severity, status), ok=f"'{name}' reported.")
    return redirect(url_for("staff_disasters"))


@app.route("/staff/disaster/<int:disaster_id>/update", methods=["POST"])
@staff_required
def disaster_update(disaster_id):
    severity, status = one_of("severity", SEVERITIES), one_of("status", DISASTER_STATUSES)
    if severity is None or status is None:
        abort(400)
    db = get_db()
    try:
        # procedure update_disaster_status also frees the teams when a disaster is resolved
        released = call("CALL update_disaster_status(%s, %s, NULL)", (disaster_id, status))
        execute("UPDATE disasters SET severity = %s WHERE disaster_id = %s", (severity, disaster_id))
    except psycopg2.errors.RaiseException as exc:
        db.rollback()
        return back("staff_disasters", exc.diag.message_primary)
    except psycopg2.Error:
        db.rollback()
        return back("staff_disasters", "That change could not be saved.")
    msg = "Disaster updated."
    if released and released["p_teams_released"]:
        msg += f" {released['p_teams_released']} team(s) set back to Available."
    return back("staff_disasters", msg, "ok")


# ---------- staff: shelters ----------
def read_shelter_numbers():
    """Return (capacity, occupancy) from the form, or None if invalid."""
    capacity = to_int(request.form.get("capacity"))
    occupancy = to_int(request.form.get("current_occupancy") or "0")
    if capacity is None or occupancy is None or capacity < 0 or not 0 <= occupancy <= capacity:
        return None
    return capacity, occupancy


@app.route("/staff/shelters")
@staff_required
def staff_shelters():
    shelters = query(
        "SELECT s.*, d.disaster_name, shelter_available(s.shelter_id) AS free_places FROM shelters s "
        "JOIN disasters d ON d.disaster_id = s.disaster_id "
        "ORDER BY d.disaster_name, s.shelter_name")
    return render_template("staff_shelters.html", shelters=shelters, disasters=disaster_choices())


@app.route("/staff/shelter/new", methods=["POST"])
@staff_required
def shelter_new():
    disaster_id, name, location = to_int(request.form.get("disaster_id")), text("shelter_name"), text("location")
    numbers = read_shelter_numbers()
    if disaster_id is None or not name or not location:
        return back("staff_shelters", "Disaster, name and location are required.")
    if numbers is None:
        return back("staff_shelters", "Capacity must be 0 or more, and occupancy cannot exceed capacity.")
    run("INSERT INTO shelters (disaster_id, shelter_name, location, capacity, current_occupancy) "
        "VALUES (%s, %s, %s, %s, %s)", (disaster_id, name, location, *numbers),
        ok=f"Shelter '{name}' added.")
    return redirect(url_for("staff_shelters"))


@app.route("/staff/shelter/<int:shelter_id>/update", methods=["POST"])
@staff_required
def shelter_update(shelter_id):
    numbers = read_shelter_numbers()
    if numbers is None:
        return back("staff_shelters", "Capacity must be 0 or more, and occupancy cannot exceed capacity.")
    run("UPDATE shelters SET capacity = %s, current_occupancy = %s WHERE shelter_id = %s",
        (*numbers, shelter_id), ok="Shelter updated.")
    return redirect(url_for("staff_shelters"))


@app.route("/staff/shelter/<int:shelter_id>/admit", methods=["POST"])
@staff_required
def shelter_admit(shelter_id):
    people = to_int(request.form.get("people"))
    if people is None or people <= 0:
        return back("staff_shelters", "Enter how many people to admit (1 or more).")
    db = get_db()
    try:
        row = call("CALL admit_to_shelter(%s, %s, NULL)", (shelter_id, people))   # checks capacity
        db.commit()
    except psycopg2.errors.RaiseException as exc:
        db.rollback()
        return back("staff_shelters", exc.diag.message_primary)
    except psycopg2.Error:
        db.rollback()
        return back("staff_shelters", "That change could not be saved.")
    return back("staff_shelters", f"{people} admitted. {row['p_free_space']} places left.", "ok")


@app.route("/staff/shelter/<int:shelter_id>/delete", methods=["POST"])
@staff_required
def shelter_delete(shelter_id):
    run("DELETE FROM shelters WHERE shelter_id = %s", (shelter_id,), ok="Shelter deleted.",
        err="This shelter is used by recorded distributions, so it cannot be deleted.")
    return redirect(url_for("staff_shelters"))


# ---------- staff: victims (personal data - staff only) ----------
def read_age():
    """Return (ok, age). Blank age is allowed."""
    raw = request.form.get("age", "").strip()
    if not raw:
        return True, None
    age = to_int(raw)
    return (age is not None and 0 <= age <= 130), age


@app.route("/staff/victims")
@staff_required
def staff_victims():
    disaster_id = to_int(request.args.get("disaster_id"))
    sql = ("SELECT v.*, d.disaster_name FROM victims v "
           "JOIN disasters d ON d.disaster_id = v.disaster_id ")
    params = ()
    if disaster_id is not None:
        sql += "WHERE v.disaster_id = %s "
        params = (disaster_id,)
    victims = query(sql + "ORDER BY v.full_name", params)
    return render_template("staff_victims.html", victims=victims, disasters=disaster_choices(),
                           selected_disaster=disaster_id, injuries=INJURY_STATUSES,
                           assistances=ASSISTANCE_STATUSES)


@app.route("/staff/victim/new", methods=["POST"])
@staff_required
def victim_new():
    disaster_id, name = to_int(request.form.get("disaster_id")), text("full_name")
    injury, assistance = one_of("injury_status", INJURY_STATUSES), one_of("assistance_status", ASSISTANCE_STATUSES)
    age_ok, age = read_age()
    if disaster_id is None or not name or injury is None or assistance is None:
        return back("staff_victims", "Disaster, full name, injury and assistance status are required.")
    if not age_ok:
        return back("staff_victims", "Age must be a number between 0 and 130.")
    db = get_db()
    try:
        # procedure register_victim refuses resolved disasters and returns the new id
        row = call("CALL register_victim(%s, %s, %s, %s, %s, %s, NULL)",
                   (disaster_id, name, age, text("contact"), injury, g.user["user_id"]))
        if assistance != "Not assisted":
            with db.cursor() as cur:
                cur.execute("UPDATE victims SET assistance_status = %s WHERE victim_id = %s",
                            (assistance, row["p_victim_id"]))
        db.commit()
    except psycopg2.errors.RaiseException as exc:
        db.rollback()
        return back("staff_victims", exc.diag.message_primary)
    except psycopg2.Error:
        db.rollback()
        return back("staff_victims", "That change could not be saved.")
    return back("staff_victims", f"{name} registered.", "ok")


@app.route("/staff/victim/<int:victim_id>/update", methods=["POST"])
@staff_required
def victim_update(victim_id):
    injury, assistance = one_of("injury_status", INJURY_STATUSES), one_of("assistance_status", ASSISTANCE_STATUSES)
    age_ok, age = read_age()
    if injury is None or assistance is None:
        abort(400)
    if not age_ok:
        return back("staff_victims", "Age must be a number between 0 and 130.")
    run("UPDATE victims SET age = %s, contact = %s, injury_status = %s, assistance_status = %s "
        "WHERE victim_id = %s", (age, text("contact"), injury, assistance, victim_id),
        ok="Victim updated.")
    return redirect(url_for("staff_victims"))


@app.route("/staff/victim/<int:victim_id>/delete", methods=["POST"])
@staff_required
def victim_delete(victim_id):
    run("DELETE FROM victims WHERE victim_id = %s", (victim_id,), ok="Victim removed.",
        err="This person has recorded distributions, so they cannot be deleted.")
    return redirect(url_for("staff_victims"))


# ---------- staff: resources ----------
@app.route("/staff/resources")
@staff_required
def staff_resources():
    resources = query("SELECT * FROM resources ORDER BY category NULLS LAST, resource_name")
    return render_template("staff_resources.html", resources=resources)


@app.route("/staff/resource/new", methods=["POST"])
@staff_required
def resource_new():
    name, unit, qty = text("resource_name"), text("unit"), to_int(request.form.get("quantity_available") or "0")
    if not name or not unit or qty is None or qty < 0:
        return back("staff_resources", "Name, unit and a stock of 0 or more are required.")
    run("INSERT INTO resources (resource_name, category, quantity_available, unit) "
        "VALUES (%s, %s, %s, %s)", (name, text("category"), qty, unit), ok=f"'{name}' added.")
    return redirect(url_for("staff_resources"))


@app.route("/staff/resource/<int:resource_id>/update", methods=["POST"])
@staff_required
def resource_update(resource_id):
    qty = to_int(request.form.get("quantity_available"))
    if qty is None or qty < 0:
        return back("staff_resources", "Stock must be a number, 0 or more.")
    run("UPDATE resources SET quantity_available = %s WHERE resource_id = %s",
        (qty, resource_id), ok="Stock updated.")
    return redirect(url_for("staff_resources"))


@app.route("/staff/resource/<int:resource_id>/restock", methods=["POST"])
@staff_required
def resource_restock(resource_id):
    qty = to_int(request.form.get("quantity"))
    if qty is None or qty <= 0:
        return back("staff_resources", "Enter a restock quantity above 0.")
    db = get_db()
    try:
        row = call("CALL restock_resource(%s, %s, NULL)", (resource_id, qty))
        db.commit()
    except psycopg2.errors.RaiseException as exc:
        db.rollback()
        return back("staff_resources", exc.diag.message_primary)
    except psycopg2.Error:
        db.rollback()
        return back("staff_resources", "That change could not be saved.")
    return back("staff_resources", f"Restocked. New stock: {row['p_new_stock']}.", "ok")


@app.route("/staff/resource/<int:resource_id>/delete", methods=["POST"])
@staff_required
def resource_delete(resource_id):
    run("DELETE FROM resources WHERE resource_id = %s", (resource_id,), ok="Resource deleted.",
        err="This resource appears in recorded distributions, so it cannot be deleted.")
    return redirect(url_for("staff_resources"))


# ---------- staff: relief distributions ----------
@app.route("/staff/distributions")
@staff_required
def staff_distributions():
    distributions = query(
        "SELECT rd.distribution_id, rd.distribution_date, v.full_name AS victim, "
        "       s.shelter_name, u.username AS recorded_by, "
        "       COALESCE(string_agg(r.resource_name || ' x ' || di.quantity || ' ' || r.unit, "
        "                           ', ' ORDER BY r.resource_name), '') AS item_list "
        "FROM relief_distributions rd "
        "JOIN victims v ON v.victim_id = rd.victim_id "
        "LEFT JOIN shelters s ON s.shelter_id = rd.shelter_id "
        "JOIN users u ON u.user_id = rd.recorded_by "
        "LEFT JOIN distribution_items di ON di.distribution_id = rd.distribution_id "
        "LEFT JOIN resources r ON r.resource_id = di.resource_id "
        "GROUP BY rd.distribution_id, v.full_name, s.shelter_name, u.username "
        "ORDER BY rd.distribution_date DESC LIMIT 50")
    return render_template(
        "staff_distributions.html", distributions=distributions,
        victims=query("SELECT victim_id, full_name FROM victims ORDER BY full_name"),
        shelters=query("SELECT shelter_id, shelter_name FROM shelters ORDER BY shelter_name"),
        resources=query("SELECT * FROM resources ORDER BY resource_name"))


@app.route("/staff/distribution/new", methods=["POST"])
@staff_required
def distribution_new():
    victim_id, shelter_id = to_int(request.form.get("victim_id")), to_int(request.form.get("shelter_id"))
    if victim_id is None:
        return back("staff_distributions", "Choose a victim.")

    items = {}                                   # resource_id -> total quantity
    for rid, qty in zip(request.form.getlist("resource_id"), request.form.getlist("quantity")):
        rid, qty = to_int(rid), to_int(qty)
        if rid is None and qty is None:
            continue                             # empty row
        if rid is None or qty is None or qty <= 0:
            return back("staff_distributions", "Each item needs a resource and a quantity above 0.")
        items[rid] = items.get(rid, 0) + qty
    if not items:
        return back("staff_distributions", "Add at least one item.")

    db = get_db()
    try:
        with db.cursor() as cur:
            cur.execute("INSERT INTO relief_distributions (victim_id, shelter_id, recorded_by) "
                        "VALUES (%s, %s, %s) RETURNING distribution_id",
                        (victim_id, shelter_id, g.user["user_id"]))
            dist_id = cur.fetchone()["distribution_id"]
            for rid, qty in items.items():
                # the database trigger trg_update_stock takes the stock off, and refuses
                # (RaiseException) when there is not enough, which rolls everything back
                cur.execute("INSERT INTO distribution_items (distribution_id, resource_id, quantity) "
                            "VALUES (%s, %s, %s)", (dist_id, rid, qty))
        db.commit()
    except psycopg2.errors.RaiseException as exc:
        db.rollback()
        return back("staff_distributions", exc.diag.message_primary)
    except psycopg2.Error:
        db.rollback()
        return back("staff_distributions", "Could not record that distribution.")
    return back("staff_distributions", "Distribution recorded and stock updated.", "ok")


@app.route("/staff/distribution/<int:distribution_id>/delete", methods=["POST"])
@staff_required
def distribution_delete(distribution_id):
    db = get_db()
    try:
        with db.cursor() as cur:
            # deleting the items fires trg_update_stock, which puts the stock back
            cur.execute("DELETE FROM distribution_items WHERE distribution_id = %s", (distribution_id,))
            cur.execute("DELETE FROM relief_distributions WHERE distribution_id = %s", (distribution_id,))
        db.commit()
    except psycopg2.Error:
        db.rollback()
        return back("staff_distributions", "Could not delete that record.")
    return back("staff_distributions", "Distribution deleted and stock returned.", "ok")


# ---------- staff: reports (the team's management queries + stored procedure) ----------
QUERY_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "sql", "07_select_queries.sql")


def load_report_queries():
    """Split sql/07_select_queries.sql into blocks that start with '-- Qn. Title'."""
    import re
    blocks, current = [], None
    with open(QUERY_FILE, encoding="utf-8") as fh:
        for line in fh:
            m = re.match(r"--\s*(Q\d+)\.\s*(.+)", line)
            if m:
                current = {"code": m.group(1), "title": m.group(2).strip(), "sql": ""}
                blocks.append(current)
            elif current is not None and not line.startswith("-- ====="):
                current["sql"] += line
    for b in blocks:
        b["sql"] = b["sql"].strip()
    return blocks


@app.route("/staff/reports")
@staff_required
def staff_reports():
    reports = []
    for b in load_report_queries():
        rows = query(b["sql"])                      # fixed text from our own file, no user input
        reports.append({**b, "columns": list(rows[0].keys()) if rows else [], "rows": rows})
    overview = query("SELECT * FROM v_disaster_overview ORDER BY disaster_id")
    summary = None
    disaster_id = to_int(request.args.get("disaster_id"))
    if disaster_id is not None:
        try:
            summary = call("CALL disaster_summary(%s, NULL, NULL, NULL, NULL, NULL, NULL, NULL)",
                           (disaster_id,))
            get_db().commit()
        except psycopg2.errors.RaiseException as exc:
            get_db().rollback()
            flash(exc.diag.message_primary, "error")
    return render_template("staff_reports.html", reports=reports, overview=overview,
                           summary=summary, disasters=disaster_choices(), selected=disaster_id)


if __name__ == "__main__":
    app.run(debug=True)
