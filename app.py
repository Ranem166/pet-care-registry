"""
Pet Care & Adoption Registry - Python (Flask) backend
CS351 Deliverable 3C

This file does exactly what src/server.js did in the Node.js version:
  * it connects to the MySQL database pet_care_registry,
  * it answers the same /api/... URLs with the same JSON,
  * it serves the SAME public/ folder (index.html, app.js, styles.css),
    so the interface in the browser looks and works exactly the same.

Comments that start with "JS:" show which part of server.js the code replaces.
"""

import hashlib
import hmac
import os
import re
import secrets
import time
from base64 import urlsafe_b64encode
from datetime import datetime, timezone

import pymysql
import pymysql.cursors
from pymysql.constants import FIELD_TYPE
from pymysql.converters import conversions
from dotenv import load_dotenv
from flask import Flask, g, jsonify, request, send_from_directory

# ---------------------------------------------------------------------------
# 1. Settings from the .env file
#    JS: require("dotenv").config();  const host = process.env.HOST ...
# ---------------------------------------------------------------------------
load_dotenv()

HOST = os.getenv("HOST") or "127.0.0.1"
PORT = int(os.getenv("PORT") or 3000)
SESSION_SECRET = os.getenv("SESSION_SECRET") or "local-coursework-session-key-change-me"
PUBLIC_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "public")

DB_SETTINGS = {
    "host": os.getenv("DB_HOST") or "127.0.0.1",
    "port": int(os.getenv("DB_PORT") or 3306),
    "database": os.getenv("DB_NAME") or "pet_care_registry",
    "user": os.getenv("DB_USER") or "root",
    "password": os.getenv("DB_PASSWORD") or "",
    "charset": "utf8mb4",
}

# JS: dateStrings: true, decimalNumbers: true
# Return DATE / TIME values as plain text like "2026-12-05" and "09:30:00"
# (the same as the Node version), and DECIMAL values as normal numbers.
DB_CONVERSIONS = dict(conversions)
for date_type in (FIELD_TYPE.DATE, FIELD_TYPE.TIME, FIELD_TYPE.DATETIME, FIELD_TYPE.TIMESTAMP):
    DB_CONVERSIONS[date_type] = str
DB_CONVERSIONS[FIELD_TYPE.NEWDECIMAL] = float
DB_CONVERSIONS[FIELD_TYPE.DECIMAL] = float

app = Flask(__name__, static_folder=None)
app.json.sort_keys = False                    # keep JSON keys in the same order as the SELECT
app.config["MAX_CONTENT_LENGTH"] = 40 * 1024  # JS: express.json({ limit: "40kb" })


# ---------------------------------------------------------------------------
# 2. THE DATABASE CONNECTION  (this is where the database meets the app)
#    JS: const pool = mysql.createPool({...});  pool.execute(sql, params)
#
#    get_db() opens ONE connection to MySQL for the current web request.
#    run_query() sends an SQL statement with "?" values and returns the rows
#    as a list of dictionaries, e.g. [{"pet_id": 1, "name": "Luna"}, ...].
#    close_db() closes the connection when the request is finished.
# ---------------------------------------------------------------------------
def get_db():
    if "db" not in g:
        g.db = pymysql.connect(
            **DB_SETTINGS,
            cursorclass=pymysql.cursors.DictCursor,
            autocommit=True,
            conv=DB_CONVERSIONS,
        )
    return g.db


@app.teardown_appcontext
def close_db(_error):
    db = g.pop("db", None)
    if db is not None:
        db.close()


def run_query(sql, params=()):
    """Run a SELECT and return all rows.  JS: const [rows] = await pool.execute(sql, params)"""
    with get_db().cursor() as cursor:
        # PyMySQL writes placeholders as %s instead of ?, so we swap them here.
        # The values are still sent separately and escaped (no SQL injection).
        cursor.execute(sql.replace("?", "%s"), tuple(params))
        return cursor.fetchall()


def run_change(sql, params=()):
    """Run INSERT / UPDATE / DELETE.  Returns (new_id, affected_rows).
    JS: const [result] = await pool.execute(sql, params); result.insertId, result.affectedRows"""
    with get_db().cursor() as cursor:
        affected = cursor.execute(sql.replace("?", "%s"), tuple(params))
        return cursor.lastrowid, affected


# ---------------------------------------------------------------------------
# 3. Sessions (who is logged in)   JS: const sessions = new Map(); ...
# ---------------------------------------------------------------------------
sessions = {}
SESSION_COOKIE = "pet_registry_session"
SESSION_TTL_SECONDS = 8 * 60 * 60
STAFF_ROLES = {"administrator", "clinic_staff", "veterinarian", "shelter_staff"}


