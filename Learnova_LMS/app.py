
import os
import io
import uuid
import json
from functools import wraps

import mysql.connector
from mysql.connector import Error as MySQLError

from flask import (
    Flask,
    flash,
    redirect,
    render_template,
    request,
    session,
    url_for,
    send_file,
)

from werkzeug.utils import secure_filename

from werkzeug.security import (
    check_password_hash,
    generate_password_hash,
)

from dotenv import load_dotenv
from authlib.integrations.flask_client import OAuth

from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib import colors
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics


# --------------------------------------------------
# CONFIGURATION
# --------------------------------------------------

load_dotenv()

app = Flask(__name__)

# Use a configured stable key; if omitted, generate a safe per-process key.
# Set FLASK_SECRET_KEY in .env to keep sessions valid across restarts.
app.config["SECRET_KEY"] = os.getenv("FLASK_SECRET_KEY") or os.urandom(32)

app.config["PERMANENT_SESSION_LIFETIME"] = 60 * 60 * 24 * 30

# A device session expires after eight days without a protected request.
DEVICE_INACTIVE_DAYS = 8

DB_CONFIG = {
    "host": os.getenv("MYSQL_HOST", "localhost"),
    "port": int(os.getenv("MYSQL_PORT", "3306")),
    "user": os.getenv("MYSQL_USER", "root"),
    "password": os.getenv("MYSQL_PASSWORD", ""),
    "database": os.getenv("MYSQL_DATABASE", "learnova_db"),
}

# Admin lesson-material uploads. Files are stored locally under static/uploads.
app.config["MAX_CONTENT_LENGTH"] = 25 * 1024 * 1024
UPLOAD_FOLDER = os.path.join(app.root_path, "static", "uploads", "lesson_materials")
ALLOWED_MATERIAL_EXTENSIONS = {"pdf", "ppt", "pptx", "doc", "docx", "png", "jpg", "jpeg", "webp", "mp4", "webm"}


# --------------------------------------------------
# GOOGLE OAUTH CONFIGURATION
# --------------------------------------------------

oauth = OAuth(app)

google = None

if os.getenv("GOOGLE_CLIENT_ID") and os.getenv("GOOGLE_CLIENT_SECRET"):

    google = oauth.register(
        name="google",
        client_id=os.getenv("GOOGLE_CLIENT_ID"),
        client_secret=os.getenv("GOOGLE_CLIENT_SECRET"),
        server_metadata_url="https://accounts.google.com/.well-known/openid-configuration",
        client_kwargs={
            "scope": "openid email profile"
        },
    )


# --------------------------------------------------
# DATABASE CONNECTION
# --------------------------------------------------

def get_db_connection():
    return mysql.connector.connect(**DB_CONFIG)


def db_ready():
    try:
        connection = get_db_connection()
        connection.close()
        return True
    except MySQLError:
        return False


def record_user_login(user_id, login_method):
    """Create the account's single active device session and retain old history."""
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        # Lock the account row so simultaneous logins cannot leave two sessions active.
        cursor.execute("SELECT role FROM users WHERE id=%s FOR UPDATE", (user_id,))
        account = cursor.fetchone()
        if not account:
            connection.rollback()
            return None

        # One active device per account. Previous rows remain as signed-out history.
        cursor.execute(
            """
            UPDATE user_sessions
            SET logged_out_at = CURRENT_TIMESTAMP
            WHERE user_id = %s AND logged_out_at IS NULL
            """,
            (user_id,),
        )

        cursor.execute(
            """
            INSERT INTO user_sessions
                (user_id, login_method, ip_address, user_agent, last_seen_at)
            VALUES (%s, %s, %s, %s, CURRENT_TIMESTAMP)
            """,
            (
                user_id,
                login_method,
                request.remote_addr,
                request.headers.get("User-Agent", "")[:500] or None,
            ),
        )
        new_session_id = cursor.lastrowid
        connection.commit()
        return new_session_id
    except MySQLError:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Could not record user login session")
        return None
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


def close_user_login(session_id, user_id):
    """Set the logout timestamp for this browser login session."""
    if not session_id or not user_id:
        return
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor()
        cursor.execute(
            """
            UPDATE user_sessions
            SET logged_out_at = CURRENT_TIMESTAMP
            WHERE id = %s AND user_id = %s AND logged_out_at IS NULL
            """,
            (session_id, user_id),
        )
        connection.commit()
    except MySQLError:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Could not record user logout")
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


def record_audit(user_id, action, entity_type=None, entity_id=None, details=None):
    """Write an audit event using the confirmed audit_logs table columns."""
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor()
        cursor.execute(
            """
            INSERT INTO audit_logs
                (user_id, action, entity_type, entity_id, details)
            VALUES (%s, %s, %s, %s, %s)
            """,
            (
                user_id,
                action[:100],
                entity_type[:80] if entity_type else None,
                entity_id,
                json.dumps(details, ensure_ascii=False, default=str) if details is not None else None,
            ),
        )
        connection.commit()
    except MySQLError:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Could not write audit log")
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


# --------------------------------------------------
# LOGIN AND ROLE PROTECTION
# --------------------------------------------------

def login_required(view):

    @wraps(view)
    def wrapped(*args, **kwargs):

        if "user_id" not in session:
            flash("Please sign in to continue.", "error")
            return redirect(url_for("login", next=request.path))

        connection = None
        cursor = None
        try:
            connection = get_db_connection()
            cursor = connection.cursor(dictionary=True)
            cursor.execute(
                """
                SELECT logged_out_at, last_seen_at,
                       (last_seen_at IS NULL OR last_seen_at < DATE_SUB(CURRENT_TIMESTAMP, INTERVAL %s DAY)) AS is_inactive
                FROM user_sessions
                WHERE id=%s AND user_id=%s
                """,
                (DEVICE_INACTIVE_DAYS, session.get("login_session_id"), session.get("user_id")),
            )
            active_login = cursor.fetchone()

            if (not active_login
                    or active_login["logged_out_at"] is not None
                    or bool(active_login["is_inactive"])):
                if active_login and active_login["logged_out_at"] is None:
                    cursor.execute(
                        """
                        UPDATE user_sessions
                        SET logged_out_at = CURRENT_TIMESTAMP
                        WHERE id=%s AND user_id=%s AND logged_out_at IS NULL
                        """,
                        (session.get("login_session_id"), session.get("user_id")),
                    )
                    connection.commit()
                session.clear()
                flash("Your Learnova session expired after 8 days of inactivity. Please sign in again.", "info")
                return redirect(url_for("login"))

            # Every authenticated request refreshes this device's activity timestamp.
            cursor.execute(
                """
                UPDATE user_sessions
                SET last_seen_at = CURRENT_TIMESTAMP
                WHERE id=%s AND user_id=%s AND logged_out_at IS NULL
                """,
                (session.get("login_session_id"), session.get("user_id")),
            )
            connection.commit()

            cursor.execute("SELECT is_active FROM users WHERE id=%s", (session["user_id"],))
            account = cursor.fetchone()
            if not account or not account["is_active"]:
                session.clear()
                flash("This account is inactive. Contact the administrator.", "error")
                return redirect(url_for("login"))

        except MySQLError:
            if connection and connection.is_connected():
                connection.rollback()
            app.logger.exception("Could not verify the active device session")
            return "Session verification is temporarily unavailable.", 503
        finally:
            if cursor:
                cursor.close()
            if connection and connection.is_connected():
                connection.close()

        return view(*args, **kwargs)

    return wrapped


def role_required(*roles):

    def decorator(view):

        @wraps(view)
        @login_required
        def wrapped(*args, **kwargs):

            if session.get("role") not in roles:

                return render_template(
                    "access_denied.html"
                ), 403

            return view(*args, **kwargs)

        return wrapped

    return decorator


# --------------------------------------------------
# ROLE-BASED DASHBOARD REDIRECTION
# --------------------------------------------------

def dashboard_for_role(role):

    if role == "admin":
        return redirect(url_for("admin_dashboard"))

    if role == "instructor":
        return redirect(url_for("instructor_dashboard"))

    return redirect(url_for("student_dashboard"))


# --------------------------------------------------
# HOMEPAGE
# --------------------------------------------------

@app.route("/")
def home():
    """Show only courses published by an administrator."""
    courses = []
    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)
        cursor.execute("""
            SELECT id, title, slug, description, category, level, thumbnail_url, banner_theme
            FROM courses
            WHERE status = 'published'
            ORDER BY created_at DESC, id DESC
        """)
        courses = cursor.fetchall()
        cursor.close()
        connection.close()
    except MySQLError:
        app.logger.exception("Could not load published courses for the homepage")
        flash("Courses could not be loaded right now. Please try again.", "error")

    return render_template("index.html", courses=courses)


# --------------------------------------------------
# LOGIN
# --------------------------------------------------

@app.route("/login", methods=["GET", "POST"])
def login():

    if request.method == "POST":

        email = request.form.get("email", "").strip().lower()

        password = request.form.get("password", "")

        if not email or not password:

            flash(
                "Enter both your email and password.",
                "error"
            )

            return render_template("login.html")

        try:

            connection = get_db_connection()

            cursor = connection.cursor(dictionary=True)

            cursor.execute(
                """
                SELECT id, full_name, email, password_hash, role
                FROM users
                WHERE email = %s AND is_active = TRUE
                """,
                (email,)
            )

            user = cursor.fetchone()

            cursor.close()
            connection.close()

        except MySQLError:

            app.logger.exception("MySQL login error")

            flash(
                "Can't connect to Learnova's MySQL database. "
                "Check your .env settings and make sure MySQL is running.",
                "error"
            )

            return render_template("login.html")

        if (
            not user
            or not user["password_hash"]
            or not check_password_hash(
                user["password_hash"],
                password
            )
        ):

            flash(
                "The email or password is incorrect.",
                "error"
            )

            return render_template("login.html")

        session.clear()

        session["user_id"] = user["id"]
        session["name"] = user["full_name"]
        session["email"] = user["email"]
        session["role"] = user["role"]

        session.permanent = (
            request.form.get("remember") == "on"
        )
        session["login_session_id"] = record_user_login(user["id"], "password")
        record_audit(user["id"], "login", "user", user["id"], {"method": "password"})

        flash(
            f"Welcome back, {user['full_name']}!",
            "success"
        )

        next_url = (
            request.args.get("next")
            or request.form.get("next")
        )

        if (
            next_url
            and next_url.startswith("/")
            and not next_url.startswith("//")
        ):

            return redirect(next_url)

        return dashboard_for_role(user["role"])

    return render_template("login.html")


# --------------------------------------------------
# REGISTRATION
# --------------------------------------------------

