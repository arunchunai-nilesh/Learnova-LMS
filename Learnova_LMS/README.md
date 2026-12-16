<div align="center">

# Learnova LMS

### Learn • Practice • Grow

A web-based Learning Management System built with Python Flask and MySQL.

[![Live Demo](https://img.shields.io/badge/Live%20Demo-Open%20Learnova-16a34a?style=for-the-badge)](https://learnova-lms-uhfb.onrender.com)
[![Python](https://img.shields.io/badge/Python-3.10%2B-3776AB?style=flat-square&logo=python&logoColor=white)](https://www.python.org/)
[![Flask](https://img.shields.io/badge/Flask-Web%20Framework-black?style=flat-square&logo=flask)](https://flask.palletsprojects.com/)
[![MySQL](https://img.shields.io/badge/MySQL-Database-4479A1?style=flat-square&logo=mysql&logoColor=white)](https://www.mysql.com/)

**[Visit the live Learnova website](https://learnova-lms-uhfb.onrender.com)**

</div>

---

## Project overview

Learnova is a Learning Management System (LMS) designed to bring course delivery, learning materials, quizzes, and student progress tracking into one web application. It provides role-based experiences for students and administrators.

> **Live demo note:** The application is hosted on Render's free web-service plan. It may take a little time to wake up after a period of inactivity.

## Preview

Add screenshots of the actual running application to the `docs/screenshots/` folder in this repository, then replace the filenames below if yours differ.

| Login page | Student dashboard |
|---|---|
| ![Learnova login page](docs/screenshots/login.png) | ![Learnova student dashboard](docs/screenshots/student-dashboard.png) |

| Course learning page | Admin dashboard |
|---|---|
| ![Learnova course page](docs/screenshots/course-page.png) | ![Learnova admin dashboard](docs/screenshots/admin-dashboard.png) |

*Screenshots are repository assets, not live captures. Add your own screenshots before publishing this section.*

## Features

### Student
- Register and sign in using email and password.
- Optional Google sign-in (when OAuth credentials are configured).
- Browse published courses and enroll.
- Access course units, lessons, videos, and downloadable learning materials.
- Complete quizzes and assessments.
- Track lesson completion and quiz results.
- View course progress and completion information.

### Administrator
- Access a role-protected admin area.
- Manage courses and course content.
- Organize units, lessons, learning materials, and quizzes.
- Manage users and course publishing status.
- Preview student-facing course content where supported.

### Application
- Flask server-side application with Jinja templates.
- MySQL database persistence.
- Responsive HTML, CSS, and JavaScript interface.
- Role-based access control.
- Google OAuth integration when configured.

## Technology stack

| Layer | Technologies |
|---|---|
| Backend | Python, Flask |
| Database | MySQL 8.0+ |
| Frontend | HTML, CSS, JavaScript, Jinja |
| Authentication | Flask sessions, Werkzeug password hashing, optional Google OAuth |
| Deployment | Render (web application), Railway (MySQL database) |

## Repository structure

```text
Learnova_LMS/
├── app.py
├── requirements.txt
├── .env.example
├── templates/
├── static/
│   ├── css/
│   ├── js/
│   └── uploads/
│       └── lesson_materials/
├── sql/
│   └── Learnova_Master_Database_Setup.sql
└── scripts/
    └── check_database.py
```

The exact repository may contain additional supporting files and templates.

## Run locally

### 1. Requirements

Install:

- Python 3.10 or newer
- MySQL Server 8.0 or newer
- MySQL Workbench (recommended)
- Visual Studio Code (recommended)

### 2. Set up the database

1. Start MySQL Server.
2. Open MySQL Workbench and connect to your local MySQL instance.
3. Open `sql/Learnova_Master_Database_Setup.sql`.
4. Review the script and back up any existing database before running it.
5. Execute the setup script and wait for its verification queries to finish.

The supplied master SQL is intended for a fresh/clean Learnova database. It is not a general migration script for every older schema.

### 3. Create your private environment file

In the same directory as `app.py`:

1. Copy `.env.example`.
2. Rename the copy to `.env`.
3. Fill in your own local MySQL and optional Google OAuth settings.

Example:

```env
FLASK_SECRET_KEY=replace-with-a-long-random-secret
FLASK_DEBUG=false

MYSQL_HOST=127.0.0.1
MYSQL_PORT=3306
MYSQL_USER=your_mysql_username
MYSQL_PASSWORD=your_mysql_password
MYSQL_DATABASE=learnova_db

GOOGLE_CLIENT_ID=
GOOGLE_CLIENT_SECRET=
```

Generate a random Flask secret key:

```powershell
py -c "import secrets; print(secrets.token_hex(32))"
```

Put the generated value in `FLASK_SECRET_KEY`.

**Never commit `.env` or share its contents.** Commit `.env.example` with placeholders only.

### 4. Install dependencies

Open a terminal in the folder containing `app.py` and run:

```powershell
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install --upgrade pip
py -m pip install -r requirements.txt
```

If PowerShell blocks virtual-environment activation, use Command Prompt or run the Python commands with the environment's Python executable.

### 5. Check the database

```powershell
py scripts/check_database.py
```

The check should report that the MySQL connection and schema are available. If it fails, verify that MySQL is running, the database exists, the SQL setup completed, and your `.env` values are correct.

### 6. Configure Google sign-in (optional)

1. Open Google Cloud Console.
2. Create or select a project.
3. Configure the OAuth consent screen.
4. Create an OAuth Client ID for a Web application.
5. Add this local authorized redirect URI:

   `http://127.0.0.1:5000/auth/google/callback`

6. Put the Client ID and Client Secret in your private `.env`.
7. Restart the Flask application.

For the deployed site, configure the deployed callback URI in Google Cloud and add the OAuth credentials as private environment variables in the hosting dashboard. Do not put credentials in this README, source code, or GitHub.

### 7. Create an administrator account

1. Register an account through Learnova's normal registration page.
2. In MySQL Workbench, promote the intended account using its verified email:

```sql
USE learnova_db;

UPDATE users
SET role = 'admin'
WHERE email = 'your-admin-email@example.com';
```

Public registration creates student accounts. Administrator promotion is a trusted database operation. Verify the email and query result before making this change.

### 8. Start Learnova

From the directory containing `app.py`:

```powershell
py app.py
```

Open:

`http://127.0.0.1:5000`

Stop the development server with `Ctrl + C`.

## Deployment

The public demo is hosted at:

**https://learnova-lms-uhfb.onrender.com**

The current deployment uses Render for the Flask web service and Railway for MySQL. Production secrets must be configured in the hosting provider's environment-variable settings.

The Render free service may spin down after inactivity, so the first request after a quiet period can be slower. The live demo is provided for demonstration and may not have uninterrupted availability.

## Course learning resources

The supplied Unit 5 PDF resources are stored under:

`static/uploads/lesson_materials/`

Keep this folder in the project so that the relative file paths stored in the database can resolve. Additional learning materials uploaded through the admin interface are stored in the same area by the application.

## Security and privacy

- Keep `.env` private and out of Git.
- Use `.env.example` only for placeholder variable names.
- Never commit database passwords, Flask secret keys, Google OAuth secrets, or other credentials.
- Do not expose administrator credentials in screenshots or documentation.
- Verify an account's email before promoting it to administrator.
- Back up the database before running setup scripts against an existing database.

## Troubleshooting

| Issue | What to check |
|---|---|
| MySQL access denied | Check the MySQL username, password, host, and port in `.env`. |
| Unknown database | Confirm that `learnova_db` exists and the setup script completed. |
| Table does not exist | Check the master SQL execution and run `py scripts/check_database.py`. |
| Google sign-in fails | Check OAuth credentials and ensure the redirect URI exactly matches the configured callback. |
| PDF or material does not open | Confirm the resource exists under `static/uploads/lesson_materials/` and its database path is correct. |
| Port 5000 is already in use | Stop the other Flask process or use a free local port. |
| First live visit is slow | The free hosting service may be waking from inactivity. |

## Project status

Learnova is deployed as a live demonstration. Features and availability may change as the project is maintained.

---

<div align="center">

**Learnova LMS** · Built with Python Flask and MySQL

[Open Live Demo](https://learnova-lms-uhfb.onrender.com)

</div>