# ---------------------------------------------------------------------------
# 4. Record groups (tables) shown in the interface - same SQL as server.js
#    JS: const resources = { owners: {...}, pets: {...}, ... }
# ---------------------------------------------------------------------------
RESOURCES = {
    "owners": {
        "title": "Owners", "table": "OWNER", "id": "owner_id", "alias": "o",
        "select": """SELECT o.owner_id, CONCAT_WS(' ', o.first_name, o.last_name) AS owner_name,
                    o.first_name, o.last_name, o.phone, o.email, o.address, o.user_id,
                    ua.username AS account_username
             FROM OWNER o LEFT JOIN USER_ACCOUNT ua ON ua.user_id = o.user_id""",
        "search": ["o.first_name", "o.last_name", "o.phone", "o.email"],
        "scope": {"owner": "o.user_id = ?"},
        "columns": ["owner_name", "phone", "email", "address", "account_username"],
        "fields": [
            {"name": "first_name", "label": "First name", "type": "text", "required": True},
            {"name": "last_name", "label": "Last name", "type": "text", "required": True},
            {"name": "phone", "label": "Phone", "type": "tel", "required": True},
            {"name": "email", "label": "Email", "type": "email"},
            {"name": "address", "label": "Address", "type": "text"},
            {"name": "user_id", "label": "Login account", "type": "select", "source": "accounts", "optional": True},
        ],
    },
    "pets": {
        "title": "Pets", "table": "PET", "id": "pet_id", "alias": "p",
        "select": """SELECT p.pet_id, p.name, p.species, p.breed, p.birth_date, p.gender,
                    p.health_status, p.owner_id,
                    CONCAT_WS(' ', o.first_name, o.last_name) AS owner_name,
                    TIMESTAMPDIFF(YEAR, p.birth_date, CURDATE()) AS age,
                    (SELECT l.adoption_status FROM ADOPTION_LISTING l
                       WHERE l.pet_id = p.pet_id
                       ORDER BY l.listing_date DESC, l.listing_id DESC LIMIT 1) AS adoption_status
             FROM PET p LEFT JOIN OWNER o ON o.owner_id = p.owner_id""",
        "search": ["p.name", "p.species", "p.breed", "p.health_status", "o.first_name", "o.last_name"],
        "scope": {"owner": "p.owner_id = ?"},
        "columns": ["name", "species", "breed", "age", "health_status", "owner_name", "adoption_status"],
        "fields": [
            {"name": "name", "label": "Pet name", "type": "text", "required": True},
            {"name": "species", "label": "Species", "type": "text", "required": True},
            {"name": "breed", "label": "Breed", "type": "text"},
            {"name": "birth_date", "label": "Birth date", "type": "date", "required": True},
            {"name": "gender", "label": "Gender", "type": "select", "options": ["Female", "Male", "Unknown"], "optional": True},
            {"name": "health_status", "label": "Health status", "type": "text"},
            {"name": "owner_id", "label": "Owner", "type": "select", "source": "owners", "optional": True},
        ],
    },
    "appointments": {
        "title": "Appointments", "table": "APPOINTMENT", "id": "appointment_id", "alias": "a",
        "select": """SELECT a.appointment_id, a.appt_date, a.start_time, a.end_time, a.reason, a.status,
                    a.pet_id, p.name AS pet_name, a.vet_id,
                    CONCAT_WS(' ', v.first_name, v.last_name) AS veterinarian,
                    c.clinic_name
             FROM APPOINTMENT a
             JOIN PET p ON p.pet_id = a.pet_id
             JOIN VETERINARIAN v ON v.vet_id = a.vet_id
             JOIN CLINIC c ON c.clinic_id = v.clinic_id""",
        "search": ["p.name", "v.first_name", "v.last_name", "c.clinic_name", "a.reason", "a.status"],
        "scope": {"owner": "a.pet_id IN (SELECT pet_id FROM PET WHERE owner_id = ?)"},
        "columns": ["appt_date", "start_time", "pet_name", "veterinarian", "clinic_name", "reason", "status"],
        "fields": [
            {"name": "appt_date", "label": "Date", "type": "date", "required": True},
            {"name": "start_time", "label": "Start time", "type": "time", "required": True},
            {"name": "end_time", "label": "End time", "type": "time", "required": True},
            {"name": "reason", "label": "Reason", "type": "text"},
            {"name": "status", "label": "Status", "type": "select", "options": ["scheduled", "completed", "cancelled"], "default": "scheduled", "required": True},
            {"name": "pet_id", "label": "Pet", "type": "select", "source": "pets", "required": True},
            {"name": "vet_id", "label": "Veterinarian", "type": "select", "source": "veterinarians", "required": True},
        ],
    },
    "vaccinations": {
        "title": "Vaccinations", "table": "VACCINATION", "id": "vaccination_id", "alias": "v",
        "select": """SELECT v.vaccination_id, v.vaccine_type, v.administration_date, v.next_due_date,
                    v.pet_id, p.name AS pet_name, v.vet_id,
                    CONCAT_WS(' ', vt.first_name, vt.last_name) AS veterinarian
             FROM VACCINATION v
             JOIN PET p ON p.pet_id = v.pet_id
             JOIN VETERINARIAN vt ON vt.vet_id = v.vet_id""",
        "search": ["v.vaccine_type", "p.name", "vt.first_name", "vt.last_name"],
        "scope": {"owner": "v.pet_id IN (SELECT pet_id FROM PET WHERE owner_id = ?)"},
        "columns": ["pet_name", "vaccine_type", "administration_date", "next_due_date", "veterinarian"],
        "fields": [
            {"name": "vaccine_type", "label": "Vaccine", "type": "text", "required": True},
            {"name": "administration_date", "label": "Given on", "type": "date", "required": True},
            {"name": "next_due_date", "label": "Next due", "type": "date", "optional": True},
            {"name": "pet_id", "label": "Pet", "type": "select", "source": "pets", "required": True},
            {"name": "vet_id", "label": "Veterinarian", "type": "select", "source": "veterinarians", "required": True},
        ],
    },
    "medical_records": {
        "title": "Medical records", "table": "MEDICAL_RECORD", "id": "record_id", "alias": "m",
        "select": """SELECT m.record_id, m.visit_date, m.diagnosis, m.treatment, m.visit_notes,
                    m.pet_id, p.name AS pet_name, m.vet_id,
                    CONCAT_WS(' ', v.first_name, v.last_name) AS veterinarian,
                    m.appointment_id
             FROM MEDICAL_RECORD m
             JOIN PET p ON p.pet_id = m.pet_id
             JOIN VETERINARIAN v ON v.vet_id = m.vet_id""",
        "search": ["p.name", "m.diagnosis", "m.treatment", "v.first_name", "v.last_name"],
        "scope": {"owner": "m.pet_id IN (SELECT pet_id FROM PET WHERE owner_id = ?)"},
        "columns": ["visit_date", "pet_name", "diagnosis", "treatment", "veterinarian", "appointment_id"],
        "fields": [
            {"name": "visit_date", "label": "Visit date", "type": "date", "required": True},
            {"name": "diagnosis", "label": "Diagnosis", "type": "text", "required": True},
            {"name": "treatment", "label": "Treatment", "type": "text"},
            {"name": "visit_notes", "label": "Visit notes", "type": "textarea"},
            {"name": "pet_id", "label": "Pet", "type": "select", "source": "pets", "required": True},
            {"name": "vet_id", "label": "Veterinarian", "type": "select", "source": "veterinarians", "required": True},
            {"name": "appointment_id", "label": "Appointment", "type": "select", "source": "appointments", "optional": True},
        ],
    },
    "adoption_listings": {
        "title": "Adoption listings", "table": "ADOPTION_LISTING", "id": "listing_id", "alias": "l",
        "select": """SELECT l.listing_id, l.listing_date, l.description, l.adoption_status,
                    l.pet_id, p.name AS pet_name, p.species, p.breed,
                    l.created_by, u.full_name AS created_by_name
             FROM ADOPTION_LISTING l
             JOIN PET p ON p.pet_id = l.pet_id
             JOIN USER_ACCOUNT u ON u.user_id = l.created_by""",
        "search": ["p.name", "p.species", "p.breed", "l.adoption_status", "l.description"],
        "scope": {"adopter": "l.adoption_status = 'available'"},
        "columns": ["pet_name", "species", "breed", "listing_date", "adoption_status", "description", "created_by_name"],
        "fields": [
            {"name": "listing_date", "label": "Listed on", "type": "date", "optional": True, "useDatabaseDefault": True},
            {"name": "description", "label": "Description", "type": "textarea"},
            {"name": "adoption_status", "label": "Status", "type": "select", "options": ["available", "pending", "adopted"], "default": "available", "required": True},
            {"name": "pet_id", "label": "Pet", "type": "select", "source": "pets", "required": True},
            {"name": "created_by", "label": "Created by", "type": "select", "source": "accounts", "required": True},
        ],
    },
    "adoption_applications": {
        "title": "Applications", "table": "ADOPTION_APPLICATION", "id": "application_id", "alias": "aa",
        "select": """SELECT aa.application_id, aa.application_date, aa.reason, aa.status,
                    aa.review_date, aa.listing_id, p.name AS pet_name,
                    aa.applicant_id, applicant.full_name AS applicant_name,
                    aa.reviewed_by, reviewer.full_name AS reviewer_name
             FROM ADOPTION_APPLICATION aa
             JOIN ADOPTION_LISTING l ON l.listing_id = aa.listing_id
             JOIN PET p ON p.pet_id = l.pet_id
             JOIN USER_ACCOUNT applicant ON applicant.user_id = aa.applicant_id
             LEFT JOIN USER_ACCOUNT reviewer ON reviewer.user_id = aa.reviewed_by""",
        "search": ["p.name", "applicant.full_name", "aa.status", "aa.reason"],
        "scope": {"adopter": "aa.applicant_id = ?"},
        "columns": ["application_date", "pet_name", "applicant_name", "status", "review_date", "reviewer_name", "reason"],
        "fields": [
            {"name": "application_date", "label": "Applied on", "type": "date", "optional": True, "useDatabaseDefault": True},
            {"name": "reason", "label": "Why this pet?", "type": "textarea"},
            {"name": "status", "label": "Status", "type": "select", "options": ["pending", "approved", "rejected"], "default": "pending", "required": True},
            {"name": "review_date", "label": "Reviewed on", "type": "date", "optional": True},
            {"name": "listing_id", "label": "Listing", "type": "select", "source": "listings", "required": True},
            {"name": "applicant_id", "label": "Applicant", "type": "select", "source": "accounts", "required": True},
            {"name": "reviewed_by", "label": "Reviewed by", "type": "select", "source": "accounts", "optional": True},
        ],
    },
}