@app.route("/register", methods=["GET", "POST"])
def register():

    if request.method == "POST":

        full_name = request.form.get("name", "").strip()

        email = request.form.get("email", "").strip().lower()

        password = request.form.get("password", "")

        if not full_name or not email or not password:

            flash(
                "Please complete all fields.",
                "error"
            )

            return render_template("register.html")

        if len(password) < 8:

            flash(
                "Your password must contain at least 8 characters.",
                "error"
            )

            return render_template("register.html")

        password_hash = generate_password_hash(password)

        try:

            connection = get_db_connection()

            cursor = connection.cursor()

            cursor.execute(
                """
                INSERT INTO users
                (full_name, email, password_hash, role)
                VALUES (%s, %s, %s, 'student')
                """,
                (full_name, email, password_hash)
            )

            connection.commit()

            new_user_id = cursor.lastrowid

            cursor.close()
            connection.close()

        except MySQLError as exc:

            app.logger.exception("MySQL registration error")

            if getattr(exc, "errno", None) == 1062:

                flash(
                    "An account with this email already exists. "
                    "Please sign in instead.",
                    "error"
                )

            else:

                flash(
                    "Registration couldn't be saved. "
                    "Check MySQL and try again.",
                    "error"
                )

            return render_template("register.html")

        session.clear()

        session["user_id"] = new_user_id
        session["name"] = full_name
        session["email"] = email
        session["role"] = "student"
        session["login_session_id"] = record_user_login(new_user_id, "password")
        record_audit(new_user_id, "account_registered", "user", new_user_id, {"method": "password"})

        flash(
            "Your student account has been created and saved in MySQL.",
            "success"
        )

        return dashboard_for_role("student")

    return render_template("register.html")


# --------------------------------------------------
# GOOGLE LOGIN
# --------------------------------------------------

@app.route("/auth/google")
def google_login():

    if google is None:

        return render_template("google_setup.html"), 503

    return google.authorize_redirect(
        url_for("google_callback", _external=True)
    )


# --------------------------------------------------
# GOOGLE CALLBACK
# --------------------------------------------------

@app.route("/auth/google/callback")
def google_callback():

    if google is None:

        return render_template("google_setup.html"), 503

    try:

        token = google.authorize_access_token()

        user_info = token.get("userinfo")

        if not user_info:

            user_info = google.parse_id_token(
                token,
                nonce=None
            )

        google_id = user_info.get("sub")

        email = (
            user_info.get("email") or ""
        ).strip().lower()

        full_name = (
            user_info.get("name")
            or email.split("@")[0]
        )

        verified = user_info.get(
            "email_verified",
            False
        )

        if not google_id or not email or not verified:

            flash(
                "Google did not provide a verified email address.",
                "error"
            )

            return redirect(url_for("login"))

        connection = get_db_connection()

        cursor = connection.cursor(dictionary=True)

        cursor.execute(
            """
            SELECT id, full_name, email, role, is_active
            FROM users
            WHERE email = %s
            """,
            (email,)
        )

        user = cursor.fetchone()

        if user:
            if not user["is_active"]:
                cursor.close()
                connection.close()
                flash("This account is inactive. Contact the administrator.", "error")
                return redirect(url_for("login"))

            cursor.execute(
                """
                UPDATE users
                SET google_sub = %s
                WHERE id = %s
                """,
                (google_id, user["id"])
            )

            user_id = user["id"]
            role = user["role"]
            stored_name = user["full_name"]

        else:

            insert_cursor = connection.cursor()

            insert_cursor.execute(
                """
                INSERT INTO users
                (full_name, email, google_sub, role)
                VALUES (%s, %s, %s, 'student')
                """,
                (full_name, email, google_id)
            )

            user_id = insert_cursor.lastrowid

            insert_cursor.close()

            role = "student"
            stored_name = full_name

        connection.commit()

        cursor.close()
        connection.close()

        session.clear()

        session["user_id"] = user_id
        session["name"] = stored_name
        session["email"] = email
        session["role"] = role

        session.permanent = True
        session["login_session_id"] = record_user_login(user_id, "google")
        record_audit(user_id, "login", "user", user_id, {"method": "google"})

        flash(
            "You are signed in with Google. "
            "Your account is saved in MySQL.",
            "success"
        )

        return dashboard_for_role(role)

    except Exception:

        app.logger.exception(
            "Google OAuth callback failed"
        )

        flash(
            "Google sign-in couldn't be completed. "
            "Please try again or use email and password.",
            "error"
        )

        return redirect(url_for("login"))


# --------------------------------------------------
# GENERAL DASHBOARD
# --------------------------------------------------

@app.route("/dashboard")
@login_required
def dashboard():

    return dashboard_for_role(
        session.get("role", "student")
    )


# --------------------------------------------------
# STUDENT DASHBOARD
# --------------------------------------------------

@app.route("/student/dashboard")
@role_required("student", "admin")
def student_dashboard():
    """Main landing page for every student after registration or login."""
    connection = None
    cursor = None

    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        # Enrolled courses and each student's saved lesson progress.
        cursor.execute("""
            SELECT
                c.id, c.title, c.slug, c.description, c.category, c.level,
                c.thumbnail_url, c.banner_theme,
                COUNT(DISTINCT l.id) AS total_lessons,
                COUNT(DISTINCT lp.lesson_id) AS completed_lessons
            FROM enrollments e
            JOIN courses c ON c.id = e.course_id
            LEFT JOIN course_units cu ON cu.course_id = c.id
            LEFT JOIN lessons l ON l.unit_id = cu.id
            LEFT JOIN lesson_progress lp
                ON lp.lesson_id = l.id AND lp.user_id = e.user_id
            WHERE e.user_id = %s
              AND e.status = 'active'
              AND c.status = 'published'
            GROUP BY c.id
            ORDER BY e.enrolled_at DESC, c.id DESC
        """, (session["user_id"],))
        enrolled_courses = cursor.fetchall()

        for course in enrolled_courses:
            total = int(course.get("total_lessons") or 0)
            done = int(course.get("completed_lessons") or 0)
            course["progress_percent"] = round(done / total * 100) if total else 0

        # Published and Coming Soon courses that this student has not enrolled in yet.
        cursor.execute("""
            SELECT
                c.id, c.title, c.slug, c.description, c.category, c.level,
                c.thumbnail_url, c.banner_theme, c.status,
                COUNT(DISTINCT l.id) AS total_lessons
            FROM courses c
            LEFT JOIN course_units cu ON cu.course_id = c.id
            LEFT JOIN lessons l ON l.unit_id = cu.id
            LEFT JOIN enrollments e
                ON e.course_id = c.id
               AND e.user_id = %s
               AND e.status = 'active'
            WHERE c.status IN ('published', 'coming_soon', 'draft')
              AND e.id IS NULL
            GROUP BY c.id
            ORDER BY CASE
                         WHEN c.status = 'published' THEN 0
                         WHEN c.status = 'coming_soon' THEN 1
                         ELSE 2
                     END,
                     c.created_at DESC, c.id DESC
        """, (session["user_id"],))
        explore_courses = cursor.fetchall()

        enrolled_count = len(enrolled_courses)
        completed_count = sum(
            1 for course in enrolled_courses
            if course["total_lessons"] > 0
            and course["completed_lessons"] >= course["total_lessons"]
        )

        return render_template(
            "student_dashboard.html",
            student_name=session.get("name", "Student"),
            enrolled_courses=enrolled_courses,
            explore_courses=explore_courses,
            enrolled_count=enrolled_count,
            completed_count=completed_count,
            available_count=sum(1 for course in explore_courses if course.get("status") == "published"),
            is_admin_preview=(session.get("role") == "admin")
        )

    except MySQLError:
        app.logger.exception("Could not load student dashboard")
        flash("Your learning dashboard could not be loaded. Please try again.", "error")
        return render_template(
            "student_dashboard.html",
            student_name=session.get("name", "Student"),
            enrolled_courses=[],
            explore_courses=[],
            enrolled_count=0,
            completed_count=0,
            available_count=0,
            is_admin_preview=(session.get("role") == "admin")
        )
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


@app.route("/student/courses/<int:course_id>/enroll", methods=["POST"])
@role_required("student", "admin")
def student_enroll_course(course_id):
    """Enroll the signed-in user in a published course without relying on a unique key."""
    connection = None
    cursor = None

    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        cursor.execute("""
            SELECT id, title, slug AS course_slug
            FROM courses
            WHERE id = %s AND status = 'published'
            LIMIT 1
        """, (course_id,))
        course = cursor.fetchone()

        if not course:
            flash("That course is not currently available for enrollment.", "error")
            return redirect(url_for("student_dashboard"))

        user_id = session.get("user_id")
        if not user_id:
            flash("Your sign-in session has expired. Please sign in again.", "error")
            return redirect(url_for("login"))

        # Check first, so this works even if the enrollments table does not
        # have a UNIQUE(user_id, course_id) constraint.
        cursor.execute("""
            SELECT id, status
            FROM enrollments
            WHERE user_id = %s AND course_id = %s
            ORDER BY id DESC
            LIMIT 1
        """, (user_id, course_id))
        existing = cursor.fetchone()

        if existing:
            cursor.execute("""
                UPDATE enrollments
                SET status = 'active'
                WHERE id = %s
            """, (existing["id"],))
        else:
            cursor.execute("""
                INSERT INTO enrollments (user_id, course_id, status)
                VALUES (%s, %s, 'active')
            """, (user_id, course_id))

        connection.commit()
        app.logger.info(
            "Enrollment saved: user_id=%s course_id=%s existing=%s",
            user_id, course_id, bool(existing)
        )

        flash(f"You are now enrolled in {course['title']}. Happy learning!", "success")
        return redirect(url_for("course_detail", course_slug=course["course_slug"]))

    except MySQLError:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception(
            "Student course enrollment failed for user_id=%s course_id=%s",
            session.get("user_id"), course_id
        )
        flash("We couldn't enroll you in that course. Check the VS Code terminal for details.", "error")
        return redirect(url_for("student_dashboard"))
    except Exception:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception(
            "Unexpected enrollment error for user_id=%s course_id=%s",
            session.get("user_id"), course_id
        )
        flash("An unexpected error stopped enrollment. Check the VS Code terminal.", "error")
        return redirect(url_for("student_dashboard"))
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


# --------------------------------------------------
# INSTRUCTOR DASHBOARD
# --------------------------------------------------

@app.route("/instructor/dashboard")
@role_required("instructor")
def instructor_dashboard():

    return render_template(
        "dashboard.html",
        dashboard_title="Instructor dashboard",
        role_label="Instructor"
    )


# --------------------------------------------------
# ADMIN DASHBOARD
# --------------------------------------------------

