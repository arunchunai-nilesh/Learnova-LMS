# Learnova LMS — Setup Guide

Learnova is a Python Flask + MySQL Learning Management System. This repository contains the redesigned web interface, Flask backend, database setup script and the supplied Unit 5 PDF learning resources.

## 1. What you need

Install these before starting:

- Python 3.10 or newer
- MySQL Server 8.0 or newer
- MySQL Workbench (recommended for running the SQL file)
- Visual Studio Code (recommended)
- Google Chrome or another modern browser

## 2. Create the Learnova database

1. Start MySQL Server.
2. Open MySQL Workbench and connect to your local MySQL instance.
3. Open `sql/Learnova_Master_Database_Setup.sql`.
4. Execute the entire script.
5. Wait for the final verification queries to finish.

The master SQL creates the tables used by the Flask application and seeds the supplied course catalogue and learning content. It does not create an admin account or set a password.

**Important:** This is the consolidated fresh-install setup. Back up any existing `learnova_db` before running it against a database that already contains data. It is designed for a new/clean installation and uses `CREATE TABLE IF NOT EXISTS`; it is not a general migration tool for every older schema.

## 3. Create your private environment file

1. In the same folder as `app.py`, copy `.env.example`.
2. Rename the copy to `.env`.
3. Open `.env` and fill in your own MySQL settings.

Example shape:

```env
FLASK_SECRET_KEY=put-a-long-random-value-here
FLASK_DEBUG=false
MYSQL_HOST=127.0.0.1
MYSQL_PORT=3306
MYSQL_USER=your_mysql_username
MYSQL_PASSWORD=your_mysql_password
MYSQL_DATABASE=learnova_db
GOOGLE_CLIENT_ID=
GOOGLE_CLIENT_SECRET=
```

Generate a random Flask key with:

```powershell
py -c "import secrets; print(secrets.token_hex(32))"
```

Copy the generated value into `FLASK_SECRET_KEY`.

**Never upload `.env` to GitHub or send it to another person.** The repository includes only `.env.example`, which has placeholders.

## 4. Install Python packages

Open the project folder in VS Code. Open Terminal → New Terminal and run:

```powershell
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install --upgrade pip
py -m pip install -r requirements.txt
```

If PowerShell blocks virtual-environment activation, use Command Prompt or run the Python commands without activating the environment.

## 5. Check the MySQL connection and schema

After creating `.env` and installing packages, run:

```powershell
py scripts/check_database.py
```

A successful check reports:

- MySQL connection: OK
- Schema check: OK

If it fails, confirm MySQL Server is running, the database exists, the SQL setup completed, and the values in your private `.env` are correct.

## 6. Configure Google sign-in (optional)

Email/password login can be used without Google OAuth. To enable Google sign-in:

1. Create or select a project in Google Cloud Console.
2. Configure its OAuth consent screen.
3. Create an OAuth Client ID for a Web application.
4. Add this local redirect URI:

   `http://127.0.0.1:5000/auth/google/callback`

5. Put your own client ID and client secret in `.env`.
6. Restart Flask.

Do not put real Google credentials in the SQL file, source code or GitHub repository.

## 7. Create an administrator account

1. Start Learnova and register an account using the normal registration page.
2. In MySQL Workbench, run the following after replacing the email with the intended administrator's email:

```sql
USE learnova_db;
UPDATE users
SET role = 'admin'
WHERE email = 'your-admin-email@example.com';
```

The public registration form creates student accounts. Admin promotion is a trusted database operation.

## 8. Run the website

From the folder containing `app.py`, run:

```powershell
py app.py
```

Open:

`http://127.0.0.1:5000`

Stop the server with `Ctrl + C` in the terminal.

## 9. Course PDF resources

The 37 Unit 5 PDFs referenced by the master SQL are included under:

`static/uploads/lesson_materials/`

Keep this folder in place. The database stores relative paths to these files.

Other uploaded lesson materials are stored in the same directory when an administrator uploads them through the application.

## 10. GitHub privacy checklist

Before pushing the project:

- Keep `.env` private and local.
- Commit `.env.example`, not `.env`.
- Do not paste MySQL passwords or Google OAuth secrets into source files.
- Keep the repository private if the project is intended only for supervisor review.
- Review `git status` before `git push`.

## Database integration notes

The Flask application reads the following environment variables from `.env`:

- `MYSQL_HOST`
- `MYSQL_PORT`
- `MYSQL_USER`
- `MYSQL_PASSWORD`
- `MYSQL_DATABASE`

Its SQL statements use the tables created by `sql/Learnova_Master_Database_Setup.sql`. The helper `scripts/check_database.py` verifies a live MySQL connection and checks the required tables and key columns before you start the app.

## Current supplied course status totals

The supplied catalogue SQL defines 37 courses with these initial statuses:

- 18 published
- 17 coming soon
- 2 draft

This reflects the SQL seed files supplied for this handover. It is different from a previously discussed 27 published / 7 draft / 5 coming soon split, which totals 39 courses rather than 37.

## Troubleshooting

**MySQL access denied:** check the username and password in `.env`; do not put these values in GitHub.

**Unknown database:** execute the master SQL in MySQL Workbench.

**Table doesn't exist:** ensure the whole master SQL script completed without errors; then run `py scripts/check_database.py`.

**Google sign-in unavailable:** add your own OAuth values and confirm the redirect URI.

**Certificate PDF import error:** install dependencies again with `py -m pip install -r requirements.txt`; ReportLab is included in the requirements.

**Port already in use:** stop the other Flask process or free port 5000 before starting Learnova again.

## What is included

- Flask backend: `app.py`
- Jinja/HTML pages: `templates/`
- CSS: `static/css/`
- JavaScript: `static/js/`
- MySQL master setup: `sql/Learnova_Master_Database_Setup.sql`
- Unit 5 PDFs: `static/uploads/lesson_materials/`
- Dependencies: `requirements.txt`
- Safe environment template: `.env.example`
- MySQL check utility: `scripts/check_database.py`