# ---------------------------------------------------------------------------
# 5. Role permissions: c = create, r = read, u = update, d = delete
#    JS: const access = {...}; const roleFields = {...};
# ---------------------------------------------------------------------------
ACCESS = {
    "administrator": {key: "crud" for key in RESOURCES},
    "clinic_staff": {
        "owners": "crud", "pets": "crud", "appointments": "crud", "vaccinations": "crud",
        "medical_records": "crud",
    },
    "veterinarian": {
        "owners": "r", "pets": "ru", "appointments": "ru", "vaccinations": "cru",
        "medical_records": "cru",
    },
    "shelter_staff": {
        "owners": "r", "pets": "crud", "adoption_listings": "crud", "adoption_applications": "ru",
    },
    "owner": {
        "owners": "ru", "pets": "cru", "appointments": "cru", "vaccinations": "r",
        "medical_records": "r",
    },
    "adopter": {"adoption_listings": "r", "adoption_applications": "cru"},
}

ROLE_FIELDS = {
    "owner": {
        "owners": ["phone", "email", "address"],
        "pets": ["name", "species", "breed", "birth_date", "gender", "health_status"],
        "appointments": ["appt_date", "start_time", "end_time", "reason", "status", "pet_id", "vet_id"],
    },
    "adopter": {
        "adoption_applications": ["reason", "listing_id"],
    },
    "shelter_staff": {
        "pets": ["name", "species", "breed", "birth_date", "gender", "health_status", "owner_id"],
        "adoption_listings": ["listing_date", "description", "adoption_status", "pet_id"],
        "adoption_applications": ["status", "reason"],
    },
}