@app.route("/admin/dashboard")
@role_required("admin")
def admin_dashboard():
    connection = get_db_connection()
    cursor = connection.cursor(dictionary=True)
    cursor.execute("SELECT COUNT(*) AS total FROM courses")
    course_count = cursor.fetchone()["total"]
    cursor.execute("SELECT COUNT(*) AS total FROM courses WHERE status = 'published'")
    published_count = cursor.fetchone()["total"]
    cursor.execute("SELECT COUNT(*) AS total FROM users WHERE role = 'student'")
    student_count = cursor.fetchone()["total"]
    cursor.execute("SELECT COUNT(*) AS total FROM users WHERE role = 'admin'")
    admin_count = cursor.fetchone()["total"]
    cursor.close()
    connection.close()
    return render_template(
        "admin_dashboard.html",
        course_count=course_count,
        published_count=published_count,
        student_count=student_count,
        admin_count=admin_count
    )


@app.route("/admin/courses")
@role_required("admin")
def admin_courses():
    connection = get_db_connection()
    cursor = connection.cursor(dictionary=True)
    cursor.execute("""
        SELECT c.id, c.title, c.slug, c.description, c.category,
               c.level, c.status, c.created_at, c.banner_theme,
               COUNT(DISTINCT u.id) AS unit_count,
               COUNT(DISTINCT l.id) AS lesson_count
        FROM courses c
        LEFT JOIN course_units u ON u.course_id = c.id
        LEFT JOIN lessons l ON l.unit_id = u.id
        GROUP BY c.id
        ORDER BY c.created_at DESC
    """)
    courses = cursor.fetchall()
    cursor.close()
    connection.close()
    response = app.make_response(render_template("admin_courses.html", courses=courses))
    # Ensure the browser does not keep serving a stale Manage Courses page after template updates.
    response.headers["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
    response.headers["Pragma"] = "no-cache"
    response.headers["Expires"] = "0"
    return response


@app.route("/admin/courses/new", methods=["GET", "POST"])
@app.route("/admin/courses/<int:course_id>/edit", methods=["GET", "POST"])
@role_required("admin")
def admin_course_form(course_id=None):
    connection = get_db_connection()
    cursor = connection.cursor(dictionary=True)
    course = None

    if course_id is not None:
        cursor.execute("SELECT * FROM courses WHERE id = %s", (course_id,))
        course = cursor.fetchone()
        if not course:
            cursor.close()
            connection.close()
            flash("Course not found.", "error")
            return redirect(url_for("admin_courses"))

    if request.method == "POST":
        title = request.form.get("title", "").strip()
        slug = request.form.get("slug", "").strip().lower()
        description = request.form.get("description", "").strip()
        category = request.form.get("category", "").strip()
        level = request.form.get("level", "Beginner").strip()
        status = request.form.get("status", "draft")
        banner_theme = request.form.get("banner_theme", "green").strip().lower()
        allowed_themes = {"green", "blue", "orange", "purple", "rose", "teal"}
        if banner_theme not in allowed_themes:
            banner_theme = "green"
        if status not in ("draft", "published", "coming_soon"):
            status = "draft"

        if not title or not slug:
            flash("Course title and URL slug are required.", "error")
        else:
            try:
                if course_id is None:
                    cursor.execute("""
                        INSERT INTO courses
                        (title, slug, description, category, level, status, banner_theme, created_by)
                        VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
                    """, (title, slug, description, category, level, status, banner_theme, session["user_id"]))
                else:
                    cursor.execute("""
                        UPDATE courses
                        SET title=%s, slug=%s, description=%s, category=%s,
                            level=%s, status=%s, banner_theme=%s
                        WHERE id=%s
                    """, (title, slug, description, category, level, status, banner_theme, course_id))
                connection.commit()
                flash("Course saved successfully.", "success")
                cursor.close()
                connection.close()
                return redirect(url_for("admin_courses"))
            except MySQLError as exc:
                connection.rollback()
                app.logger.exception("Course save failed")
                if getattr(exc, "errno", None) == 1062:
                    flash("That course URL slug is already in use.", "error")
                else:
                    flash("Could not save the course. Check the server output.", "error")

    cursor.close()
    connection.close()
    return render_template("admin_course_form.html", course=course)


@app.route("/admin/courses/<int:course_id>/delete", methods=["POST"])
@role_required("admin")
def admin_course_delete(course_id):
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("DELETE FROM courses WHERE id = %s", (course_id,))
    connection.commit()
    deleted = cursor.rowcount
    cursor.close()
    connection.close()
    flash("Course deleted." if deleted else "Course not found.", "success" if deleted else "error")
    return redirect(url_for("admin_courses"))


@app.route("/admin/courses/<int:course_id>")
@role_required("admin")
def admin_course_content(course_id):
    connection = get_db_connection()
    cursor = connection.cursor(dictionary=True)
    cursor.execute("SELECT * FROM courses WHERE id = %s", (course_id,))
    course = cursor.fetchone()
    if not course:
        cursor.close()
        connection.close()
        flash("Course not found.", "error")
        return redirect(url_for("admin_courses"))

    cursor.execute("""
        SELECT u.* FROM course_units u
        WHERE u.course_id = %s ORDER BY u.sort_order, u.id
    """, (course_id,))
    units = cursor.fetchall()
    for unit in units:
        cursor.execute("""
            SELECT * FROM lessons WHERE unit_id = %s
            ORDER BY sort_order, id
        """, (unit["id"],))
        unit["lessons"] = cursor.fetchall()
        cursor.execute("SELECT * FROM quizzes WHERE unit_id = %s", (unit["id"],))
        unit["quizzes"] = cursor.fetchall()
        for quiz in unit["quizzes"]:
            cursor.execute("""
                SELECT * FROM quiz_questions WHERE quiz_id = %s
                ORDER BY sort_order, id
            """, (quiz["id"],))
            quiz["questions"] = cursor.fetchall()
            for question in quiz["questions"]:
                cursor.execute("""
                    SELECT * FROM quiz_options WHERE question_id = %s ORDER BY id
                """, (question["id"],))
                question["options"] = cursor.fetchall()
        for lesson in unit["lessons"]:
            cursor.execute("""
                SELECT id, title, original_name, file_path, file_type, file_size, sort_order
                FROM lesson_materials WHERE lesson_id=%s ORDER BY sort_order, id
            """, (lesson["id"],))
            lesson["materials"] = cursor.fetchall()

    cursor.close()
    connection.close()
    return render_template("admin_course_content.html", course=course, units=units)


@app.route("/admin/courses/<int:course_id>/units/add", methods=["POST"])
@role_required("admin")
def admin_unit_add(course_id):
    title = request.form.get("title", "").strip()
    if title:
        connection = get_db_connection()
        cursor = connection.cursor()
        cursor.execute("""
            INSERT INTO course_units (course_id, title, description, sort_order)
            VALUES (%s, %s, %s, %s)
        """, (course_id, title, request.form.get("description", "").strip(),
              request.form.get("sort_order", 0) or 0))
        connection.commit()
        cursor.close()
        connection.close()
        flash("Topic added.", "success")
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/units/<int:unit_id>/edit", methods=["POST"])
@role_required("admin")
def admin_unit_edit(unit_id):
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        UPDATE course_units SET title=%s, description=%s
        WHERE id=%s
    """, (request.form.get("title", "").strip(),
          request.form.get("description", "").strip(), unit_id))
    connection.commit()
    cursor.close()
    connection.close()
    flash("Topic updated.", "success")
    return redirect(request.referrer or url_for("admin_courses"))


@app.route("/admin/units/<int:unit_id>/delete", methods=["POST"])
@role_required("admin")
def admin_unit_delete(unit_id):
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("SELECT course_id FROM course_units WHERE id=%s", (unit_id,))
    row = cursor.fetchone()
    if not row:
        cursor.close()
        connection.close()
        flash("Topic not found.", "error")
        return redirect(url_for("admin_courses"))
    course_id = row[0]
    cursor.execute("DELETE FROM course_units WHERE id=%s", (unit_id,))
    connection.commit()
    cursor.close()
    connection.close()
    flash("Topic and its lessons/quizzes deleted.", "success")
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/units/<int:unit_id>/lessons/add", methods=["POST"])
@role_required("admin")
def admin_lesson_add(unit_id):
    """Create a lesson and, for video lessons, save an uploaded MP4/WebM in the same request."""
    title = request.form.get("title", "").strip()
    content = request.form.get("content", "").strip()
    video_url = request.form.get("video_url", "").strip()
    video_source = request.form.get("video_source_choice", "link").strip().lower()
    video_file = request.files.get("video_file")

    if not title:
        flash("Enter a lesson title.", "error")
        return redirect(request.referrer or url_for("admin_courses"))

    if video_source == "upload":
        if not video_file or not video_file.filename:
            flash("Choose an MP4 or WEBM file for this video lesson.", "error")
            return redirect(request.referrer or url_for("admin_courses"))
        original_name = secure_filename(video_file.filename)
        extension = original_name.rsplit(".", 1)[-1].lower() if "." in original_name else ""
        if extension not in {"mp4", "webm"}:
            flash("Only MP4 and WEBM video files are supported.", "error")
            return redirect(request.referrer or url_for("admin_courses"))
        video_url = ""
    else:
        original_name = ""
        extension = ""

    os.makedirs(UPLOAD_FOLDER, exist_ok=True)
    connection = None
    cursor = None
    saved_path = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor()
        cursor.execute("""
            SELECT course_id FROM course_units WHERE id=%s
        """, (unit_id,))
        unit_row = cursor.fetchone()
        if not unit_row:
            flash("Section not found.", "error")
            return redirect(url_for("admin_courses"))
        course_id = unit_row[0]

        cursor.execute("""
            INSERT INTO lessons (unit_id, title, content, video_url, sort_order)
            VALUES (%s, %s, %s, %s, %s)
        """, (
            unit_id,
            title,
            content,
            video_url,
            request.form.get("sort_order", 0) or 0
        ))
        lesson_id = cursor.lastrowid

        if video_source == "upload":
            stored_name = f"{uuid.uuid4().hex}.{extension}"
            saved_path = os.path.join(UPLOAD_FOLDER, stored_name)
            video_file.save(saved_path)
            relative_path = f"uploads/lesson_materials/{stored_name}"
            cursor.execute("""
                INSERT INTO lesson_materials
                    (lesson_id, title, original_name, file_path, file_type, file_size, sort_order)
                VALUES (%s, %s, %s, %s, 'video', %s, 0)
            """, (
                lesson_id,
                os.path.splitext(original_name)[0],
                original_name,
                relative_path,
                os.path.getsize(saved_path)
            ))

        connection.commit()
        flash(
            "Video lesson and MP4 saved successfully." if video_source == "upload"
            else "Lesson added.",
            "success"
        )
        return redirect(url_for("admin_course_content", course_id=course_id))
    except Exception:
        if connection and connection.is_connected():
            connection.rollback()
        if saved_path and os.path.isfile(saved_path):
            try:
                os.remove(saved_path)
            except OSError:
                app.logger.warning("Could not remove incomplete lesson video: %s", saved_path)
        app.logger.exception("Could not create lesson")
        flash("The lesson could not be saved. Check the VS Code terminal for details.", "error")
        return redirect(request.referrer or url_for("admin_courses"))
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


@app.route("/admin/lessons/<int:lesson_id>/edit", methods=["POST"])
@role_required("admin")
def admin_lesson_edit(lesson_id):
    connection = get_db_connection()
    cursor = connection.cursor()
    submitted_video_url = request.form.get("video_url")
    if submitted_video_url is None:
        cursor.execute("""
            UPDATE lessons SET title=%s, content=%s WHERE id=%s
        """, (request.form.get("title", "").strip(),
              request.form.get("content", "").strip(), lesson_id))
    else:
        cursor.execute("""
            UPDATE lessons SET title=%s, content=%s, video_url=%s
            WHERE id=%s
        """, (request.form.get("title", "").strip(),
              request.form.get("content", "").strip(),
              submitted_video_url.strip(), lesson_id))
    connection.commit()
    cursor.execute("""
        SELECT u.course_id FROM lessons l
        JOIN course_units u ON u.id=l.unit_id WHERE l.id=%s
    """, (lesson_id,))
    row = cursor.fetchone()
    cursor.close()
    connection.close()
    flash("Lesson updated.", "success")
    return redirect(url_for("admin_course_content", course_id=row[0]))


@app.route("/admin/lessons/<int:lesson_id>/delete", methods=["POST"])
@role_required("admin")
def admin_lesson_delete(lesson_id):
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        SELECT u.course_id FROM lessons l
        JOIN course_units u ON u.id=l.unit_id WHERE l.id=%s
    """, (lesson_id,))
    row = cursor.fetchone()
    if not row:
        cursor.close()
        connection.close()
        flash("Lesson not found.", "error")
        return redirect(url_for("admin_courses"))
    course_id = row[0]
    cursor.execute("DELETE FROM lessons WHERE id=%s", (lesson_id,))
    connection.commit()
    cursor.close()
    connection.close()
    flash("Lesson deleted.", "success")
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/lessons/<int:lesson_id>/materials/add", methods=["POST"])
@role_required("admin")
def admin_lesson_material_add(lesson_id):
    uploaded = request.files.getlist("materials")
    if not uploaded or not any(file and file.filename for file in uploaded):
        flash("Choose at least one file to upload.", "error")
        return redirect(request.referrer or url_for("admin_courses"))

    os.makedirs(UPLOAD_FOLDER, exist_ok=True)
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        SELECT u.course_id FROM lessons l
        JOIN course_units u ON u.id=l.unit_id WHERE l.id=%s
    """, (lesson_id,))
    row = cursor.fetchone()
    if not row:
        cursor.close(); connection.close()
        flash("Lesson not found.", "error")
        return redirect(url_for("admin_courses"))
    course_id = row[0]

    saved = 0
    try:
        for file in uploaded:
            if not file or not file.filename:
                continue
            original = secure_filename(file.filename)
            extension = original.rsplit(".", 1)[-1].lower() if "." in original else ""
            if extension not in ALLOWED_MATERIAL_EXTENSIONS:
                continue
            stored = f"{uuid.uuid4().hex}.{extension}"
            destination = os.path.join(UPLOAD_FOLDER, stored)
            file.save(destination)
            relative_path = f"uploads/lesson_materials/{stored}"
            file_type = "image" if extension in {"png", "jpg", "jpeg", "webp"} else ("video" if extension in {"mp4", "webm"} else "document")
            cursor.execute("""
                INSERT INTO lesson_materials (lesson_id, title, original_name, file_path, file_type, file_size, sort_order)
                VALUES (%s, %s, %s, %s, %s, %s, 0)
            """, (lesson_id, os.path.splitext(original)[0], original, relative_path, file_type, os.path.getsize(destination)))
            saved += 1
        connection.commit()
        flash(f"Uploaded {saved} material file(s). Unsupported file types were skipped.", "success" if saved else "error")
    except Exception:
        connection.rollback()
        app.logger.exception("Lesson material upload failed")
        flash("Upload failed. Check file size and server permissions.", "error")
    finally:
        cursor.close(); connection.close()
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/lessons/<int:lesson_id>/video/replace", methods=["POST"])
@role_required("admin")
def admin_lesson_video_replace(lesson_id):
    video = request.files.get("video_file")
    if not video or not video.filename:
        flash("Choose an MP4 or WEBM video to replace the current video.", "error")
        return redirect(request.referrer or url_for("admin_courses"))

    original = secure_filename(video.filename)
    extension = original.rsplit(".", 1)[-1].lower() if "." in original else ""
    if extension not in {"mp4", "webm"}:
        flash("Only MP4 and WEBM video files are supported.", "error")
        return redirect(request.referrer or url_for("admin_courses"))

    os.makedirs(UPLOAD_FOLDER, exist_ok=True)
    stored = f"{uuid.uuid4().hex}.{extension}"
    destination = os.path.join(UPLOAD_FOLDER, stored)
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        SELECT u.course_id FROM lessons l
        JOIN course_units u ON u.id=l.unit_id WHERE l.id=%s
    """, (lesson_id,))
    lesson_row = cursor.fetchone()
    if not lesson_row:
        cursor.close(); connection.close()
        flash("Lesson not found.", "error")
        return redirect(url_for("admin_courses"))
    course_id = lesson_row[0]
    old_paths = []
    try:
        cursor.execute("SELECT file_path FROM lesson_materials WHERE lesson_id=%s AND file_type='video'", (lesson_id,))
        old_paths = [row[0] for row in cursor.fetchall()]
        video.save(destination)
        cursor.execute("DELETE FROM lesson_materials WHERE lesson_id=%s AND file_type='video'", (lesson_id,))
        cursor.execute("""
            INSERT INTO lesson_materials
                (lesson_id, title, original_name, file_path, file_type, file_size, sort_order)
            VALUES (%s, %s, %s, %s, 'video', %s, 0)
        """, (lesson_id, os.path.splitext(original)[0], original,
              f"uploads/lesson_materials/{stored}", os.path.getsize(destination)))
        connection.commit()
        for old_path in old_paths:
            old_abs = os.path.join(app.root_path, "static", os.path.basename(str(old_path))) if str(old_path).startswith("static/") else os.path.join(app.root_path, "static", str(old_path))
            if os.path.isfile(old_abs) and os.path.abspath(old_abs) != os.path.abspath(destination):
                try: os.remove(old_abs)
                except OSError: app.logger.warning("Could not remove replaced video: %s", old_abs)
        flash("Video replaced successfully. Your documents and images were kept.", "success")
    except Exception:
        connection.rollback()
        if os.path.isfile(destination):
            try: os.remove(destination)
            except OSError: pass
        app.logger.exception("Video replacement failed")
        flash("Could not replace the video. Check the VS Code terminal.", "error")
    finally:
        cursor.close(); connection.close()
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/lesson-material/<int:material_id>/file")
@role_required("student", "admin")
def lesson_material_file(material_id):
    """Serve a lesson file using its DB record, tolerating legacy path prefixes."""
    connection = get_db_connection()
    cursor = connection.cursor(dictionary=True)
    try:
        cursor.execute("""
            SELECT lm.file_path, lm.original_name, u.course_id, c.slug
            FROM lesson_materials lm
            JOIN lessons l ON l.id=lm.lesson_id
            JOIN course_units u ON u.id=l.unit_id
            JOIN courses c ON c.id=u.course_id
            WHERE lm.id=%s
        """, (material_id,))
        row = cursor.fetchone()
        if not row:
            return "Learning material not found.", 404
        if session.get("role") != "admin":
            cursor.execute("""
                SELECT 1 FROM enrollments e JOIN courses c ON c.id=e.course_id
                WHERE e.user_id=%s AND e.course_id=%s AND e.status='active' AND c.status='published'
            """, (session.get("user_id"), row["course_id"]))
            if not cursor.fetchone():
                return render_template("access_denied.html"), 403
        raw = str(row["file_path"] or "").replace("\\", "/").strip()
        raw = raw.lstrip("/")
        candidates = []
        if raw.startswith("static/"): raw = raw[7:]
        candidates.append(os.path.join(app.root_path, "static", raw))
        candidates.append(os.path.join(app.root_path, raw))
        basename = os.path.basename(raw)
        upload_root = os.path.join(app.root_path, "static", "uploads")
        if basename and os.path.isdir(upload_root):
            for root, _, files in os.walk(upload_root):
                if basename in files:
                    candidates.append(os.path.join(root, basename))
                    break
        safe_root = os.path.realpath(os.path.join(app.root_path, "static"))
        for candidate in candidates:
            absolute = os.path.realpath(candidate)
            if absolute.startswith(safe_root + os.sep) and os.path.isfile(absolute):
                return send_file(absolute, as_attachment=False, download_name=row["original_name"] or basename)
        app.logger.warning("Lesson material file missing: id=%s path=%s", material_id, row["file_path"])
        return "The learning material file is missing from the server uploads folder.", 404
    finally:
        cursor.close(); connection.close()


