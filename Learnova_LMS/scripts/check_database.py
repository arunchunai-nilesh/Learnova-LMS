"""Check Learnova's MySQL connection and required application schema."""
import os
import sys

import mysql.connector
from dotenv import load_dotenv

load_dotenv()

db_name = os.getenv("MYSQL_DATABASE", "learnova_db")
config = {
    "host": os.getenv("MYSQL_HOST", "127.0.0.1"),
    "port": int(os.getenv("MYSQL_PORT", "3306")),
    "user": os.getenv("MYSQL_USER", "root"),
    "password": os.getenv("MYSQL_PASSWORD", ""),
    "database": db_name,
    "connection_timeout": 8,
}

REQUIRED_COLUMNS = {
    "users": {"id", "full_name", "email", "password_hash", "google_sub", "role", "is_active"},
    "courses": {"id", "title", "slug", "status", "created_by", "banner_theme"},
    "course_units": {"id", "course_id", "title", "sort_order"},
    "lessons": {"id", "unit_id", "title", "content", "video_url"},
    "lesson_materials": {"id", "lesson_id", "original_name", "file_path", "file_type"},
    "quizzes": {"id", "unit_id", "title", "pass_mark"},
    "quiz_questions": {"id", "quiz_id", "question_text", "points"},
    "quiz_options": {"id", "question_id", "option_text", "is_correct"},
    "enrollments": {"id", "user_id", "course_id", "status"},
    "lesson_progress": {"id", "user_id", "lesson_id", "completed_at"},
    "quiz_attempts": {"id", "user_id", "quiz_id", "score", "total_points", "passed", "percentage"},
    "quiz_responses": {"id", "attempt_id", "question_id", "selected_option_id", "is_correct", "awarded_points"},
    "user_sessions": {"id", "user_id", "login_method", "logged_in_at", "logged_out_at", "last_seen_at"},
    "course_results": {"id", "user_id", "course_id", "completion_percentage", "completed_at"},
    "certificates": {"id", "user_id", "course_id", "certificate_code", "status"},
    "audit_logs": {"id", "user_id", "action", "entity_type", "entity_id", "details"},
}

def main():
    connection = None
    cursor = None
    try:
        connection = mysql.connector.connect(**config)
        cursor = connection.cursor()
        cursor.execute(
            """SELECT TABLE_NAME, COLUMN_NAME
               FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = %s""",
            (db_name,),
        )
        actual = {}
        for table, column in cursor.fetchall():
            actual.setdefault(table.lower(), set()).add(column.lower())

        missing_tables = sorted(set(REQUIRED_COLUMNS) - set(actual))
        missing_columns = {
            table: sorted(columns - actual.get(table, set()))
            for table, columns in REQUIRED_COLUMNS.items()
            if columns - actual.get(table, set())
        }

        print(f"MySQL connection: OK ({db_name})")
        if missing_tables:
            print("Missing tables:", ", ".join(missing_tables))
        if missing_columns:
            print("Missing columns:")
            for table, columns in missing_columns.items():
                print(f"  {table}: {', '.join(columns)}")

        if missing_tables or missing_columns:
            print("Schema check: FAILED — run sql/Learnova_Master_Database_Setup.sql on a fresh database.")
            return 1

        print(f"Schema check: OK ({len(REQUIRED_COLUMNS)} required tables)")
        return 0
    except mysql.connector.Error as exc:
        # The exception may include host/user information, but never logs the password.
        print("MySQL connection: FAILED")
        print(f"Reason: {exc}")
        print("Check that MySQL Server is running and your private .env values are correct.")
        return 2
    finally:
        if cursor is not None:
            cursor.close()
        if connection is not None and connection.is_connected():
            connection.close()

if __name__ == "__main__":
    sys.exit(main())