ID_FIELDS = ["owner_id", "user_id", "pet_id", "vet_id", "appointment_id",
             "listing_id", "applicant_id", "reviewed_by", "created_by"]


class ValidationError(Exception):
    """A problem with what the user typed (answered with HTTP 400).
    JS: Object.assign(new Error(...), { validation: true })"""


def to_whole_number(value):
    """Return the value as an int if it is a whole number, otherwise None.
    JS: const n = Number(value); Number.isInteger(n)"""
    if isinstance(value, bool):
        return int(value)
    try:
        number = float(str(value).strip() or "0") if value is not None else 0.0
    except ValueError:
        return None
    return int(number) if number.is_integer() else None


# ---------------------------------------------------------------------------
# 6. Session helpers
#    JS: parseCookies, sign, getSessionUser, setSession, clearSession
# ---------------------------------------------------------------------------
def sign(value):
    digest = hmac.new(SESSION_SECRET.encode(), value.encode(), hashlib.sha256).digest()
    return urlsafe_b64encode(digest).decode().rstrip("=")


def get_session_user():
    token = request.cookies.get(SESSION_COOKIE)
    if not token:
        return None
    parts = token.split(".")
    session_id = parts[0]
    signature = parts[1] if len(parts) > 1 else ""
    if not session_id or not signature or not hmac.compare_digest(sign(session_id), signature):
        return None
    session = sessions.get(session_id)
    if not session or session["expires_at"] < time.time():
        sessions.pop(session_id, None)
        return None
    session["expires_at"] = time.time() + SESSION_TTL_SECONDS
    return session["user"]


def set_session(response, user):
    session_id = secrets.token_urlsafe(32)
    sessions[session_id] = {"user": user, "expires_at": time.time() + SESSION_TTL_SECONDS}
    response.set_cookie(
        SESSION_COOKIE, f"{session_id}.{sign(session_id)}",
        max_age=SESSION_TTL_SECONDS, path="/", httponly=True, samesite="Strict",
        secure=os.getenv("NODE_ENV") == "production",
    )


def clear_session(response):
    token = request.cookies.get(SESSION_COOKIE)
    if token:
        sessions.pop(token.split(".")[0], None)
    response.set_cookie(SESSION_COOKIE, "", max_age=0, path="/", httponly=True, samesite="Strict")


# JS: app.use((req, _res, next) => { req.user = getSessionUser(req); next(); });
@app.before_request
def load_user():
    g.user = get_session_user()


def error_json(status, message):
    return jsonify({"error": message}), status


def request_body():
    """JS: req.body (express.json / express.urlencoded)."""
    body = request.get_json(silent=True)
    if body is None:
        body = request.form.to_dict()
    return body if isinstance(body, dict) else {}


# ---------------------------------------------------------------------------
# 7. Permission helpers   JS: requireAuth, allowed, requirePermission
# ---------------------------------------------------------------------------
def allowed(user, resource, action):
    if not user:
        return False
    return action in ACCESS.get(user["role"], {}).get(resource, "")


def check_permission(resource_key, action):
    """Returns an error response, or None if the user may continue.
    JS: requireAuth + requirePermission(action)"""
    if not g.user:
        return error_json(401, "Sign in to continue.")
    if resource_key not in RESOURCES:
        return error_json(404, "That record group was not found.")
    if not allowed(g.user, resource_key, action):
        return error_json(403, "Your role does not have permission for this action.")
    return None


def fields_for(resource_key, user, action):
    """Which form fields this role sees.  JS: fieldsFor()"""
    config = RESOURCES[resource_key]
    role = user["role"]
    fields = config["fields"]
    if role == "owner" and resource_key == "owners" and action == "create":
        return []
    allowed_names = ROLE_FIELDS.get(role, {}).get(resource_key)
    if allowed_names and action != "read":
        fields = [f for f in fields if f["name"] in allowed_names]
    if role == "owner" and resource_key == "owners":
        fields = [f for f in fields if f["name"] in ["phone", "email", "address"]]
    if role == "adopter" and resource_key == "adoption_applications":
        fields = [f for f in fields if f["name"] in ["reason", "listing_id"]]
    if role == "shelter_staff" and resource_key == "adoption_listings":
        fields = [f for f in fields if f["name"] != "created_by"]
    if role == "shelter_staff" and resource_key == "adoption_applications":
        fields = [f for f in fields if f["name"] in ["status", "reason"]]
    if role == "owner" and resource_key == "pets":
        fields = [f for f in fields if f["name"] != "owner_id"]
    if role == "owner" and resource_key == "appointments" and action == "update":
        fields = [f for f in fields if f["name"] not in ["pet_id", "vet_id"]]
    return fields


def public_resource(resource_key, user):
    """What the browser is told about one record group.  JS: publicResource()"""
    config = RESOURCES[resource_key]
    return {
        "key": resource_key,
        "title": config["title"],
        "id": config["id"],
        "columns": config["columns"],
        "permissions": {
            "create": allowed(user, resource_key, "c"),
            "update": allowed(user, resource_key, "u"),
            "delete": allowed(user, resource_key, "d"),
        },
        "fields": {
            "create": fields_for(resource_key, user, "create"),
            "update": fields_for(resource_key, user, "update"),
        },
    }