@app.route("/admin/materials/<int:material_id>/delete", methods=["POST"])
@role_required("admin")
def admin_lesson_material_delete(material_id):
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        SELECT lm.file_path, u.course_id FROM lesson_materials lm
        JOIN lessons l ON l.id=lm.lesson_id
        JOIN course_units u ON u.id=l.unit_id WHERE lm.id=%s
    """, (material_id,))
    row = cursor.fetchone()
    if not row:
        cursor.close(); connection.close()
        flash("Material not found.", "error")
        return redirect(url_for("admin_courses"))
    file_path, course_id = row
    cursor.execute("DELETE FROM lesson_materials WHERE id=%s", (material_id,))
    connection.commit()
    cursor.close(); connection.close()
    absolute = os.path.join(app.root_path, "static", file_path)
    try:
        if os.path.isfile(absolute): os.remove(absolute)
    except OSError:
        app.logger.warning("Could not remove uploaded material file: %s", absolute)
    flash("Material deleted.", "success")
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/units/<int:unit_id>/quizzes/add", methods=["POST"])
@role_required("admin")
def admin_quiz_add(unit_id):
    title = request.form.get("title", "").strip()
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        INSERT INTO quizzes (unit_id, title, pass_mark)
        VALUES (%s, %s, %s)
    """, (unit_id, title, request.form.get("pass_mark", 50) or 50))
    connection.commit()
    cursor.execute("SELECT course_id FROM course_units WHERE id=%s", (unit_id,))
    course_id = cursor.fetchone()[0]
    cursor.close()
    connection.close()
    flash("Quiz created. Add questions from the course editor.", "success")
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/quizzes/<int:quiz_id>/questions/add", methods=["POST"])
@role_required("admin")
def admin_question_add(quiz_id):
    question = request.form.get("question_text", "").strip()
    options = [request.form.get(f"option{i}", "").strip() for i in range(1, 5)]
    correct = request.form.get("correct_option", "1")
    if not question or not all(options):
        flash("Enter the question and all four options.", "error")
        return redirect(request.referrer or url_for("admin_courses"))
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        INSERT INTO quiz_questions (quiz_id, question_text, points)
        VALUES (%s, %s, %s)
    """, (quiz_id, question, request.form.get("points", 1) or 1))
    question_id = cursor.lastrowid
    for index, option in enumerate(options, start=1):
        cursor.execute("""
            INSERT INTO quiz_options (question_id, option_text, is_correct)
            VALUES (%s, %s, %s)
        """, (question_id, option, index == int(correct)))
    connection.commit()
    cursor.execute("""
        SELECT u.course_id FROM quizzes q
        JOIN course_units u ON u.id=q.unit_id WHERE q.id=%s
    """, (quiz_id,))
    course_id = cursor.fetchone()[0]
    cursor.close()
    connection.close()
    flash("Question and answer options added.", "success")
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/questions/<int:question_id>/delete", methods=["POST"])
@role_required("admin")
def admin_question_delete(question_id):
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        SELECT u.course_id FROM quiz_questions qq
        JOIN quizzes q ON q.id=qq.quiz_id
        JOIN course_units u ON u.id=q.unit_id WHERE qq.id=%s
    """, (question_id,))
    row = cursor.fetchone()
    if not row:
        cursor.close()
        connection.close()
        flash("Question not found.", "error")
        return redirect(url_for("admin_courses"))
    course_id = row[0]
    cursor.execute("DELETE FROM quiz_questions WHERE id=%s", (question_id,))
    connection.commit()
    cursor.close()
    connection.close()
    flash("Question deleted.", "success")
    return redirect(url_for("admin_course_content", course_id=course_id))