def owner_id_for(user):
    """Find the OWNER row that belongs to a logged-in owner.  JS: ownerIdFor()"""
    if user["role"] != "owner":
        return None
    rows = run_query("SELECT owner_id FROM OWNER WHERE user_id = ? LIMIT 1", [user["user_id"]])
    return rows[0]["owner_id"] if rows else -1


def scope_for(resource_key, user):
    """Extra WHERE rule so owners/adopters only see their own rows.  JS: scopeFor()"""
    scope = RESOURCES[resource_key].get("scope", {})
    if user["role"] == "owner" and scope.get("owner"):
        return scope["owner"], [owner_id_for(user)]
    if user["role"] == "adopter" and scope.get("adopter"):
        params = [user["user_id"]] if resource_key == "adoption_applications" else []
        return scope["adopter"], params
    return "", []


def build_filters(resource_key):
    """Search box and pet filters become WHERE conditions.  JS: buildFilters()"""
    config = RESOURCES[resource_key]
    conditions, params = [], []
    search_text = str(request.args.get("q") or "").strip()[:100]
    if search_text and config.get("search"):
        conditions.append("(" + " OR ".join(f"{column} LIKE ?" for column in config["search"]) + ")")
        params.extend(f"%{search_text}%" for _ in config["search"])
    if resource_key == "pets":
        species = request.args.get("species")
        health_status = request.args.get("health_status")
        adoption_status = request.args.get("adoption_status")
        if species:
            conditions.append("p.species = ?")
            params.append(species[:30])
        if health_status:
            conditions.append("p.health_status = ?")
            params.append(health_status[:50])
        if adoption_status:
            conditions.append("""(SELECT l2.adoption_status FROM ADOPTION_LISTING l2
                        WHERE l2.pet_id = p.pet_id
                        ORDER BY l2.listing_date DESC, l2.listing_id DESC LIMIT 1) = ?""")
            params.append(adoption_status[:15])
        for key, operator in [("age_min", ">="), ("age_max", "<=")]:
            raw = request.args.get(key)
            if raw is not None and raw != "":
                value = to_whole_number(raw)
                if value is not None and 0 <= value <= 80:
                    conditions.append(f"TIMESTAMPDIFF(YEAR, p.birth_date, CURDATE()) {operator} ?")
                    params.append(value)
    return conditions, params


# ---------------------------------------------------------------------------
# 8. Turning MySQL errors into friendly messages   JS: errorMessage, sendError
#    mysql2 used names like "ER_DUP_ENTRY"; PyMySQL gives the error number.
# ---------------------------------------------------------------------------
ER_ROW_IS_REFERENCED = (1217, 1451)        # ER_ROW_IS_REFERENCED, ER_ROW_IS_REFERENCED_2
ER_NO_REFERENCED_ROW = (1216, 1452)        # ER_NO_REFERENCED_ROW, ER_NO_REFERENCED_ROW_2
ER_DUP_ENTRY = 1062
ER_CHECK_CONSTRAINT_VIOLATED = 3819


def send_error(error):
    code = error.args[0] if isinstance(error, pymysql.MySQLError) and error.args else None
    database_message = str(error.args[1]) if isinstance(error, pymysql.MySQLError) and len(error.args) > 1 else ""
    if "Overlapping appointment for this veterinarian" in database_message:
        return error_json(409, "This veterinarian already has an appointment that overlaps this time. Choose another time.")
    if code in ER_ROW_IS_REFERENCED:
        return error_json(409, "This record is linked to historical data and cannot be deleted.")
    if code in ER_NO_REFERENCED_ROW:
        return error_json(400, "Choose an existing related record before saving.")
    if code == ER_DUP_ENTRY:
        return error_json(409, "That value already exists. Check the unique fields and try again.")
    if code == ER_CHECK_CONSTRAINT_VIOLATED:
        return error_json(400, "The values do not meet a database rule. Check the date range and status.")
    print("Database request failed:", code or error)
    return error_json(500, "The database could not complete the request. Check the values and database connection.")


# ---------------------------------------------------------------------------
# 9. Checking form values before INSERT / UPDATE
#    JS: allowedFields, normalizeValue, validateAndCollect, verifyOwnerRelations
# ---------------------------------------------------------------------------
def allowed_fields(resource_key, user, action):
    if action == "update" and user["role"] == "owner" and resource_key == "appointments":
        return ["appt_date", "start_time", "end_time", "reason", "status"]
    if action == "update" and user["role"] == "shelter_staff" and resource_key == "adoption_applications":
        return ["status", "reason"]
    override = ROLE_FIELDS.get(user["role"], {}).get(resource_key)
    if override:
        return override
    return [f["name"] for f in RESOURCES[resource_key]["fields"]]


def normalize_value(field, value):
    if value is None or value == "":
        return None
    if field.get("source") or field["name"] in ID_FIELDS:
        n = to_whole_number(value)
        if n is None or n <= 0:
            raise ValidationError(f"{field['label']} must be a valid selection.")
        return n
    if field["type"] == "date":
        if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", str(value)):
            raise ValidationError(f"{field['label']} must be a valid date.")
        return value
    if field["type"] == "time":
        if not re.fullmatch(r"[0-9]{2}:[0-9]{2}(?::[0-9]{2})?", str(value)):
            raise ValidationError(f"{field['label']} must be a valid time.")
        return f"{value}:00" if len(value) == 5 else value
    if field.get("options") and str(value) not in field["options"]:
        raise ValidationError(f"Choose a valid {field['label'].lower()}.")
    if field["name"] == "visit_notes":
        max_length = 5000
    elif field["name"] in ("reason", "description"):
        max_length = 500
    else:
        max_length = 300
    text = str(value).strip()
    if len(text) > max_length:
        raise ValidationError(f"{field['label']} is too long.")
    return text or None