@app.route("/admin/users")
@role_required("admin")
def admin_users():
    connection = get_db_connection()
    cursor = connection.cursor(dictionary=True)
    cursor.execute("""
        SELECT id, full_name, email, role, is_active, created_at
        FROM users WHERE role='student' ORDER BY created_at DESC
    """)
    students = cursor.fetchall()
    cursor.execute("""
        SELECT id, full_name, email, role, is_active, created_at
        FROM users WHERE role='admin' ORDER BY created_at DESC
    """)
    admins = cursor.fetchall()
    cursor.close()
    connection.close()
    return render_template("admin_users.html", students=students, admins=admins)


@app.route("/admin/users/<int:user_id>/learning")
@role_required("admin")
def admin_user_learning(user_id):
    """Read-only overview of one student's saved LMS activity."""
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        cursor.execute("""
            SELECT id, full_name, email, created_at, is_active
            FROM users
            WHERE id = %s AND role = 'student'
        """, (user_id,))
        student = cursor.fetchone()
        if not student:
            flash("Student account not found.", "error")
            return redirect(url_for("admin_users"))

        cursor.execute("""
            SELECT
                c.id AS course_id,
                c.title AS course_title,
                e.enrolled_at,
                e.status AS enrollment_status,
                COALESCE(cr.lessons_completed, COALESCE(lp.completed_lessons, 0)) AS lessons_completed,
                COALESCE(cr.lessons_total, COALESCE(lt.total_lessons, 0)) AS lessons_total,
                COALESCE(
                    cr.completion_percentage,
                    CASE WHEN COALESCE(lt.total_lessons, 0) = 0 THEN 0
                         ELSE ROUND(COALESCE(lp.completed_lessons, 0) * 100.0 / lt.total_lessons, 2)
                    END
                ) AS completion_percentage,
                cr.completed_at
            FROM enrollments e
            JOIN courses c ON c.id = e.course_id
            LEFT JOIN course_results cr
                ON cr.user_id = e.user_id AND cr.course_id = e.course_id
            LEFT JOIN (
                SELECT cu.course_id, COUNT(DISTINCT l.id) AS total_lessons
                FROM course_units cu
                LEFT JOIN lessons l ON l.unit_id = cu.id
                GROUP BY cu.course_id
            ) lt ON lt.course_id = c.id
            LEFT JOIN (
                SELECT lp.user_id, cu.course_id,
                       COUNT(DISTINCT lp.lesson_id) AS completed_lessons
                FROM lesson_progress lp
                JOIN lessons l ON l.id = lp.lesson_id
                JOIN course_units cu ON cu.id = l.unit_id
                GROUP BY lp.user_id, cu.course_id
            ) lp ON lp.user_id = e.user_id AND lp.course_id = e.course_id
            WHERE e.user_id = %s
            ORDER BY e.enrolled_at DESC
        """, (user_id,))
        courses = cursor.fetchall()

        cursor.execute("""
            SELECT qa.id AS attempt_id, q.title AS quiz_title,
                   c.title AS course_title, qa.score, qa.total_points,
                   qa.percentage, qa.passed, qa.submitted_at
            FROM quiz_attempts qa
            JOIN quizzes q ON q.id = qa.quiz_id
            JOIN course_units cu ON cu.id = q.unit_id
            JOIN courses c ON c.id = cu.course_id
            WHERE qa.user_id = %s
            ORDER BY qa.submitted_at DESC, qa.id DESC
            LIMIT 100
        """, (user_id,))
        quiz_attempts = cursor.fetchall()

        cursor.execute("""
            SELECT id, certificate_code, course_title, issued_at, status
            FROM certificates
            WHERE user_id = %s
            ORDER BY issued_at DESC, id DESC
        """, (user_id,))
        certificates = cursor.fetchall()

        cursor.execute("""
            SELECT action, entity_type, entity_id, details, created_at
            FROM audit_logs
            WHERE user_id = %s
            ORDER BY created_at DESC, id DESC
            LIMIT 30
        """, (user_id,))
        activity_logs = cursor.fetchall()

        cursor.execute("""
            SELECT COUNT(*) AS total,
                   COALESCE(AVG(completion_percentage), 0) AS average_progress
            FROM course_results
            WHERE user_id = %s
        """, (user_id,))
        result_summary = cursor.fetchone() or {}

        summary = {
            "enrolled_courses": len(courses),
            "quiz_attempts": len(quiz_attempts),
            "certificates": len(certificates),
            "average_progress": round(float(result_summary.get("average_progress") or 0), 1),
        }

        return render_template(
            "admin_user_learning.html",
            student=student,
            courses=courses,
            quiz_attempts=quiz_attempts,
            certificates=certificates,
            activity_logs=activity_logs,
            summary=summary,
        )
    except MySQLError:
        app.logger.exception("Could not load student learning records")
        flash("Could not load this student's learning records. Check the Flask terminal.", "error")
        return redirect(url_for("admin_users"))
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


@app.route("/admin/users/<int:user_id>/edit", methods=["GET", "POST"])
@role_required("admin")
def admin_user_edit(user_id):
    connection = get_db_connection()
    cursor = connection.cursor(dictionary=True)
    cursor.execute("SELECT id, full_name, email, role, is_active FROM users WHERE id=%s", (user_id,))
    user = cursor.fetchone()

    if not user or user["role"] != "student":
        cursor.close()
        connection.close()
        flash("Student account not found.", "error")
        return redirect(url_for("admin_users"))

    if request.method == "POST":
        full_name = request.form.get("full_name", "").strip()
        new_password = request.form.get("new_password", "")
        if not full_name:
            flash("Name cannot be empty.", "error")
        elif new_password and len(new_password) < 8:
            flash("New password must contain at least 8 characters.", "error")
        else:
            try:
                if new_password:
                    cursor.execute("UPDATE users SET full_name=%s, password_hash=%s WHERE id=%s AND role='student'",
                                   (full_name, generate_password_hash(new_password), user_id))
                else:
                    cursor.execute("UPDATE users SET full_name=%s WHERE id=%s AND role='student'",
                                   (full_name, user_id))

                selected_ids = {int(v) for v in request.form.getlist("course_ids") if v.isdigit()}
                cursor.execute("SELECT id FROM courses")
                valid_ids = {row["id"] for row in cursor.fetchall()}
                selected_ids &= valid_ids
                cursor.execute("SELECT course_id FROM enrollments WHERE user_id=%s", (user_id,))
                current_ids = {row["course_id"] for row in cursor.fetchall()}

                for cid in current_ids - selected_ids:
                    cursor.execute("DELETE FROM enrollments WHERE user_id=%s AND course_id=%s", (user_id, cid))
                for cid in selected_ids - current_ids:
                    cursor.execute("INSERT INTO enrollments (user_id, course_id, status) VALUES (%s,%s,'active')",
                                   (user_id, cid))

                connection.commit()
                cursor.close()
                connection.close()
                flash("Student details and course enrollments updated.", "success")
                return redirect(url_for("admin_users"))
            except (MySQLError, ValueError):
                connection.rollback()
                app.logger.exception("Student update failed")
                flash("Could not update this student.", "error")

    cursor.execute("""
        SELECT c.id, c.title, CASE WHEN e.id IS NULL THEN 0 ELSE 1 END AS selected
        FROM courses c LEFT JOIN enrollments e
          ON e.course_id=c.id AND e.user_id=%s ORDER BY c.title
    """, (user_id,))
    courses = cursor.fetchall()
    cursor.close()
    connection.close()
    return render_template("admin_user_edit.html", user=user, courses=courses)


@app.route("/admin/users/<int:user_id>/delete", methods=["POST"])
@role_required("admin")
def admin_user_delete(user_id):
    """Delete a student and their saved learning records in one transaction."""
    if int(user_id) == int(session.get("user_id", 0)):
        flash("You cannot delete your own administrator account.", "error")
        return redirect(url_for("admin_users"))

    connection = None
    cursor = None

    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        # Only student accounts may be deleted from this screen.
        cursor.execute(
            "SELECT id FROM users WHERE id = %s AND role = 'student' FOR UPDATE",
            (user_id,)
        )
        student = cursor.fetchone()

        if not student:
            connection.rollback()
            flash("Student account not found.", "error")
            return redirect(url_for("admin_users"))

        # Explicitly remove dependent records before deleting the account.
        # This also works if an older database schema lacks ON DELETE CASCADE.
        cursor.execute("DELETE FROM lesson_progress WHERE user_id = %s", (user_id,))
        cursor.execute("DELETE FROM quiz_attempts WHERE user_id = %s", (user_id,))
        cursor.execute("DELETE FROM enrollments WHERE user_id = %s", (user_id,))

        cursor.execute(
            "DELETE FROM users WHERE id = %s AND role = 'student'",
            (user_id,)
        )
        deleted = cursor.rowcount

        if deleted != 1:
            raise RuntimeError("The student account was not deleted.")

        connection.commit()
        flash("Student account and related learning records deleted successfully.", "success")

    except Exception:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Student account deletion failed")
        flash("Could not delete this account. Check the Flask terminal for the database error.", "error")

    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()

    return redirect(url_for("admin_users"))