def validate_and_collect(resource_key, user, body, action):
    config = RESOURCES[resource_key]
    field_names = allowed_fields(resource_key, user, action)
    definitions = [f for f in config["fields"] if f["name"] in field_names]
    data = {}
    for field in definitions:
        if field["name"] not in body:
            continue
        value = normalize_value(field, body[field["name"]])
        if value is None and field.get("useDatabaseDefault"):
            continue
        if value is None and field.get("required") and not field.get("default"):
            raise ValidationError(f"{field['label']} is required.")
        data[field["name"]] = value
    for field in definitions:
        if action == "create" and field.get("required") and not field.get("default") and data.get(field["name"]) is None:
            raise ValidationError(f"{field['label']} is required.")
    role = user["role"]
    if resource_key == "pets" and role == "owner" and action == "create":
        data["owner_id"] = owner_id_for(user)
    if resource_key == "adoption_listings" and role == "shelter_staff" and action == "create":
        data["created_by"] = user["user_id"]
    if resource_key == "adoption_applications" and role == "adopter":
        data["applicant_id"] = user["user_id"]
        if action == "create":
            data["status"] = "pending"
        if action == "update":
            data.pop("listing_id", None)
    if (resource_key == "adoption_applications" and role == "shelter_staff" and action == "update"
            and data.get("status") in ["approved", "rejected"]):
        data["reviewed_by"] = user["user_id"]
        data["review_date"] = datetime.now(timezone.utc).date().isoformat()
    if resource_key == "adoption_applications" and role == "shelter_staff" and data.get("status") == "pending":
        data["reviewed_by"] = None
        data["review_date"] = None
    return data


def verify_owner_relations(resource_key, user, data):
    if user["role"] != "owner":
        return
    owner_id = owner_id_for(user)
    if resource_key in ["pets", "appointments"] and data.get("pet_id"):
        rows = run_query("SELECT 1 FROM PET WHERE pet_id = ? AND owner_id = ?", [data["pet_id"], owner_id])
        if not rows:
            raise ValidationError("Choose one of your registered pets.")


# ---------------------------------------------------------------------------
# 10. API ROUTES - the URLs that public/app.js calls with fetch()
# ---------------------------------------------------------------------------

# JS: app.get("/api/health", ...)
@app.get("/api/health")
def health():
    try:
        rows = run_query("SELECT VERSION() AS mysql_version, DATABASE() AS database_name")
        return jsonify({"ok": True, "mysql": rows[0]["mysql_version"], "database": rows[0]["database_name"]})
    except Exception as error:
        return send_error(error)


# JS: app.post("/api/login", ...)
@app.post("/api/login")
def login():
    body = request_body()
    username = str(body.get("username") or "").strip()[:50]
    password = str(body.get("password") or "")[:255]
    if not username or not password:
        return error_json(400, "Enter your username and password.")
    try:
        rows = run_query(
            """SELECT user_id, username, email, full_name, role
               FROM USER_ACCOUNT
               WHERE username = ? AND password_hash = SHA2(?, 256)
               LIMIT 1""",
            [username, password],
        )
        if not rows:
            return error_json(401, "The username or password is incorrect.")
        response = jsonify({"user": rows[0]})
        set_session(response, rows[0])
        return response
    except Exception as error:
        return send_error(error)


# JS: app.post("/api/logout", requireAuth, ...)
@app.post("/api/logout")
def logout():
    if not g.user:
        return error_json(401, "Sign in to continue.")
    response = jsonify({"ok": True})
    clear_session(response)
    return response


# JS: app.get("/api/me", ...)
@app.get("/api/me")
def me():
    return jsonify({"user": g.user})


# JS: app.get("/api/resources", requireAuth, ...)
@app.get("/api/resources")
def list_resources():
    user = g.user
    if not user:
        return error_json(401, "Sign in to continue.")
    result = [public_resource(key, user) for key in RESOURCES if allowed(user, key, "r")]
    return jsonify({"resources": result, "role": user["role"]})


# JS: app.get("/api/lookups", requireAuth, ...)  - lists for the drop-down menus
@app.get("/api/lookups")
def lookups():
    user = g.user
    if not user:
        return error_json(401, "Sign in to continue.")
    try:
        result = {}
        clinics = run_query("SELECT clinic_id AS id, clinic_name AS label FROM CLINIC ORDER BY clinic_name")
        vets = run_query("SELECT vet_id AS id, CONCAT_WS(' ', first_name, last_name) AS label FROM VETERINARIAN ORDER BY last_name, first_name")
        result["veterinarians"] = vets
        result["clinics"] = clinics
        if user["role"] == "owner":
            owner_id = owner_id_for(user)
            result["owners"] = run_query("SELECT owner_id AS id, CONCAT_WS(' ', first_name, last_name) AS label FROM OWNER WHERE owner_id = ?", [owner_id])
            result["pets"] = run_query("SELECT pet_id AS id, CONCAT(name, ' · ', species) AS label FROM PET WHERE owner_id = ? ORDER BY name", [owner_id])
        elif user["role"] == "adopter":
            result["listings"] = run_query("""SELECT l.listing_id AS id, CONCAT(p.name, ' · ', p.species) AS label
                                           FROM ADOPTION_LISTING l JOIN PET p ON p.pet_id = l.pet_id
                                           WHERE l.adoption_status = 'available' ORDER BY p.name""")
        else:
            result["owners"] = run_query("SELECT owner_id AS id, CONCAT_WS(' ', first_name, last_name) AS label FROM OWNER ORDER BY last_name, first_name")
            result["pets"] = run_query("SELECT pet_id AS id, CONCAT(name, ' · ', species) AS label FROM PET ORDER BY name")
            result["accounts"] = run_query("SELECT user_id AS id, CONCAT(full_name, ' · ', role) AS label FROM USER_ACCOUNT ORDER BY full_name")
            result["listings"] = run_query("""SELECT l.listing_id AS id, CONCAT(p.name, ' · ', l.adoption_status) AS label
                                           FROM ADOPTION_LISTING l JOIN PET p ON p.pet_id = l.pet_id ORDER BY p.name""")
            result["appointments"] = run_query("""SELECT appointment_id AS id, CONCAT(appt_date, ' · ', p.name) AS label
                                               FROM APPOINTMENT a JOIN PET p ON p.pet_id = a.pet_id
                                               ORDER BY appt_date DESC, start_time DESC LIMIT 200""")
        species = run_query("SELECT DISTINCT species AS value FROM PET ORDER BY species")
        health_rows = run_query("SELECT DISTINCT health_status AS value FROM PET WHERE health_status IS NOT NULL ORDER BY health_status")
        adoption = run_query("SELECT DISTINCT adoption_status AS value FROM ADOPTION_LISTING ORDER BY adoption_status")
        result["species"] = [row["value"] for row in species]
        result["healthStatuses"] = [row["value"] for row in health_rows]
        result["adoptionStatuses"] = [row["value"] for row in adoption]
        return jsonify(result)
    except Exception as error:
        return send_error(error)


# JS: app.get("/api/summary", requireAuth, ...)  - the numbers on the Overview page
@app.get("/api/summary")
def summary():
    user = g.user
    if not user:
        return error_json(401, "Sign in to continue.")
    try:
        is_owner = user["role"] == "owner"
        owner_id = owner_id_for(user) if is_owner else None
        if is_owner:
            pet_rows = run_query("SELECT COUNT(*) AS count FROM PET WHERE owner_id = ?", [owner_id])
            owner_rows = run_query("SELECT COUNT(*) AS count FROM OWNER WHERE owner_id = ?", [owner_id])
            appointment_rows = run_query("SELECT COUNT(*) AS count FROM APPOINTMENT a WHERE a.appt_date = CURDATE() AND a.pet_id IN (SELECT pet_id FROM PET WHERE owner_id = ?)", [owner_id])
            due_rows = run_query("SELECT COUNT(*) AS count FROM VACCINATION v WHERE v.next_due_date < CURDATE() AND v.pet_id IN (SELECT pet_id FROM PET WHERE owner_id = ?)", [owner_id])
        else:
            pet_rows = run_query("SELECT COUNT(*) AS count FROM PET")
            owner_rows = run_query("SELECT COUNT(*) AS count FROM OWNER")
            appointment_rows = run_query("SELECT COUNT(*) AS count FROM APPOINTMENT WHERE appt_date = CURDATE() AND status = 'scheduled'")
            due_rows = run_query("SELECT COUNT(*) AS count FROM VACCINATION WHERE next_due_date < CURDATE()")
        if user["role"] == "adopter":
            listing_rows = run_query("SELECT COUNT(*) AS count FROM ADOPTION_LISTING WHERE adoption_status = 'available'")
        else:
            listing_rows = run_query("SELECT COUNT(*) AS count FROM ADOPTION_LISTING WHERE adoption_status IN ('available','pending')")
        return jsonify({
            "pets": pet_rows[0]["count"],
            "owners": owner_rows[0]["count"],
            "appointmentsToday": appointment_rows[0]["count"],
            "overdueVaccinations": due_rows[0]["count"],
            "activeListings": listing_rows[0]["count"],
        })
    except Exception as error:
        return send_error(error)


# JS: app.get("/api/reports", requireAuth, ...)  - the Care reports page
@app.get("/api/reports")
def reports():
    user = g.user
    if not user:
        return error_json(401, "Sign in to continue.")
    if user["role"] not in STAFF_ROLES:
        return error_json(403, "Reports are available to clinic and shelter staff.")
    try:
        vaccinations = run_query("""SELECT p.name AS pet_name, p.species, v.vaccine_type,
                                            v.administration_date, v.next_due_date,
                                            CASE WHEN v.next_due_date < CURDATE() THEN 'Overdue' ELSE 'Due soon' END AS due_state
                                     FROM VACCINATION v JOIN PET p ON p.pet_id = v.pet_id
                                     WHERE v.next_due_date <= DATE_ADD(CURDATE(), INTERVAL 30 DAY)
                                     ORDER BY v.next_due_date LIMIT 100""")
        appointments_by_clinic = run_query("""SELECT c.clinic_name, a.status, COUNT(*) AS appointment_count
                                              FROM APPOINTMENT a
                                              JOIN VETERINARIAN v ON v.vet_id = a.vet_id
                                              JOIN CLINIC c ON c.clinic_id = v.clinic_id
                                              GROUP BY c.clinic_name, a.status
                                              ORDER BY c.clinic_name, a.status""")
        adoptions = run_query("""SELECT COUNT(DISTINCT pet_id) AS completed_adoptions
                                 FROM ADOPTION_LISTING WHERE adoption_status = 'adopted'""")
        return jsonify({
            "vaccinations": vaccinations,
            "appointmentsByClinic": appointments_by_clinic,
            "completedAdoptions": adoptions[0]["completed_adoptions"],
        })
    except Exception as error:
        return send_error(error)