@app.route("/admin/users/<int:user_id>/demote", methods=["POST"])
@role_required("admin")
def admin_demote_user(user_id):
    if user_id == session.get("user_id"):
        flash("You cannot change your own administrator role.", "error")
        return redirect(url_for("admin_users"))

    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute(
        "UPDATE users SET role='student' WHERE id=%s AND role='admin'",
        (user_id,)
    )
    connection.commit()
    changed = cursor.rowcount
    cursor.close()
    connection.close()

    flash(
        "Administrator changed back to a student account." if changed
        else "Administrator account not found.",
        "success" if changed else "error"
    )
    return redirect(url_for("admin_users"))


@app.route("/admin/users/<int:user_id>/promote", methods=["POST"])
@role_required("admin")
def admin_promote_user(user_id):
    if user_id == session.get("user_id"):
        flash("You cannot change your own administrator role here.", "error")
        return redirect(url_for("admin_users"))
    connection = get_db_connection()
    cursor = connection.cursor()
    cursor.execute("""
        UPDATE users SET role='admin'
        WHERE id=%s AND role='student'
    """, (user_id,))
    connection.commit()
    changed = cursor.rowcount
    cursor.close()
    connection.close()
    flash("User promoted to administrator." if changed else "Student not found or already promoted.",
          "success" if changed else "error")
    return redirect(url_for("admin_users"))


@app.route("/admin/users/<int:user_id>/toggle-active", methods=["POST"])
@role_required("admin")
def admin_toggle_user_active(user_id):
    """Activate or deactivate a student account from Admin > People."""
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)
        cursor.execute(
            "SELECT id, full_name, is_active FROM users WHERE id=%s AND role='student' FOR UPDATE",
            (user_id,)
        )
        user = cursor.fetchone()
        if not user:
            connection.rollback()
            flash("Student account not found.", "error")
            return redirect(url_for("admin_users"))

        new_status = 0 if bool(user["is_active"]) else 1
        cursor.execute(
            "UPDATE users SET is_active=%s WHERE id=%s AND role='student'",
            (new_status, user_id)
        )
        connection.commit()
        record_audit(
            session.get("user_id"),
            "user_activated" if new_status else "user_deactivated",
            "user",
            user_id,
            {"student_name": user["full_name"], "is_active": bool(new_status)},
        )
        flash(
            f"{user['full_name']}'s account has been {'activated' if new_status else 'deactivated'}.",
            "success"
        )
    except Exception:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Could not change student account status")
        flash("Could not update the account status. Check the server log.", "error")
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()
    return redirect(url_for("admin_users"))


# --------------------------------------------------
# USER PROFILE
# --------------------------------------------------

@app.route("/profile")
@login_required
def profile():
    device_history = []
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        # Expire any session that has not been active for eight days.
        cursor.execute(
            """
            UPDATE user_sessions
            SET logged_out_at = CURRENT_TIMESTAMP
            WHERE user_id=%s
              AND logged_out_at IS NULL
              AND (last_seen_at IS NULL OR last_seen_at < DATE_SUB(CURRENT_TIMESTAMP, INTERVAL %s DAY))
            """,
            (session["user_id"], DEVICE_INACTIVE_DAYS),
        )
        connection.commit()

        cursor.execute(
            """
            SELECT id, login_method, ip_address, user_agent,
                   logged_in_at, logged_out_at, last_seen_at
            FROM user_sessions
            WHERE user_id=%s
            ORDER BY COALESCE(last_seen_at, logged_in_at) DESC, id DESC
            LIMIT 50
            """,
            (session["user_id"],),
        )
        device_history = cursor.fetchall()

        for device in device_history:
            device["is_current"] = device["id"] == session.get("login_session_id") and device["logged_out_at"] is None
            device.update(describe_device_details(device.get("user_agent")))
            if device["logged_out_at"] is not None:
                device["status"] = "Signed out"
                device["status_key"] = "signed-out"
            else:
                device["status"] = "Active"
                device["status_key"] = "active"

    except MySQLError:
        app.logger.exception("Could not load account device history")
        flash("Device information could not be loaded right now.", "error")
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()

    return render_template(
        "profile.html",
        profile_name=session.get("name", "Learner"),
        profile_email=session.get("email", ""),
        profile_role=session.get("role", "student").title(),
        device_history=device_history,
        inactive_days=DEVICE_INACTIVE_DAYS,
    )


def describe_device_details(user_agent):
    """Identify a practical device icon, platform and browser from user-agent text."""
    agent = (user_agent or "").lower()

    if any(token in agent for token in ("iphone", "ipad", "ipod", "android")):
        device_type = "mobile"
        device_icon = "smartphone"
    elif any(token in agent for token in ("windows", "macintosh", "mac os", "linux", "x11")):
        device_type = "computer"
        device_icon = "monitor"
    else:
        device_type = "device"
        device_icon = "laptop"

    if "edg/" in agent:
        browser = "Microsoft Edge"
    elif "opr/" in agent or "opera" in agent:
        browser = "Opera"
    elif "firefox/" in agent:
        browser = "Mozilla Firefox"
    elif "chrome/" in agent and "chromium" not in agent:
        browser = "Google Chrome"
    elif "safari/" in agent and "chrome/" not in agent:
        browser = "Safari"
    else:
        browser = "Unknown browser"

    if "windows" in agent:
        platform = "Windows"
    elif "android" in agent:
        platform = "Android"
    elif "iphone" in agent or "ipad" in agent or "ipod" in agent:
        platform = "iOS"
    elif "mac os" in agent or "macintosh" in agent:
        platform = "macOS"
    elif "linux" in agent:
        platform = "Linux"
    else:
        platform = "Unknown platform"

    return {
        "device_type": device_type,
        "device_icon": device_icon,
        "browser": browser,
        "platform": platform,
        "device_label": f"{platform} · {browser}",
    }


@app.route("/profile/devices/<int:device_id>/remove", methods=["POST"])
@login_required
def remove_profile_device(device_id):
    connection = None
    cursor = None
    current_device = device_id == session.get("login_session_id")
    try:
        connection = get_db_connection()
        cursor = connection.cursor()
        cursor.execute(
            """
            UPDATE user_sessions
            SET logged_out_at = CURRENT_TIMESTAMP
            WHERE id=%s AND user_id=%s AND logged_out_at IS NULL
            """,
            (device_id, session["user_id"]),
        )
        connection.commit()
        if cursor.rowcount == 0:
            flash("That active device was not found.", "error")
        else:
            record_audit(
                session["user_id"],
                "device_session_revoked",
                "user_session",
                device_id,
                {"revoked_by_current_device": True},
            )
            if current_device:
                session.clear()
                flash("This device has been signed out.", "success")
                return redirect(url_for("login"))
            flash("Device signed out successfully.", "success")
    except MySQLError:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Could not remove device session")
        flash("Could not remove this device. Please try again.", "error")
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()

    return redirect(url_for("profile"))


# --------------------------------------------------
# COURSE COMPLETION CALCULATIONS
# --------------------------------------------------

def get_course_completion_metrics(cursor, user_id, course_id):
    """Count lessons and passed quizzes as equal course-completion items."""
    cursor.execute("""
        SELECT
            COUNT(DISTINCT l.id) AS total_lessons,
            COUNT(DISTINCT lp.lesson_id) AS completed_lessons
        FROM course_units cu
        JOIN lessons l ON l.unit_id = cu.id
        LEFT JOIN lesson_progress lp
            ON lp.lesson_id = l.id AND lp.user_id = %s
        WHERE cu.course_id = %s
    """, (user_id, course_id))
    lesson_data = cursor.fetchone() or {}

    cursor.execute("""
        SELECT
            COUNT(q.id) AS total_quizzes,
            SUM(CASE WHEN EXISTS (
                SELECT 1 FROM quiz_attempts qa
                WHERE qa.quiz_id = q.id AND qa.user_id = %s AND qa.passed = 1
            ) THEN 1 ELSE 0 END) AS passed_quizzes
        FROM course_units cu
        JOIN quizzes q ON q.unit_id = cu.id
        WHERE cu.course_id = %s
    """, (user_id, course_id))
    quiz_data = cursor.fetchone() or {}

    cursor.execute("""
        SELECT
            COALESCE(SUM(latest.score), 0) AS quiz_score,
            COALESCE(SUM(latest.total_points), 0) AS quiz_total
        FROM (
            SELECT q.id,
                (SELECT qa.score FROM quiz_attempts qa
                 WHERE qa.quiz_id = q.id AND qa.user_id = %s
                 ORDER BY qa.submitted_at DESC, qa.id DESC LIMIT 1) AS score,
                (SELECT qa.total_points FROM quiz_attempts qa
                 WHERE qa.quiz_id = q.id AND qa.user_id = %s
                 ORDER BY qa.submitted_at DESC, qa.id DESC LIMIT 1) AS total_points
            FROM course_units cu
            JOIN quizzes q ON q.unit_id = cu.id
            WHERE cu.course_id = %s
        ) latest
    """, (user_id, user_id, course_id))
    marks = cursor.fetchone() or {}

    total_lessons = int(lesson_data.get('total_lessons') or 0)
    completed_lessons = int(lesson_data.get('completed_lessons') or 0)
    total_quizzes = int(quiz_data.get('total_quizzes') or 0)
    passed_quizzes = int(quiz_data.get('passed_quizzes') or 0)
    total_items = total_lessons + total_quizzes
    completed_items = completed_lessons + passed_quizzes
    percentage = round((completed_items / total_items) * 100, 2) if total_items else 0.0

    return {
        'total_lessons': total_lessons,
        'completed_lessons': completed_lessons,
        'total_quizzes': total_quizzes,
        'passed_quizzes': passed_quizzes,
        'total_items': total_items,
        'completed_items': completed_items,
        'percentage': percentage,
        'quiz_score': float(marks.get('quiz_score') or 0),
        'quiz_total': float(marks.get('quiz_total') or 0),
        'all_quizzes_passed': passed_quizzes == total_quizzes,
    }


# --------------------------------------------------
# COURSE PAGE
# STUDENTS AND ADMINS CAN ACCESS
# --------------------------------------------------