# ---------------------------------------------------------------------------
# 11. Generic CRUD - one set of routes works for every table
# ---------------------------------------------------------------------------

# READ    JS: app.get("/api/:resource", ...)   ->  SELECT ... WHERE ... LIMIT ?
@app.get("/api/<resource>")
def read_rows(resource):
    problem = check_permission(resource, "r")
    if problem:
        return problem
    try:
        config = RESOURCES[resource]
        conditions, params = build_filters(resource)
        scope_sql, scope_params = scope_for(resource, g.user)
        if scope_sql:
            conditions.append(scope_sql)
            params.extend(scope_params)
        where = " WHERE " + " AND ".join(conditions) if conditions else ""
        requested_limit = to_whole_number(request.args.get("limit") or 150)
        limit = min(250, max(1, requested_limit)) if requested_limit is not None else 150
        rows = run_query(f"{config['select']}{where} ORDER BY {config['alias']}.{config['id']} DESC LIMIT ?", [*params, limit])
        return jsonify({"rows": rows})
    except Exception as error:
        return send_error(error)


# CREATE  JS: app.post("/api/:resource", ...)  ->  INSERT INTO table (...) VALUES (?, ?, ...)
@app.post("/api/<resource>")
def create_row(resource):
    problem = check_permission(resource, "c")
    if problem:
        return problem
    try:
        data = validate_and_collect(resource, g.user, request_body(), "create")
        verify_owner_relations(resource, g.user, data)
        config = RESOURCES[resource]
        columns = list(data.keys())
        if not columns:
            return error_json(400, "Enter at least one value before saving.")
        placeholders = ", ".join("?" for _ in columns)
        sql = f"INSERT INTO {config['table']} ({', '.join(columns)}) VALUES ({placeholders})"
        new_id, _ = run_change(sql, [data[column] for column in columns])
        title = config["title"][:-1] or config["title"]
        return jsonify({"id": new_id, "message": f"{title} added."}), 201
    except ValidationError as error:
        return error_json(400, str(error))
    except Exception as error:
        return send_error(error)


# UPDATE  JS: app.put("/api/:resource/:id", ...)  ->  UPDATE table AS t SET ... WHERE t.id = ?
@app.put("/api/<resource>/<record_id>")
def update_row(resource, record_id):
    problem = check_permission(resource, "u")
    if problem:
        return problem
    try:
        config = RESOURCES[resource]
        row_id = to_whole_number(record_id)
        if row_id is None or row_id <= 0:
            return error_json(400, "That record ID is not valid.")
        data = validate_and_collect(resource, g.user, request_body(), "update")
        verify_owner_relations(resource, g.user, data)
        columns = list(data.keys())
        if not columns:
            return error_json(400, "No editable values were supplied.")
        scope_sql, scope_params = scope_for(resource, g.user)
        scope_part = f" AND ({scope_sql.replace(config['alias'] + '.', 't.')})" if scope_sql else ""
        assignments = ", ".join(f"{column} = ?" for column in columns)
        _, affected = run_change(
            f"UPDATE {config['table']} AS t SET {assignments} WHERE t.{config['id']} = ?{scope_part}",
            [*[data[column] for column in columns], row_id, *scope_params],
        )
        if not affected:
            return error_json(404, "That record is no longer available.")
        return jsonify({"ok": True, "message": "Changes saved."})
    except ValidationError as error:
        return error_json(400, str(error))
    except Exception as error:
        return send_error(error)


# DELETE  JS: app.delete("/api/:resource/:id", ...)  ->  DELETE t FROM table AS t WHERE t.id = ?
@app.delete("/api/<resource>/<record_id>")
def delete_row(resource, record_id):
    problem = check_permission(resource, "d")
    if problem:
        return problem
    try:
        config = RESOURCES[resource]
        row_id = to_whole_number(record_id)
        if row_id is None or row_id <= 0:
            return error_json(400, "That record ID is not valid.")
        scope_sql, scope_params = scope_for(resource, g.user)
        scope_part = f" AND ({scope_sql.replace(config['alias'] + '.', 't.')})" if scope_sql else ""
        _, affected = run_change(
            f"DELETE t FROM {config['table']} AS t WHERE t.{config['id']} = ?{scope_part}",
            [row_id, *scope_params],
        )
        if not affected:
            return error_json(404, "That record is no longer available.")
        return jsonify({"ok": True, "message": "Record deleted."})
    except Exception as error:
        return send_error(error)


# ---------------------------------------------------------------------------
# 12. The interface: send the files in public/ to the browser (unchanged)
#     JS: app.use(express.static(".../public"));  app.get("*path", ... index.html)
# ---------------------------------------------------------------------------
@app.get("/")
@app.get("/<path:path>")
def frontend(path="index.html"):
    file_path = os.path.join(PUBLIC_DIR, path)
    if os.path.isfile(file_path):
        return send_from_directory(PUBLIC_DIR, path)
    if os.path.isfile(file_path + ".html"):
        return send_from_directory(PUBLIC_DIR, path + ".html")
    return send_from_directory(PUBLIC_DIR, "index.html")


# JS: app.listen(port, host, () => console.log(...))
if __name__ == "__main__":
    print(f"Pet Care Registry is running at http://{HOST}:{PORT}")
    app.run(host=HOST, port=PORT, debug=False)