@app.route("/course/<course_slug>")
@role_required("student", "admin")
def course_detail(course_slug):
    """
    Load a course curriculum using batched queries.

    The previous implementation queried lessons, materials, quizzes,
    questions and options inside nested loops. This version loads each
    related table in one query per course, avoiding the N+1 query problem.
    """
    connection = None
    cursor = None

    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        # 1. Confirm course access first.
        if session.get("role") == "admin":
            cursor.execute(
                "SELECT * FROM courses WHERE slug = %s",
                (course_slug,)
            )
        else:
            cursor.execute(
                """
                SELECT c.*
                FROM courses c
                JOIN enrollments e ON e.course_id = c.id
                WHERE c.slug = %s
                  AND c.status = 'published'
                  AND e.user_id = %s
                  AND e.status = 'active'
                """,
                (course_slug, session["user_id"])
            )

        course = cursor.fetchone()

        if not course:
            return render_template("access_denied.html"), 404

        # 2. Load all units for this course.
        cursor.execute(
            """
            SELECT id, title, description, sort_order
            FROM course_units
            WHERE course_id = %s
            ORDER BY sort_order, id
            """,
            (course["id"],)
        )
        units = cursor.fetchall()

        unit_ids = [unit["id"] for unit in units]

        # Attach empty child lists so courses with empty sections still render.
        lessons_by_unit = {unit_id: [] for unit_id in unit_ids}
        quizzes_by_unit = {unit_id: [] for unit_id in unit_ids}

        # 3. Load all lessons in one query, not one query per unit.
        lesson_ids = []
        if unit_ids:
            placeholders = ", ".join(["%s"] * len(unit_ids))
            cursor.execute(
                f"""
                SELECT id, unit_id, title, content, video_url, sort_order
                FROM lessons
                WHERE unit_id IN ({placeholders})
                ORDER BY unit_id, sort_order, id
                """,
                tuple(unit_ids)
            )
            lessons = cursor.fetchall()
            for lesson in lessons:
                lesson["materials"] = []
                lessons_by_unit[lesson["unit_id"]].append(lesson)
                lesson_ids.append(lesson["id"])
        else:
            lessons = []

        # 4. Load every lesson's materials in one query.
        if lesson_ids:
            placeholders = ", ".join(["%s"] * len(lesson_ids))
            cursor.execute(
                f"""
                SELECT id, lesson_id, title, original_name,
                       file_path, file_type, file_size
                FROM lesson_materials
                WHERE lesson_id IN ({placeholders})
                ORDER BY lesson_id, sort_order, id
                """,
                tuple(lesson_ids)
            )
            materials = cursor.fetchall()

            materials_by_lesson = {lesson_id: [] for lesson_id in lesson_ids}
            for material in materials:
                materials_by_lesson[material["lesson_id"]].append(material)

            for lesson in lessons:
                lesson["materials"] = materials_by_lesson.get(lesson["id"], [])

        # 5. Load all quizzes for the course's units in one query.
        quiz_ids = []
        if unit_ids:
            placeholders = ", ".join(["%s"] * len(unit_ids))
            cursor.execute(
                f"""
                SELECT id, unit_id, title, pass_mark
                FROM quizzes
                WHERE unit_id IN ({placeholders})
                ORDER BY unit_id, id
                """,
                tuple(unit_ids)
            )
            quizzes = cursor.fetchall()
            for quiz in quizzes:
                quiz["questions"] = []
                quizzes_by_unit[quiz["unit_id"]].append(quiz)
                quiz_ids.append(quiz["id"])
        else:
            quizzes = []

        # 6. Load all quiz questions in one query.
        question_ids = []
        if quiz_ids:
            placeholders = ", ".join(["%s"] * len(quiz_ids))
            cursor.execute(
                f"""
                SELECT id, quiz_id, question_text, points
                FROM quiz_questions
                WHERE quiz_id IN ({placeholders})
                ORDER BY quiz_id, sort_order, id
                """,
                tuple(quiz_ids)
            )
            questions = cursor.fetchall()

            questions_by_quiz = {quiz_id: [] for quiz_id in quiz_ids}
            for question in questions:
                question["options"] = []
                questions_by_quiz[question["quiz_id"]].append(question)
                question_ids.append(question["id"])

            for quiz in quizzes:
                quiz["questions"] = questions_by_quiz.get(quiz["id"], [])
        else:
            questions = []

        # 7. Load all answer options in one query.
        # Do not select is_correct; the correct answers must remain server-side.
        if question_ids:
            placeholders = ", ".join(["%s"] * len(question_ids))
            cursor.execute(
                f"""
                SELECT id, question_id, option_text
                FROM quiz_options
                WHERE question_id IN ({placeholders})
                ORDER BY question_id, id
                """,
                tuple(question_ids)
            )
            options = cursor.fetchall()

            options_by_question = {question_id: [] for question_id in question_ids}
            for option in options:
                options_by_question[option["question_id"]].append(option)

            for question in questions:
                question["options"] = options_by_question.get(question["id"], [])

        # Attach lessons and quizzes to their parent units.
        for unit in units:
            unit["lessons"] = lessons_by_unit.get(unit["id"], [])
            unit["quizzes"] = quizzes_by_unit.get(unit["id"], [])

        # 8. Load this student's progress in two queries.
        completed_lesson_ids = []
        passed_quiz_ids = []

        if session.get("role") == "student":
            cursor.execute(
                """
                SELECT lp.lesson_id
                FROM lesson_progress lp
                JOIN lessons l ON l.id = lp.lesson_id
                JOIN course_units u ON u.id = l.unit_id
                WHERE lp.user_id = %s AND u.course_id = %s
                """,
                (session["user_id"], course["id"])
            )
            completed_lesson_ids = [
                row["lesson_id"] for row in cursor.fetchall()
            ]

            cursor.execute(
                """
                SELECT DISTINCT q.id AS quiz_id
                FROM quizzes q
                JOIN course_units u ON u.id = q.unit_id
                JOIN quiz_attempts qa ON qa.quiz_id = q.id
                WHERE u.course_id = %s
                  AND qa.user_id = %s
                  AND qa.passed = 1
                """,
                (course["id"], session["user_id"])
            )
            passed_quiz_ids = [
                row["quiz_id"] for row in cursor.fetchall()
            ]

        return render_template(
            "student_course.html",
            course=course,
            units=units,
            completed_lesson_ids=completed_lesson_ids,
            passed_quiz_ids=passed_quiz_ids
        )

    except MySQLError:
        app.logger.exception("Could not load course")
        flash("The course could not be loaded. Please try again.", "error")
        return redirect(url_for("student_dashboard"))

    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


# --------------------------------------------------
# COURSE COMPLETION PAGE
# --------------------------------------------------

@app.route("/course/<course_slug>/completed")
@role_required("student", "admin")
def course_completed(course_slug):
    """Show lesson + assessment completion and enforce quiz pass requirements."""
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        if session.get("role") == "admin":
            cursor.execute("SELECT id, title, slug FROM courses WHERE slug = %s", (course_slug,))
        else:
            cursor.execute("""
                SELECT c.id, c.title, c.slug
                FROM courses c
                JOIN enrollments e ON e.course_id = c.id
                WHERE c.slug = %s AND c.status = 'published'
                  AND e.user_id = %s AND e.status = 'active'
            """, (course_slug, session["user_id"]))
        course = cursor.fetchone()
        if not course:
            return render_template("access_denied.html"), 404

        if session.get("role") == "student":
            metrics = get_course_completion_metrics(cursor, session["user_id"], course["id"])
        else:
            metrics = {'total_lessons': 0, 'completed_lessons': 0, 'total_quizzes': 0,
                       'passed_quizzes': 0, 'total_items': 0, 'completed_items': 0,
                       'percentage': 0, 'quiz_score': 0, 'quiz_total': 0,
                       'all_quizzes_passed': False}

        remaining_items = max(metrics['total_items'] - metrics['completed_items'], 0)
        certificate_eligible = (
            session.get("role") == "student" and metrics['total_items'] > 0
            and metrics['percentage'] >= 85 and metrics['all_quizzes_passed']
        )
        dashboard_url = url_for("student_dashboard") if session.get("role") == "student" else url_for("admin_dashboard")
        course_url = url_for("course_detail", course_slug=course_slug)

        return render_template(
            "course_completed.html", course=course,
            dashboard_url=dashboard_url, course_url=course_url,
            total_lessons=metrics['total_lessons'], completed_lessons=metrics['completed_lessons'],
            total_quizzes=metrics['total_quizzes'], passed_quizzes=metrics['passed_quizzes'],
            total_items=metrics['total_items'], completed_items=metrics['completed_items'],
            remaining_lessons=remaining_items, progress_percent=metrics['percentage'],
            quiz_score=metrics['quiz_score'], quiz_total=metrics['quiz_total'],
            all_quizzes_passed=metrics['all_quizzes_passed'],
            certificate_eligible=certificate_eligible
        )
    except MySQLError:
        app.logger.exception("Could not load course completion page")
        flash("The completion page could not be loaded. Please try again.", "error")
        return redirect(url_for("student_dashboard"))
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


@app.route("/course/<course_slug>/certificate")
@role_required("student", "admin")
def download_course_certificate(course_slug):
    """Issue a PDF certificate containing actual course completion and quiz marks."""
    connection = None
    cursor = None
    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)
        if session.get("role") == "admin":
            cursor.execute("""
                SELECT c.id, c.title, c.slug, u.full_name, u.email
                FROM courses c JOIN users u ON u.id = %s WHERE c.slug = %s
            """, (session["user_id"], course_slug))
        else:
            cursor.execute("""
                SELECT c.id, c.title, c.slug, u.full_name, u.email
                FROM courses c JOIN enrollments e ON e.course_id = c.id
                JOIN users u ON u.id = e.user_id
                WHERE c.slug = %s AND c.status = 'published'
                  AND e.user_id = %s AND e.status = 'active'
            """, (course_slug, session["user_id"]))
        record = cursor.fetchone()
        if not record:
            return render_template("access_denied.html"), 404

        if session.get("role") == "student":
            metrics = get_course_completion_metrics(cursor, session["user_id"], record["id"])
            eligible = (metrics['total_items'] > 0 and metrics['percentage'] >= 85
                        and metrics['all_quizzes_passed'])
            if not eligible:
                flash("Pass every course quiz and reach at least 85% completion before downloading your certificate.", "error")
                return redirect(url_for("course_completed", course_slug=course_slug))
        else:
            metrics = {'percentage': 100.0, 'quiz_score': 0, 'quiz_total': 0,
                       'total_lessons': 0, 'completed_lessons': 0,
                       'total_quizzes': 0, 'passed_quizzes': 0}

        student_name = (record.get("full_name") or "Learnova Student").strip()
        course_title = (record.get("title") or "Completed Course").strip()
        user_id = session["user_id"]
        certificate_code = str(uuid.uuid4()).upper()
        cursor.execute("""
            INSERT INTO course_results
                (user_id, course_id, lessons_total, lessons_completed,
                 completion_percentage, completed_at)
            VALUES (%s, %s, %s, %s, %s, CURRENT_TIMESTAMP)
            ON DUPLICATE KEY UPDATE
                lessons_total = VALUES(lessons_total),
                lessons_completed = VALUES(lessons_completed),
                completion_percentage = VALUES(completion_percentage),
                completed_at = CURRENT_TIMESTAMP
        """, (user_id, record["id"], metrics['total_lessons'], metrics['completed_lessons'], metrics['percentage']))

        cursor.execute("""
            INSERT INTO certificates
                (user_id, course_id, certificate_code, student_name, course_title, issued_at, status)
            VALUES (%s, %s, %s, %s, %s, CURRENT_TIMESTAMP, 'valid')
            ON DUPLICATE KEY UPDATE
                student_name = VALUES(student_name), course_title = VALUES(course_title), status = 'valid'
        """, (user_id, record["id"], certificate_code, student_name, course_title))
        cursor.execute("""
            SELECT certificate_code, issued_at FROM certificates
            WHERE user_id = %s AND course_id = %s
        """, (user_id, record["id"]))
        certificate_record = cursor.fetchone()
        connection.commit()

        pdf_buffer = io.BytesIO()
        page_width, page_height = landscape(A4)
        pdf = canvas.Canvas(pdf_buffer, pagesize=(page_width, page_height))
        pdf.setFillColor(colors.HexColor("#F7FBF8")); pdf.rect(0, 0, page_width, page_height, fill=1, stroke=0)
        pdf.setStrokeColor(colors.HexColor("#20765A")); pdf.setLineWidth(5); pdf.rect(24, 24, page_width-48, page_height-48, fill=0, stroke=1)
        pdf.setStrokeColor(colors.HexColor("#B8D8C8")); pdf.setLineWidth(1.2); pdf.rect(36, 36, page_width-72, page_height-72, fill=0, stroke=1)
        center_x = page_width / 2
        # Learnova brand mark: rounded green square with a white "L",
        # placed beside the wordmark and centered as one combined logo.
        logo_size = 24
        logo_gap = 7
        wordmark = "LEARNOVA"
        wordmark_font = "Helvetica-Bold"
        wordmark_size = 16
        wordmark_width = pdfmetrics.stringWidth(wordmark, wordmark_font, wordmark_size)
        logo_group_width = logo_size + logo_gap + wordmark_width
        logo_x = center_x - (logo_group_width / 2)
        logo_y = page_height - 86

        pdf.setFillColor(colors.HexColor("#20765A"))
        pdf.roundRect(logo_x, logo_y, logo_size, logo_size, 7, fill=1, stroke=0)
        pdf.setFillColor(colors.white)
        pdf.setFont("Helvetica-Bold", 17)
        pdf.drawCentredString(logo_x + logo_size / 2, logo_y + 4, "L")

        pdf.setFillColor(colors.HexColor("#20765A"))
        pdf.setFont(wordmark_font, wordmark_size)
        pdf.drawString(logo_x + logo_size + logo_gap, page_height - 78, wordmark)
        pdf.setFillColor(colors.HexColor("#17251F")); pdf.setFont("Helvetica-Bold", 29)
        pdf.drawCentredString(center_x, page_height-128, "CERTIFICATE OF COMPLETION")
        pdf.setFillColor(colors.HexColor("#718078")); pdf.setFont("Helvetica", 12)
        pdf.drawCentredString(center_x, page_height-165, "THIS CERTIFICATE IS PROUDLY PRESENTED TO")
        pdf.setFillColor(colors.HexColor("#20765A")); pdf.setFont("Helvetica-Bold", 25)
        pdf.drawCentredString(center_x, page_height-207, student_name[:70])
        pdf.setFillColor(colors.HexColor("#4F5E56")); pdf.setFont("Helvetica", 12)
        pdf.drawCentredString(center_x, page_height-238, "for successfully completing the course")
        pdf.setFillColor(colors.HexColor("#17251F")); pdf.setFont("Helvetica-Bold", 20)
        pdf.drawCentredString(center_x, page_height-270, course_title[:85])
        pdf.setFillColor(colors.HexColor("#20765A")); pdf.setFont("Helvetica-Bold", 15)
        pdf.drawCentredString(center_x, page_height-315, f"Course completion: {metrics['percentage']:.2f}%")
        if metrics['quiz_total'] > 0:
            quiz_pct = (metrics['quiz_score'] / metrics['quiz_total']) * 100
            marks_text = f"Quiz marks: {metrics['quiz_score']:g} / {metrics['quiz_total']:g} ({quiz_pct:.2f}%)"
        else:
            marks_text = "Quiz marks: No quizzes in this course"
        pdf.setFillColor(colors.HexColor("#4F5E56")); pdf.setFont("Helvetica", 12)
        pdf.drawCentredString(center_x, page_height-340, marks_text)
        pdf.setFont("Helvetica", 10); pdf.setFillColor(colors.HexColor("#718078"))
        pdf.drawCentredString(center_x, 92, f"Certificate ID: {certificate_record['certificate_code']}")
        issued = certificate_record['issued_at']
        issued_text = issued.strftime('%d %B %Y') if hasattr(issued, 'strftime') else str(issued)
        pdf.drawCentredString(center_x, 75, f"Issued: {issued_text}  |  LEARNOVA · LEARN WITHOUT LIMITS")
        pdf.save(); pdf_buffer.seek(0)
        safe_slug = "".join(ch if ch.isalnum() or ch in "-_" else "-" for ch in course_slug)
        return send_file(pdf_buffer, mimetype="application/pdf", as_attachment=True,
                         download_name=f"Learnova_Certificate_{safe_slug}.pdf")
    except MySQLError:
        if connection and connection.is_connected(): connection.rollback()
        app.logger.exception("Could not generate course certificate")
        flash("The certificate could not be generated. Please try again.", "error")
        return redirect(url_for("course_completed", course_slug=course_slug))
    finally:
        if cursor: cursor.close()
        if connection and connection.is_connected(): connection.close()


# --------------------------------------------------
# STUDENT LEARNING PROGRESS API
# --------------------------------------------------

@app.route("/api/lessons/<int:lesson_id>/complete", methods=["POST"])
@role_required("student")
def complete_lesson(lesson_id):
    """Save completion only when the student is enrolled in the lesson's course."""
    connection = None
    cursor = None

    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        cursor.execute("""
            SELECT l.id
            FROM lessons l
            JOIN course_units u ON u.id = l.unit_id
            JOIN enrollments e ON e.course_id = u.course_id
            WHERE l.id = %s
              AND e.user_id = %s
              AND e.status = 'active'
        """, (lesson_id, session["user_id"]))

        if not cursor.fetchone():
            return {"ok": False, "error": "Lesson not found or course access denied."}, 404

        cursor.execute("""
            INSERT INTO lesson_progress (user_id, lesson_id, completed_at)
            VALUES (%s, %s, CURRENT_TIMESTAMP)
            ON DUPLICATE KEY UPDATE completed_at = CURRENT_TIMESTAMP
        """, (session["user_id"], lesson_id))
        connection.commit()

        return {"ok": True, "lesson_id": lesson_id}
    except MySQLError:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Saving lesson progress failed")
        return {"ok": False, "error": "Could not save lesson progress."}, 500
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


@app.route("/api/quizzes/<int:quiz_id>/submit", methods=["POST"])
@role_required("student")
def submit_quiz(quiz_id):
    """Calculate quiz results on the server and save the attempt in MySQL."""
    connection = None
    cursor = None

    try:
        payload = request.get_json(silent=True) or {}
        answers = payload.get("answers", {})
        if not isinstance(answers, dict):
            return {"ok": False, "error": "Invalid answers format."}, 400

        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        cursor.execute("""
            SELECT q.id, q.pass_mark
            FROM quizzes q
            JOIN course_units u ON u.id = q.unit_id
            JOIN enrollments e ON e.course_id = u.course_id
            WHERE q.id = %s
              AND e.user_id = %s
              AND e.status = 'active'
        """, (quiz_id, session["user_id"]))
        quiz = cursor.fetchone()

        if not quiz:
            return {"ok": False, "error": "Quiz not found or course access denied."}, 404

        cursor.execute("""
            SELECT id, points
            FROM quiz_questions
            WHERE quiz_id = %s
            ORDER BY sort_order, id
        """, (quiz_id,))
        questions = cursor.fetchall()

        if not questions:
            return {"ok": False, "error": "This quiz has no questions yet."}, 400

        score = 0
        total_points = 0

        for question in questions:
            question_id = question["id"]
            points = int(question["points"] or 0)
            total_points += points

            selected = answers.get(str(question_id), answers.get(question_id))
            if selected is None:
                continue

            try:
                selected_option_id = int(selected)
            except (TypeError, ValueError):
                continue

            cursor.execute("""
                SELECT is_correct
                FROM quiz_options
                WHERE id = %s AND question_id = %s
            """, (selected_option_id, question_id))
            option = cursor.fetchone()

            if option and option["is_correct"]:
                score += points

        percent = round((score / total_points) * 100, 2) if total_points > 0 else 0
        passed = percent >= float(quiz["pass_mark"] or 0)

        cursor.execute("""
            INSERT INTO quiz_attempts
                (user_id, quiz_id, score, total_points, passed, submitted_at, percentage)
            VALUES (%s, %s, %s, %s, %s, CURRENT_TIMESTAMP, %s)
        """, (session["user_id"], quiz_id, score, total_points, passed, percent))
        attempt_id = cursor.lastrowid

        # Preserve one response row for every question, including unanswered questions.
        for question in questions:
            qid = question["id"]
            selected = answers.get(str(qid), answers.get(qid))
            selected_id = None
            correct = False
            awarded = 0
            if selected is not None:
                try:
                    selected_id = int(selected)
                except (TypeError, ValueError):
                    selected_id = None
            if selected_id is not None:
                cursor.execute("SELECT is_correct FROM quiz_options WHERE id=%s AND question_id=%s", (selected_id, qid))
                selected_row = cursor.fetchone()
                if selected_row:
                    correct = bool(selected_row["is_correct"])
                    awarded = int(question["points"] or 0) if correct else 0
            cursor.execute("""
                INSERT INTO quiz_responses
                    (attempt_id, question_id, selected_option_id, is_correct, awarded_points)
                VALUES (%s, %s, %s, %s, %s)
            """, (attempt_id, qid, selected_id, correct, awarded))

        connection.commit()

        return {
            "ok": True,
            "score": score,
            "total_points": total_points,
            "percent": percent,
            "passed": bool(passed)
        }
    except MySQLError:
        if connection and connection.is_connected():
            connection.rollback()
        app.logger.exception("Quiz submission failed")
        return {"ok": False, "error": "Could not save the quiz result."}, 500
    finally:
        if cursor:
            cursor.close()
        if connection and connection.is_connected():
            connection.close()


# --------------------------------------------------
# LOGOUT
# --------------------------------------------------

@app.route("/logout")
def logout():

    close_user_login(session.get("login_session_id"), session.get("user_id"))
    if session.get("user_id"):
        record_audit(session.get("user_id"), "logout", "user", session.get("user_id"))
    session.clear()

    flash(
        "You have been signed out.",
        "success"
    )

    return redirect(url_for("login"))


# --------------------------------------------------
# RUN APPLICATION
# --------------------------------------------------

if __name__ == "__main__":

    debug_enabled = os.getenv("FLASK_DEBUG", "false").strip().lower() in {"1", "true", "yes"}
    app.run(debug=debug_enabled)
