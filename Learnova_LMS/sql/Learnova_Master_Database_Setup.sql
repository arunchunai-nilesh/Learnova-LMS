
-- MASTER SETUP NOTES
-- Run in MySQL Workbench on a NEW Learnova database.
-- Requires MySQL 8.0+.
-- Script compiles:
--   * base schema and all feature-support tables from the submitted SQL,
--   * two starter courses (Python + Web Development),
--   * the non-destructive 21-course catalogue,
--   * the additional 14 coming-soon courses,
--   * Unit 5 content for all 37 courses, mapped by slug rather than fixed IDs.
--
-- The submitted scripts produce these course status totals before any manual changes:
--   18 published, 17 coming_soon, 2 draft.
-- This follows the supplied SQL exactly; it differs from the earlier 27/7/5 target.
--
-- Extract the separate PDF resource ZIP into the Flask project root to make the
-- 37 Unit-5 study guides available at static/uploads/lesson_materials/.
--
-- Excluded:
--   * read-only SELECT/report queries (replaced by compact verification below),
--   * duplicate quiz-option repair script (catalogue inserts already create options),
--   * older destructive catalogue version that deletes four courses,
--   * hard-coded admin promotion and demo enrollment for fixed user IDs,
--   * device last_seen_at ALTER statement (column/index are created in schema).
--
-- BACK UP any non-empty database before running this.


-- ============================================================
-- LEARNOVA MASTER DATABASE SETUP
-- Target: MySQL 8.0+
-- Fresh install: schema + 37 course records + supplied course content.
--
-- SAFETY:
-- * Does not DROP tables or delete course/user records.
-- * Does not create users or promote an admin account.
-- * Does not contain passwords, OAuth credentials or API secrets.
-- * Back up an existing database before using this against it.
-- ============================================================

CREATE DATABASE IF NOT EXISTS learnova_db
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE learnova_db;
SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 1;

-- 1. USERS
CREATE TABLE IF NOT EXISTS users (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    full_name VARCHAR(120) NOT NULL,
    email VARCHAR(190) NOT NULL,
    password_hash VARCHAR(255) NULL,
    google_sub VARCHAR(255) NULL,
    role ENUM('student','instructor','admin') NOT NULL DEFAULT 'student',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_users_email (email),
    UNIQUE KEY uq_users_google_sub (google_sub)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 2. COURSE STRUCTURE
CREATE TABLE IF NOT EXISTS courses (
    id INT NOT NULL AUTO_INCREMENT,
    title VARCHAR(200) NOT NULL,
    slug VARCHAR(220) NOT NULL,
    description TEXT NULL,
    category VARCHAR(100) NULL,
    level VARCHAR(50) NOT NULL DEFAULT 'Beginner',
    thumbnail_url TEXT NULL,
    banner_theme VARCHAR(20) NOT NULL DEFAULT 'green',
    status ENUM('draft','published','coming_soon') NOT NULL DEFAULT 'draft',
    created_by BIGINT UNSIGNED NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_courses_slug (slug),
    KEY idx_courses_status (status),
    KEY idx_courses_category (category),
    CONSTRAINT fk_courses_creator FOREIGN KEY (created_by)
        REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS course_units (
    id INT NOT NULL AUTO_INCREMENT,
    course_id INT NOT NULL,
    title VARCHAR(200) NOT NULL,
    description TEXT NULL,
    sort_order INT NOT NULL DEFAULT 0,
    PRIMARY KEY (id),
    KEY idx_course_units_course (course_id),
    CONSTRAINT fk_course_units_course FOREIGN KEY (course_id)
        REFERENCES courses(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS lessons (
    id INT NOT NULL AUTO_INCREMENT,
    unit_id INT NOT NULL,
    title VARCHAR(200) NOT NULL,
    content LONGTEXT NULL,
    video_url TEXT NULL,
    sort_order INT NOT NULL DEFAULT 0,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_lessons_unit (unit_id),
    CONSTRAINT fk_lessons_unit FOREIGN KEY (unit_id)
        REFERENCES course_units(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS lesson_materials (
    id INT NOT NULL AUTO_INCREMENT,
    lesson_id INT NOT NULL,
    title VARCHAR(200) NOT NULL,
    original_name VARCHAR(255) NOT NULL,
    file_path VARCHAR(500) NOT NULL,
    file_type ENUM('document','image','video') NOT NULL DEFAULT 'document',
    file_size BIGINT UNSIGNED NOT NULL DEFAULT 0,
    sort_order INT NOT NULL DEFAULT 0,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_lesson_materials_lesson (lesson_id),
    CONSTRAINT fk_lesson_materials_lesson FOREIGN KEY (lesson_id)
        REFERENCES lessons(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS quizzes (
    id INT NOT NULL AUTO_INCREMENT,
    unit_id INT NOT NULL,
    title VARCHAR(200) NOT NULL,
    pass_mark INT NOT NULL DEFAULT 50,
    PRIMARY KEY (id),
    KEY idx_quizzes_unit (unit_id),
    CONSTRAINT fk_quizzes_unit FOREIGN KEY (unit_id)
        REFERENCES course_units(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS quiz_questions (
    id INT NOT NULL AUTO_INCREMENT,
    quiz_id INT NOT NULL,
    question_text TEXT NOT NULL,
    points INT NOT NULL DEFAULT 1,
    sort_order INT NOT NULL DEFAULT 0,
    PRIMARY KEY (id),
    KEY idx_quiz_questions_quiz (quiz_id),
    CONSTRAINT fk_quiz_questions_quiz FOREIGN KEY (quiz_id)
        REFERENCES quizzes(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS quiz_options (
    id INT NOT NULL AUTO_INCREMENT,
    question_id INT NOT NULL,
    option_text TEXT NOT NULL,
    is_correct BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (id),
    KEY idx_quiz_options_question (question_id),
    CONSTRAINT fk_quiz_options_question FOREIGN KEY (question_id)
        REFERENCES quiz_questions(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 3. ENROLMENTS, PROGRESS AND QUIZ RESULTS
CREATE TABLE IF NOT EXISTS enrollments (
    id INT NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    course_id INT NOT NULL,
    enrolled_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status ENUM('active','completed') NOT NULL DEFAULT 'active',
    PRIMARY KEY (id),
    UNIQUE KEY uq_enrollment_user_course (user_id,course_id),
    KEY idx_enrollments_course (course_id),
    CONSTRAINT fk_enrollments_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_enrollments_course FOREIGN KEY (course_id)
        REFERENCES courses(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS lesson_progress (
    id INT NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    lesson_id INT NOT NULL,
    completed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_lesson_progress_user_lesson (user_id,lesson_id),
    KEY idx_lesson_progress_lesson (lesson_id),
    CONSTRAINT fk_lesson_progress_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_lesson_progress_lesson FOREIGN KEY (lesson_id)
        REFERENCES lessons(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS quiz_attempts (
    id INT NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    quiz_id INT NOT NULL,
    score INT NOT NULL DEFAULT 0,
    total_points INT NOT NULL DEFAULT 0,
    passed BOOLEAN NOT NULL DEFAULT FALSE,
    percentage DECIMAL(5,2) NULL,
    submitted_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_quiz_attempts_user (user_id),
    KEY idx_quiz_attempts_quiz (quiz_id),
    CONSTRAINT fk_quiz_attempts_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_quiz_attempts_quiz FOREIGN KEY (quiz_id)
        REFERENCES quizzes(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS quiz_responses (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    attempt_id INT NOT NULL,
    question_id INT NOT NULL,
    selected_option_id INT NULL,
    is_correct TINYINT(1) NOT NULL DEFAULT 0,
    awarded_points INT NOT NULL DEFAULT 0,
    answered_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_attempt_question (attempt_id,question_id),
    KEY idx_response_question (question_id),
    CONSTRAINT fk_response_attempt FOREIGN KEY (attempt_id)
        REFERENCES quiz_attempts(id) ON DELETE CASCADE,
    CONSTRAINT fk_response_question FOREIGN KEY (question_id)
        REFERENCES quiz_questions(id) ON DELETE CASCADE,
    CONSTRAINT fk_response_option FOREIGN KEY (selected_option_id)
        REFERENCES quiz_options(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 4. CERTIFICATES, COURSE SNAPSHOTS, AUDIT AND USER ACTIVITY
CREATE TABLE IF NOT EXISTS certificates (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    course_id INT NOT NULL,
    certificate_code CHAR(36) NOT NULL,
    student_name VARCHAR(120) NOT NULL,
    course_title VARCHAR(200) NOT NULL,
    issued_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status ENUM('valid','revoked') NOT NULL DEFAULT 'valid',
    PRIMARY KEY (id),
    UNIQUE KEY uq_certificate_user_course (user_id,course_id),
    UNIQUE KEY uq_certificate_code (certificate_code),
    CONSTRAINT fk_certificate_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_certificate_course FOREIGN KEY (course_id)
        REFERENCES courses(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS course_results (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    course_id INT NOT NULL,
    lessons_total INT NOT NULL DEFAULT 0,
    lessons_completed INT NOT NULL DEFAULT 0,
    completion_percentage DECIMAL(5,2) NOT NULL DEFAULT 0,
    completed_at TIMESTAMP NULL,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_course_result_user_course (user_id,course_id),
    CONSTRAINT fk_course_result_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_course_result_course FOREIGN KEY (course_id)
        REFERENCES courses(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS audit_logs (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NULL,
    action VARCHAR(100) NOT NULL,
    entity_type VARCHAR(80) NULL,
    entity_id BIGINT NULL,
    details JSON NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_audit_user_date (user_id,created_at),
    KEY idx_audit_action_date (action,created_at),
    CONSTRAINT fk_audit_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS user_sessions (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    login_method ENUM('password','google') NOT NULL,
    logged_in_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    logged_out_at TIMESTAMP NULL,
    last_seen_at TIMESTAMP NULL DEFAULT NULL,
    ip_address VARCHAR(45) NULL,
    user_agent VARCHAR(500) NULL,
    PRIMARY KEY (id),
    KEY idx_sessions_user_date (user_id,logged_in_at),
    KEY idx_user_sessions_user_last_seen (user_id,last_seen_at),
    CONSTRAINT fk_session_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS notifications (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    title VARCHAR(200) NOT NULL,
    message TEXT NOT NULL,
    is_read TINYINT(1) NOT NULL DEFAULT 0,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_notifications_user_date (user_id,created_at),
    CONSTRAINT fk_notification_user FOREIGN KEY (user_id)
        REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS course_resources (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    course_id INT NOT NULL,
    lesson_id INT NULL,
    title VARCHAR(200) NOT NULL,
    resource_type ENUM('pdf','document','link','other') NOT NULL DEFAULT 'link',
    resource_url TEXT NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_resource_course (course_id),
    CONSTRAINT fk_resource_course FOREIGN KEY (course_id)
        REFERENCES courses(id) ON DELETE CASCADE,
    CONSTRAINT fk_resource_lesson FOREIGN KEY (lesson_id)
        REFERENCES lessons(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS instructor_assignments (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    instructor_id BIGINT UNSIGNED NOT NULL,
    course_id INT NOT NULL,
    assigned_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_instructor_course (instructor_id,course_id),
    CONSTRAINT fk_assignment_instructor FOREIGN KEY (instructor_id)
        REFERENCES users(id) ON DELETE CASCADE,
    CONSTRAINT fk_assignment_course FOREIGN KEY (course_id)
        REFERENCES courses(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Public registration remains student-only.
-- Do NOT automatically promote a fixed user ID.
-- After the intended administrator has registered, promote by verified email:
-- UPDATE users SET role='admin' WHERE email='your-admin-email@example.com';

-- 5. TWO STARTER COURSES AND THEIR SAMPLE UNITS/QUIZZES

INSERT INTO courses
(title, slug, description, category, level, status, created_by)
VALUES (
    'Python for Everybody',
    'python-for-everybody',
    'Learn Python programming from the beginning.',
    'Development',
    'Beginner',
    'published',
    NULL
)
ON DUPLICATE KEY UPDATE
    title = VALUES(title),
    status = 'published';

SET @python_course_id = (
    SELECT id
    FROM courses
    WHERE slug = 'python-for-everybody'
    LIMIT 1
);


-- ==========================================
-- 4. UNIT 1: GETTING STARTED
-- ==========================================

INSERT INTO course_units
(course_id, title, description, sort_order)
SELECT @python_course_id,
       'Getting Started',
       'Introduction to Python and installation.',
       1
WHERE NOT EXISTS (
    SELECT 1 FROM course_units
    WHERE course_id = @python_course_id
    AND title = 'Getting Started'
);

SET @unit1 = (
    SELECT id FROM course_units
    WHERE course_id = @python_course_id
    AND title = 'Getting Started'
    LIMIT 1
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @unit1,
       'Welcome to the course',
       'Welcome to Python for Everybody! Learn the foundations of Python programming and begin your coding journey.',
       'https://www.youtube.com/watch?v=kqtD5dpn9C8',
       1
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @unit1
    AND title = 'Welcome to the course'
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @unit1,
       'Install Python',
       'Install Python on your computer. Open VS Code and try your first Python program: print("Hello, Learnova!").',
       'https://www.youtube.com/watch?v=kqtD5dpn9C8',
       2
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @unit1
    AND title = 'Install Python'
);


-- ==========================================
-- 5. UNIT 2: PYTHON BASICS
-- ==========================================

INSERT INTO course_units
(course_id, title, description, sort_order)
SELECT @python_course_id,
       'Python Basics',
       'Learn variables, data types, conditions and loops.',
       2
WHERE NOT EXISTS (
    SELECT 1 FROM course_units
    WHERE course_id = @python_course_id
    AND title = 'Python Basics'
);

SET @unit2 = (
    SELECT id FROM course_units
    WHERE course_id = @python_course_id
    AND title = 'Python Basics'
    LIMIT 1
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @unit2,
       'Variables and data types',
       'Variables store values. Python supports strings, integers, floats and Boolean values. Example: learner_name = "Learner".',
       'https://www.youtube.com/watch?v=kqtD5dpn9C8',
       1
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @unit2
    AND title = 'Variables and data types'
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @unit2,
       'Conditions and loops',
       'Learn if, elif and else statements. Use for and while loops to repeat instructions in Python.',
       'https://www.youtube.com/watch?v=kqtD5dpn9C8',
       2
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @unit2
    AND title = 'Conditions and loops'
);


-- ==========================================
-- 6. UNIT 3: ASSESSMENT
-- ==========================================

INSERT INTO course_units
(course_id, title, description, sort_order)
SELECT @python_course_id,
       'Assessment',
       'Test your Python knowledge.',
       3
WHERE NOT EXISTS (
    SELECT 1 FROM course_units
    WHERE course_id = @python_course_id
    AND title = 'Assessment'
);

SET @unit3 = (
    SELECT id FROM course_units
    WHERE course_id = @python_course_id
    AND title = 'Assessment'
    LIMIT 1
);

INSERT INTO quizzes (unit_id, title, pass_mark)
SELECT @unit3, 'Unit 1 quiz', 60
WHERE NOT EXISTS (
    SELECT 1 FROM quizzes
    WHERE unit_id = @unit3
    AND title = 'Unit 1 quiz'
);

SET @quiz_id = (
    SELECT id FROM quizzes
    WHERE unit_id = @unit3
    AND title = 'Unit 1 quiz'
    LIMIT 1
);


-- QUESTION 1

INSERT INTO quiz_questions
(quiz_id, question_text, points, sort_order)
SELECT @quiz_id, 'What is Python?', 1, 1
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_questions
    WHERE quiz_id = @quiz_id
    AND question_text = 'What is Python?'
);

SET @q1 = (
    SELECT id FROM quiz_questions
    WHERE quiz_id = @quiz_id
    AND question_text = 'What is Python?'
    LIMIT 1
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q1, 'A programming language', TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q1
    AND option_text = 'A programming language'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q1, 'A web browser', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q1
    AND option_text = 'A web browser'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q1, 'A database', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q1
    AND option_text = 'A database'
);


-- QUESTION 2

INSERT INTO quiz_questions
(quiz_id, question_text, points, sort_order)
SELECT @quiz_id,
       'Which symbol starts a single-line Python comment?',
       1, 2
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_questions
    WHERE quiz_id = @quiz_id
    AND question_text = 'Which symbol starts a single-line Python comment?'
);

SET @q2 = (
    SELECT id FROM quiz_questions
    WHERE quiz_id = @quiz_id
    AND question_text = 'Which symbol starts a single-line Python comment?'
    LIMIT 1
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q2, '//', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q2 AND option_text = '//'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q2, '#', TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q2 AND option_text = '#'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q2, '<!-- -->', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q2 AND option_text = '<!-- -->'
);


-- QUESTION 3

INSERT INTO quiz_questions
(quiz_id, question_text, points, sort_order)
SELECT @quiz_id,
       'Which function displays output in Python?',
       1, 3
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_questions
    WHERE quiz_id = @quiz_id
    AND question_text = 'Which function displays output in Python?'
);

SET @q3 = (
    SELECT id FROM quiz_questions
    WHERE quiz_id = @quiz_id
    AND question_text = 'Which function displays output in Python?'
    LIMIT 1
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q3, 'show()', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q3 AND option_text = 'show()'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q3, 'echo()', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q3 AND option_text = 'echo()'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @q3, 'print()', TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @q3 AND option_text = 'print()'
);


INSERT INTO courses
(title, slug, description, category, level, status, created_by)
VALUES
(
    'Web Development Basics',
    'web-development-basics',
    'Learn HTML, CSS and web development fundamentals.',
    'Development',
    'Beginner',
    'published',
    NULL
)
ON DUPLICATE KEY UPDATE
title = VALUES(title),
description = VALUES(description),
status = 'published';

SET @web_course = (
    SELECT id FROM courses
    WHERE slug = 'web-development-basics'
    LIMIT 1
);

-- TOPIC 1

INSERT INTO course_units
(course_id, title, description, sort_order)
SELECT @web_course, 'Introduction to Web Development',
       'Understand how websites work.', 1
WHERE NOT EXISTS (
    SELECT 1 FROM course_units
    WHERE course_id = @web_course
    AND title = 'Introduction to Web Development'
);

SET @web_unit1 = (
    SELECT id FROM course_units
    WHERE course_id = @web_course
    AND title = 'Introduction to Web Development'
    LIMIT 1
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @web_unit1, 'What is Web Development?',
       'Learn about frontend and backend development.',
       'https://www.youtube.com/watch?v=Q33KBiDriJY', 1
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @web_unit1
    AND title = 'What is Web Development?'
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @web_unit1, 'How Websites Work',
       'Learn how browsers and servers communicate.',
       'https://www.youtube.com/watch?v=Q33KBiDriJY', 2
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @web_unit1
    AND title = 'How Websites Work'
);

-- TOPIC 2

INSERT INTO course_units
(course_id, title, description, sort_order)
SELECT @web_course, 'HTML and CSS',
       'Learn webpage structure and styling.', 2
WHERE NOT EXISTS (
    SELECT 1 FROM course_units
    WHERE course_id = @web_course
    AND title = 'HTML and CSS'
);

SET @web_unit2 = (
    SELECT id FROM course_units
    WHERE course_id = @web_course
    AND title = 'HTML and CSS'
    LIMIT 1
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @web_unit2, 'Introduction to HTML',
       'HTML creates the structure of a webpage.',
       'https://www.youtube.com/watch?v=HcOc7P5BMi4', 1
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @web_unit2
    AND title = 'Introduction to HTML'
);

INSERT INTO lessons
(unit_id, title, content, video_url, sort_order)
SELECT @web_unit2, 'Introduction to CSS',
       'CSS controls colors, layouts and webpage design.',
       'https://www.youtube.com/watch?v=ESnrn1kAD4E', 2
WHERE NOT EXISTS (
    SELECT 1 FROM lessons
    WHERE unit_id = @web_unit2
    AND title = 'Introduction to CSS'
);

-- TOPIC 3: ASSESSMENT

INSERT INTO course_units
(course_id, title, description, sort_order)
SELECT @web_course, 'Assessment',
       'Test your HTML and CSS knowledge.', 3
WHERE NOT EXISTS (
    SELECT 1 FROM course_units
    WHERE course_id = @web_course
    AND title = 'Assessment'
);

SET @web_unit3 = (
    SELECT id FROM course_units
    WHERE course_id = @web_course
    AND title = 'Assessment'
    LIMIT 1
);

INSERT INTO quizzes (unit_id, title, pass_mark)
SELECT @web_unit3, 'Web Development Quiz', 60
WHERE NOT EXISTS (
    SELECT 1 FROM quizzes
    WHERE unit_id = @web_unit3
    AND title = 'Web Development Quiz'
);

SET @web_quiz = (
    SELECT id FROM quizzes
    WHERE unit_id = @web_unit3
    AND title = 'Web Development Quiz'
    LIMIT 1
);

-- QUESTION 1

INSERT INTO quiz_questions
(quiz_id, question_text, points, sort_order)
SELECT @web_quiz, 'What does HTML stand for?', 1, 1
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_questions
    WHERE quiz_id = @web_quiz
    AND question_text = 'What does HTML stand for?'
);

SET @web_q1 = (
    SELECT id FROM quiz_questions
    WHERE quiz_id = @web_quiz
    AND question_text = 'What does HTML stand for?'
    LIMIT 1
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q1, 'HyperText Markup Language', TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q1
    AND option_text = 'HyperText Markup Language'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q1, 'HighText Machine Language', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q1
    AND option_text = 'HighText Machine Language'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q1, 'Hyper Tool Multi Language', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q1
    AND option_text = 'Hyper Tool Multi Language'
);

-- QUESTION 2

INSERT INTO quiz_questions
(quiz_id, question_text, points, sort_order)
SELECT @web_quiz, 'Which language styles a webpage?', 1, 2
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_questions
    WHERE quiz_id = @web_quiz
    AND question_text = 'Which language styles a webpage?'
);

SET @web_q2 = (
    SELECT id FROM quiz_questions
    WHERE quiz_id = @web_quiz
    AND question_text = 'Which language styles a webpage?'
    LIMIT 1
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q2, 'Python', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q2 AND option_text = 'Python'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q2, 'CSS', TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q2 AND option_text = 'CSS'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q2, 'SQL', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q2 AND option_text = 'SQL'
);

-- QUESTION 3

INSERT INTO quiz_questions
(quiz_id, question_text, points, sort_order)
SELECT @web_quiz, 'Which HTML element creates a hyperlink?', 1, 3
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_questions
    WHERE quiz_id = @web_quiz
    AND question_text = 'Which HTML element creates a hyperlink?'
);

SET @web_q3 = (
    SELECT id FROM quiz_questions
    WHERE quiz_id = @web_quiz
    AND question_text = 'Which HTML element creates a hyperlink?'
    LIMIT 1
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q3, '<a>', TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q3 AND option_text = '<a>'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q3, '<p>', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q3 AND option_text = '<p>'
);

INSERT INTO quiz_options (question_id, option_text, is_correct)
SELECT @web_q3, '<h1>', FALSE
WHERE NOT EXISTS (
    SELECT 1 FROM quiz_options
    WHERE question_id = @web_q3 AND option_text = '<h1>'
);

-- ==========================================
-- 9. VERIFY DUMMY COURSE
-- ==========================================

SELECT id, title, slug, status, created_by
FROM courses
WHERE slug = 'web-development-basics';

SELECT u.title AS topic,
       l.title AS lesson,
       l.video_url
FROM course_units u
LEFT JOIN lessons l ON l.unit_id = u.id
WHERE u.course_id = @web_course
ORDER BY u.sort_order, l.sort_order;

SELECT q.title AS quiz,
       qq.question_text,
       qo.option_text,
       qo.is_correct
FROM quizzes q
JOIN quiz_questions qq ON qq.quiz_id = q.id
JOIN quiz_options qo ON qo.question_id = qq.id
WHERE q.unit_id = @web_unit3
ORDER BY qq.sort_order, qo.id;

-- 6. ADD THE NON-DESTRUCTIVE 21-COURSE CATALOGUE

DROP TEMPORARY TABLE IF EXISTS tmp_learnova_courses;
CREATE TEMPORARY TABLE tmp_learnova_courses (
  title VARCHAR(200) NOT NULL,
  slug VARCHAR(220) NOT NULL,
  category VARCHAR(100) NOT NULL,
  level VARCHAR(50) NOT NULL,
  description TEXT NOT NULL,
  banner_theme VARCHAR(20) NOT NULL,
  status ENUM('draft','published','coming_soon') NOT NULL,
  PRIMARY KEY (slug)
) ENGINE=InnoDB;

INSERT INTO tmp_learnova_courses
(title, slug, category, level, description, banner_theme, status)
VALUES

('Java Programming', 'java-programming', 'Programming', 'Intermediate', 'Master Java syntax, object-oriented programming, collections and practical application building.', 'blue', 'published'),
('Data Structures & Algorithms', 'data-structures-algorithms', 'Programming', 'Advanced', 'Build problem-solving skills with arrays, linked lists, trees, graphs, sorting and algorithm analysis.', 'purple', 'published'),
('C Programming Fundamentals', 'c-programming-fundamentals', 'Programming', 'Beginner', 'Learn structured programming, variables, control flow, functions, arrays and pointers in C.', 'teal', 'published'),
('JavaScript for Interactive Web', 'javascript-interactive-web', 'Web Development', 'Intermediate', 'Create responsive and interactive browser experiences with modern JavaScript.', 'orange', 'published'),
('React Frontend Development', 'react-frontend-development', 'Web Development', 'Advanced', 'Build component-driven interfaces with React, hooks, routing and reusable UI patterns.', 'blue', 'published'),
('SQL & Database Design', 'sql-database-design', 'Database', 'Beginner', 'Design relational databases and query data using joins, grouping, constraints and normalization.', 'green', 'published'),
('Python for Data Analysis', 'python-data-analysis', 'Data Science', 'Intermediate', 'Explore datasets, clean information and communicate insights with Python workflows.', 'teal', 'published'),
('Machine Learning Foundations', 'machine-learning-foundations', 'AI & Data Science', 'Advanced', 'Understand supervised learning, model evaluation, feature engineering and responsible ML practice.', 'purple', 'published'),
('Generative AI Essentials', 'generative-ai-essentials', 'Artificial Intelligence', 'Beginner', 'Understand generative AI, prompting, model limitations and practical responsible-use workflows.', 'rose', 'published'),
('Cybersecurity Fundamentals', 'cybersecurity-fundamentals', 'Cybersecurity', 'Beginner', 'Learn security principles, threat awareness, safe authentication and defensive best practices.', 'blue', 'published'),
('Cloud Computing with AWS', 'cloud-computing-aws', 'Cloud Computing', 'Intermediate', 'Explore cloud concepts, compute, storage, networking, identity and deployment fundamentals.', 'orange', 'published'),
('UI/UX Design Studio', 'ui-ux-design-studio', 'Design', 'Beginner', 'Practice user research, information architecture, wireframes, prototyping and usability testing.', 'rose', 'published'),
('Graphic Design with Canva', 'graphic-design-canva', 'Design', 'Beginner', 'Create polished visual content using layout, typography, colour and reusable design systems.', 'purple', 'published'),
('Digital Marketing Strategy', 'digital-marketing-strategy', 'Marketing', 'Intermediate', 'Plan campaigns across content, search, social media, analytics and audience journeys.', 'orange', 'published'),
('Business Analytics with Excel', 'business-analytics-excel', 'Business', 'Beginner', 'Use spreadsheets, formulas, pivot tables and charts to turn business data into decisions.', 'green', 'published'),
('Mathematics for Computing', 'mathematics-for-computing', 'Mathematics', 'Intermediate', 'Strengthen logic, discrete mathematics, probability and quantitative reasoning for computing.', 'teal', 'published'),
('Mobile App Development', 'mobile-app-development', 'Mobile Development', 'Intermediate', 'A new path covering mobile interface design, app architecture and device features.', 'purple', 'coming_soon'),
('Blockchain & Web3', 'blockchain-web3', 'Emerging Technology', 'Advanced', 'An upcoming exploration of distributed ledgers, smart contracts and decentralized applications.', 'blue', 'coming_soon'),
('Game Development', 'game-development', 'Game Development', 'Beginner', 'An upcoming creative path covering game loops, level design, assets and interactive mechanics.', 'rose', 'coming_soon'),
('Advanced DevOps Engineering', 'advanced-devops-engineering', 'DevOps', 'Advanced', 'Draft learning path covering CI/CD, infrastructure automation, containers and observability.', 'teal', 'draft'),
('Ethical Hacking Lab', 'ethical-hacking-lab', 'Cybersecurity', 'Advanced', 'Draft learning path covering authorized security testing, lab safety and defensive reporting.', 'orange', 'draft');

-- Add or refresh the 21 new course records. Existing courses with other slugs
-- (including the current Web Development and Python courses) are not modified.
INSERT INTO courses
(title, slug, description, category, level, status, banner_theme, created_by)
SELECT t.title, t.slug, t.description, t.category, t.level, t.status, t.banner_theme,
       (SELECT id FROM users WHERE role='admin' ORDER BY id LIMIT 1)
FROM tmp_learnova_courses t
ON DUPLICATE KEY UPDATE
  title=VALUES(title),
  description=VALUES(description),
  category=VALUES(category),
  level=VALUES(level),
  status=VALUES(status),
  banner_theme=VALUES(banner_theme);

-- Published courses receive a complete 3-unit curriculum:
-- Core Concepts (2 lessons), Guided Practice (2 lessons), Assessment (1 quiz).
DROP TEMPORARY TABLE IF EXISTS tmp_learnova_units;
CREATE TEMPORARY TABLE tmp_learnova_units (
  unit_title VARCHAR(200) NOT NULL,
  unit_description TEXT NOT NULL,
  sort_order INT NOT NULL,
  PRIMARY KEY (unit_title)
) ENGINE=InnoDB;

INSERT INTO tmp_learnova_units VALUES
('Core Concepts','Understand the foundations and essential terminology.',1),
('Guided Practice','Apply the ideas through practical exercises and a mini project.',2),
('Assessment','Check your understanding with a short knowledge quiz.',3);

INSERT INTO course_units (course_id,title,description,sort_order)
SELECT c.id,u.unit_title,u.unit_description,u.sort_order
FROM courses c
JOIN tmp_learnova_courses t ON t.slug=c.slug
CROSS JOIN tmp_learnova_units u
WHERE t.status='published'
  AND NOT EXISTS (
    SELECT 1 FROM course_units old
    WHERE old.course_id=c.id AND old.title=u.unit_title
  );

-- Each published course gets four practical lessons.
DROP TEMPORARY TABLE IF EXISTS tmp_learnova_lesson_seed;
CREATE TEMPORARY TABLE tmp_learnova_lesson_seed (
  unit_title VARCHAR(200) NOT NULL,
  lesson_suffix VARCHAR(100) NOT NULL,
  content_template TEXT NOT NULL,
  sort_order INT NOT NULL,
  PRIMARY KEY (unit_title, lesson_suffix)
) ENGINE=InnoDB;

INSERT INTO tmp_learnova_lesson_seed VALUES
('Core Concepts','Getting started',
 'Welcome to this course. Begin by understanding the purpose of the subject, the key vocabulary and the tools you will use. Read the course overview, note unfamiliar terms and write down one practical goal for this learning path.',1),
('Core Concepts','Essential principles',
 'Study the main principles behind this subject. Focus on how the concepts connect, when each technique is useful and what common mistakes to avoid. Summarize the most important ideas in your own words before moving on.',2),
('Guided Practice','Guided exercise',
 'Work through a small example related to this course. Break the task into clear steps, try each step yourself and compare the result with the expected outcome. Keep a short record of what worked and what you would improve.',1),
('Guided Practice','Mini project',
 'Apply what you have learned in a small independent project. Define a simple objective, create a first version, test it and refine the result. Save your work and write a brief reflection describing the skills you practiced.',2);

INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT u.id, CONCAT(c.title, ': ', s.lesson_suffix),
       CONCAT('Course: ',c.title,'. ',c.description,' ',s.content_template),
       NULL,s.sort_order
FROM courses c
JOIN tmp_learnova_courses t ON t.slug=c.slug AND t.status='published'
JOIN course_units u ON u.course_id=c.id
JOIN tmp_learnova_lesson_seed s ON s.unit_title=u.title
WHERE NOT EXISTS (
  SELECT 1 FROM lessons old
  WHERE old.unit_id=u.id AND old.title=CONCAT(c.title, ': ', s.lesson_suffix)
);

-- One quiz per published course, with three questions and three choices each.
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT u.id, CONCAT(c.title,' Knowledge Check'), 60
FROM courses c
JOIN tmp_learnova_courses t ON t.slug=c.slug AND t.status='published'
JOIN course_units u ON u.course_id=c.id AND u.title='Assessment'
WHERE NOT EXISTS (
  SELECT 1 FROM quizzes q
  WHERE q.unit_id=u.id AND q.title=CONCAT(c.title,' Knowledge Check')
);

DROP TEMPORARY TABLE IF EXISTS tmp_learnova_questions;
CREATE TEMPORARY TABLE tmp_learnova_questions (
  slug VARCHAR(220) NOT NULL,
  question_text TEXT NOT NULL,
  correct_answer VARCHAR(255) NOT NULL,
  wrong_answer_1 VARCHAR(255) NOT NULL,
  wrong_answer_2 VARCHAR(255) NOT NULL,
  sort_order INT NOT NULL,
  PRIMARY KEY (slug,sort_order)
) ENGINE=InnoDB;

INSERT INTO tmp_learnova_questions VALUES

('java-programming', 'What is the best first step when starting Java Programming?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('java-programming', 'Which habit best improves practical work in Java Programming?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('java-programming', 'What should a learner do after completing a task in Java Programming?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('data-structures-algorithms', 'What is the best first step when starting Data Structures & Algorithms?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('data-structures-algorithms', 'Which habit best improves practical work in Data Structures & Algorithms?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('data-structures-algorithms', 'What should a learner do after completing a task in Data Structures & Algorithms?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('c-programming-fundamentals', 'What is the best first step when starting C Programming Fundamentals?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('c-programming-fundamentals', 'Which habit best improves practical work in C Programming Fundamentals?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('c-programming-fundamentals', 'What should a learner do after completing a task in C Programming Fundamentals?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('javascript-interactive-web', 'What is the best first step when starting JavaScript for Interactive Web?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('javascript-interactive-web', 'Which habit best improves practical work in JavaScript for Interactive Web?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('javascript-interactive-web', 'What should a learner do after completing a task in JavaScript for Interactive Web?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('react-frontend-development', 'What is the best first step when starting React Frontend Development?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('react-frontend-development', 'Which habit best improves practical work in React Frontend Development?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('react-frontend-development', 'What should a learner do after completing a task in React Frontend Development?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('sql-database-design', 'What is the best first step when starting SQL & Database Design?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('sql-database-design', 'Which habit best improves practical work in SQL & Database Design?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('sql-database-design', 'What should a learner do after completing a task in SQL & Database Design?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('python-data-analysis', 'What is the best first step when starting Python for Data Analysis?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('python-data-analysis', 'Which habit best improves practical work in Python for Data Analysis?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('python-data-analysis', 'What should a learner do after completing a task in Python for Data Analysis?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('machine-learning-foundations', 'What is the best first step when starting Machine Learning Foundations?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('machine-learning-foundations', 'Which habit best improves practical work in Machine Learning Foundations?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('machine-learning-foundations', 'What should a learner do after completing a task in Machine Learning Foundations?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('generative-ai-essentials', 'What is the best first step when starting Generative AI Essentials?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('generative-ai-essentials', 'Which habit best improves practical work in Generative AI Essentials?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('generative-ai-essentials', 'What should a learner do after completing a task in Generative AI Essentials?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('cybersecurity-fundamentals', 'What is the best first step when starting Cybersecurity Fundamentals?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('cybersecurity-fundamentals', 'Which habit best improves practical work in Cybersecurity Fundamentals?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('cybersecurity-fundamentals', 'What should a learner do after completing a task in Cybersecurity Fundamentals?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('cloud-computing-aws', 'What is the best first step when starting Cloud Computing with AWS?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('cloud-computing-aws', 'Which habit best improves practical work in Cloud Computing with AWS?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('cloud-computing-aws', 'What should a learner do after completing a task in Cloud Computing with AWS?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('ui-ux-design-studio', 'What is the best first step when starting UI/UX Design Studio?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('ui-ux-design-studio', 'Which habit best improves practical work in UI/UX Design Studio?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('ui-ux-design-studio', 'What should a learner do after completing a task in UI/UX Design Studio?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('graphic-design-canva', 'What is the best first step when starting Graphic Design with Canva?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('graphic-design-canva', 'Which habit best improves practical work in Graphic Design with Canva?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('graphic-design-canva', 'What should a learner do after completing a task in Graphic Design with Canva?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('digital-marketing-strategy', 'What is the best first step when starting Digital Marketing Strategy?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('digital-marketing-strategy', 'Which habit best improves practical work in Digital Marketing Strategy?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('digital-marketing-strategy', 'What should a learner do after completing a task in Digital Marketing Strategy?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('business-analytics-excel', 'What is the best first step when starting Business Analytics with Excel?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('business-analytics-excel', 'Which habit best improves practical work in Business Analytics with Excel?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('business-analytics-excel', 'What should a learner do after completing a task in Business Analytics with Excel?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3),
('mathematics-for-computing', 'What is the best first step when starting Mathematics for Computing?', 'Understand the goal and core concepts', 'Skip planning and guess every step', 'Avoid checking the result', 1),
('mathematics-for-computing', 'Which habit best improves practical work in Mathematics for Computing?', 'Practice, test and review your work', 'Copy results without understanding', 'Never revise an unsuccessful attempt', 2),
('mathematics-for-computing', 'What should a learner do after completing a task in Mathematics for Computing?', 'Evaluate the outcome and document lessons', 'Delete the work immediately', 'Ignore errors and feedback', 3);

INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT q.id,s.question_text,1,s.sort_order
FROM tmp_learnova_questions s
JOIN courses c ON c.slug=s.slug
JOIN course_units u ON u.course_id=c.id AND u.title='Assessment'
JOIN quizzes q ON q.unit_id=u.id AND q.title=CONCAT(c.title,' Knowledge Check')
WHERE NOT EXISTS (
  SELECT 1 FROM quiz_questions old
  WHERE old.quiz_id=q.id AND old.question_text=s.question_text
);

DROP TEMPORARY TABLE IF EXISTS tmp_learnova_options;
CREATE TEMPORARY TABLE tmp_learnova_options (
  question_text VARCHAR(500) NOT NULL,
  option_text VARCHAR(255) NOT NULL,
  is_correct BOOLEAN NOT NULL,
  PRIMARY KEY (question_text(180), option_text)
) ENGINE=InnoDB;

INSERT INTO tmp_learnova_options
SELECT question_text,correct_answer,TRUE FROM tmp_learnova_questions
UNION ALL
SELECT question_text,wrong_answer_1,FALSE FROM tmp_learnova_questions
UNION ALL
SELECT question_text,wrong_answer_2,FALSE FROM tmp_learnova_questions;

INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT qq.id,o.option_text,o.is_correct
FROM quiz_questions qq
JOIN tmp_learnova_options o ON o.question_text=qq.question_text
WHERE NOT EXISTS (
  SELECT 1 FROM quiz_options old
  WHERE old.question_id=qq.id AND old.option_text=o.option_text
);

-- Coming Soon courses are visible in Explore but have no enrollment button.
-- Give each a small outline so admins can continue building the curriculum.
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT c.id,'Course Preview','Early outline for an upcoming learning path.',1
FROM courses c JOIN tmp_learnova_courses t ON t.slug=c.slug
WHERE t.status='coming_soon'
  AND NOT EXISTS (SELECT 1 FROM course_units u WHERE u.course_id=c.id);

INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT u.id,CONCAT(c.title,' — introduction'),
       CONCAT('This course is coming soon. Planned focus: ',c.description,
              ' The complete lessons and assessment will be added before launch.'),
       NULL,1
FROM courses c JOIN tmp_learnova_courses t ON t.slug=c.slug AND t.status='coming_soon'
JOIN course_units u ON u.course_id=c.id
WHERE NOT EXISTS (SELECT 1 FROM lessons l WHERE l.unit_id=u.id);

-- Draft courses remain private to students. Their partial outlines are editable
-- from Admin > Courses > Manage content.
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT c.id,'Draft Outline','Partially prepared outline — content still in progress.',1
FROM courses c JOIN tmp_learnova_courses t ON t.slug=c.slug
WHERE t.status='draft'
  AND NOT EXISTS (SELECT 1 FROM course_units u WHERE u.course_id=c.id);

INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT u.id,CONCAT(c.title,' — planning notes'),
       CONCAT('Draft content: ',c.description,
              ' This lesson is intentionally incomplete and should be expanded by an administrator before publication.'),
       NULL,1
FROM courses c JOIN tmp_learnova_courses t ON t.slug=c.slug AND t.status='draft'
JOIN course_units u ON u.course_id=c.id
WHERE NOT EXISTS (SELECT 1 FROM lessons l WHERE l.unit_id=u.id);

DROP TEMPORARY TABLE IF EXISTS tmp_learnova_options;
DROP TEMPORARY TABLE IF EXISTS tmp_learnova_questions;
DROP TEMPORARY TABLE IF EXISTS tmp_learnova_lesson_seed;
DROP TEMPORARY TABLE IF EXISTS tmp_learnova_units;
DROP TEMPORARY TABLE IF EXISTS tmp_learnova_courses;

-- Final catalogue verification: should show 23 rows if the two existing
-- courses were already present and the four requested old courses were removed.
SELECT id,title,slug,category,level,status
FROM courses
ORDER BY FIELD(status,'published','coming_soon','draft'),category,title;

SELECT status,COUNT(*) AS total
FROM courses
GROUP BY status
ORDER BY status;

-- 7. ADD 14 ADDITIONAL COMING-SOON COURSES


-- Additional catalogue entries: 14 coming-soon courses.
INSERT INTO courses
    (title, slug, category, level, description, banner_theme, status, created_by)
SELECT seed.title, seed.slug, seed.category, seed.level, seed.description,
       seed.banner_theme, 'coming_soon',
       (SELECT id FROM users WHERE role='admin' ORDER BY id LIMIT 1)
FROM (
    SELECT 'Business Communication Essentials' AS title, 'business-communication-essentials' AS slug, 'Business' AS category, 'Beginner' AS level, 'Build clear workplace communication skills through professional writing, presentations, meetings and collaboration.' AS description, 'green' AS banner_theme
    UNION ALL SELECT 'Entrepreneurship and Startup Basics', 'entrepreneurship-startup-basics', 'Business', 'Intermediate', 'Explore customer problems, business models, validation, startup planning and early-stage operations.', 'orange'
    UNION ALL SELECT 'Augmented and Virtual Reality', 'augmented-virtual-reality', 'Emerging Technology', 'Beginner', 'Discover immersive technologies, spatial experiences, practical use cases and the foundations of AR and VR.', 'purple'
    UNION ALL SELECT 'Internet of Things Foundations', 'internet-of-things-foundations', 'Emerging Technology', 'Intermediate', 'Understand connected devices, sensors, communication protocols, edge computing and IoT applications.', 'teal'
    UNION ALL SELECT 'Unity Game Development', 'unity-game-development', 'Game Development', 'Beginner', 'Learn the Unity editor, scenes, game objects, basic scripting, physics and simple playable prototypes.', 'blue'
    UNION ALL SELECT '2D Game Design with Godot', '2d-game-design-godot', 'Game Development', 'Beginner', 'Create 2D game concepts using scenes, nodes, signals, animation and beginner-friendly game mechanics.', 'rose'
    UNION ALL SELECT 'Search Engine Optimization', 'search-engine-optimization', 'Marketing', 'Beginner', 'Learn keyword research, on-page optimization, technical SEO basics, content planning and performance measurement.', 'green'
    UNION ALL SELECT 'Social Media Marketing', 'social-media-marketing', 'Marketing', 'Intermediate', 'Plan social campaigns, create platform-aware content, understand audiences and measure engagement responsibly.', 'orange'
    UNION ALL SELECT 'Statistics for Data Literacy', 'statistics-for-data-literacy', 'Mathematics', 'Beginner', 'Build confidence with descriptive statistics, probability, distributions, sampling and interpreting data.', 'teal'
    UNION ALL SELECT 'Discrete Mathematics for Computing', 'discrete-mathematics-computing', 'Mathematics', 'Intermediate', 'Study logic, sets, relations, functions, combinatorics and graph concepts used in computer science.', 'purple'
    UNION ALL SELECT 'Android App Development Basics', 'android-app-development-basics', 'Mobile Development', 'Beginner', 'Explore Android app structure, layouts, navigation, app lifecycle and the foundations of mobile development.', 'blue'
    UNION ALL SELECT 'Cross-Platform Apps with Flutter', 'cross-platform-apps-flutter', 'Mobile Development', 'Intermediate', 'Learn Flutter widgets, layouts, navigation, state basics and the structure of cross-platform applications.', 'rose'
    UNION ALL SELECT 'Docker and Container Fundamentals', 'docker-container-fundamentals', 'DevOps', 'Beginner', 'Understand containers, images, Dockerfiles, volumes, networks and repeatable development environments.', 'teal'
    UNION ALL SELECT 'CI/CD Pipeline Foundations', 'cicd-pipeline-foundations', 'DevOps', 'Intermediate', 'Explore automated builds, testing, deployment pipelines, release practices and continuous delivery concepts.', 'orange'
) AS seed
ON DUPLICATE KEY UPDATE
    title=VALUES(title),
    description=VALUES(description),
    category=VALUES(category),
    level=VALUES(level),
    banner_theme=VALUES(banner_theme),
    status='coming_soon';

-- 8. SEED UNIT 5 CONTENT FOR ALL 37 COURSES, USING COURSE SLUGS

-- Learnova Unit 5 seed for the 37 course IDs supplied by the user.
-- Idempotent by unit/lesson/quiz/question/option title; no existing content is deleted.
START TRANSACTION;
SET @course_slug := 'ethical-hacking-lab';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Build a Safe Web-Application Security Assessment. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a Safe Web-Application Security Assessment' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Build a Safe Web-Application Security Assessment','Plan an authorized assessment, define scope, map an application''s attack surface, validate common weaknesses in a controlled lab, and report findings with evidence and remediation. Emphasize written permission, test accounts, non-destructive checks, and responsible disclosure.\n\nKey concepts: authorization;scope;asset inventory;threat modeling;input validation;access control;logging;remediation.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a Safe Web-Application Security Assessment' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_31_ethical-hacking-lab.pdf','uploads/lesson_materials/unit5_31_ethical-hacking-lab.pdf','document',2814,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_31_ethical-hacking-lab.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What must be established before testing?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What must be established before testing?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What must be established before testing?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Written authorization and scope',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Written authorization and scope');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A list of unrelated targets',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A list of unrelated targets');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A public announcement',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A public announcement');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A production attack',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A production attack');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which practice keeps an assessment within agreed boundaries?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which practice keeps an assessment within agreed boundaries?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which practice keeps an assessment within agreed boundaries?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Rules of engagement',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Rules of engagement');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unlimited access',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unlimited access');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'No documentation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='No documentation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unapproved scanning',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unapproved scanning');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the purpose of evidence in a security report?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is the purpose of evidence in a security report?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the purpose of evidence in a security report?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To support reproducible findings',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To support reproducible findings');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To expose private data',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To expose private data');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To replace authorization',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To replace authorization');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To guarantee no risk',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To guarantee no risk');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which action is safest when a weakness is found?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which action is safest when a weakness is found?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which action is safest when a weakness is found?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Stop unsafe testing, preserve minimal evidence, and notify the owner',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Stop unsafe testing, preserve minimal evidence, and notify the owner');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Exploit further',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Exploit further');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Publish credentials',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Publish credentials');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delete logs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delete logs');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a remediation recommendation include?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should a remediation recommendation include?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a remediation recommendation include?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Affected component, impact, and practical corrective steps',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Affected component, impact, and practical corrective steps');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only a severity label',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only a severity label');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Personal opinions',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Personal opinions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An unrelated tool list',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An unrelated tool list');
SET @course_slug := 'advanced-devops-engineering';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Release Engineering and Deployment Strategies. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Release Engineering and Deployment Strategies' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Release Engineering and Deployment Strategies','Design a reliable release pipeline using build validation, artifact versioning, staged deployments, health checks, rollback planning, and post-release monitoring. Compare blue-green and canary releases and explain when each reduces risk.\n\nKey concepts: CI/CD;immutable artifacts;blue-green;canary;health checks;rollback;observability.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Release Engineering and Deployment Strategies' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_23_advanced-devops-engineering.pdf','uploads/lesson_materials/unit5_23_advanced-devops-engineering.pdf','document',2729,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_23_advanced-devops-engineering.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why should build artifacts be immutable?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why should build artifacts be immutable?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why should build artifacts be immutable?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To deploy the exact tested build',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To deploy the exact tested build');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To edit binaries in production',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To edit binaries in production');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To avoid versioning',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To avoid versioning');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To hide dependencies',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To hide dependencies');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a canary release?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a canary release?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a canary release?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A gradual rollout to a subset of users',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A gradual rollout to a subset of users');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A full database restore',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A full database restore');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A code freeze',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A code freeze');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A manual compile',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A manual compile');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should happen when health checks fail?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should happen when health checks fail?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should happen when health checks fail?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Pause or roll back according to the release plan',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Pause or roll back according to the release plan');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore alerts',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore alerts');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase traffic',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase traffic');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delete monitoring',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delete monitoring');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why separate build and deploy stages?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why separate build and deploy stages?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why separate build and deploy stages?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To promote the same artifact through environments',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To promote the same artifact through environments');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To rebuild differently each time',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To rebuild differently each time');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To skip tests',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To skip tests');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To remove audit history',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To remove audit history');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which metric helps detect release regressions?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which metric helps detect release regressions?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which metric helps detect release regressions?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Error rate and latency',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Error rate and latency');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Wallpaper color',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Wallpaper color');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Keyboard layout',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Keyboard layout');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Repository star count',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Repository star count');
SET @course_slug := 'machine-learning-foundations';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Model Evaluation, Bias and Responsible Deployment. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Model Evaluation, Bias and Responsible Deployment' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Model Evaluation, Bias and Responsible Deployment','Evaluate a trained model with suitable validation data and metrics. Examine overfitting, class imbalance, data leakage, subgroup performance, explainability, and monitoring after deployment.\n\nKey concepts: train-test split;cross-validation;precision;recall;F1;data leakage;fairness;drift.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Model Evaluation, Bias and Responsible Deployment' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_37_machine-learning-foundations.pdf','uploads/lesson_materials/unit5_37_machine-learning-foundations.pdf','document',2712,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_37_machine-learning-foundations.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the purpose of a test set?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is the purpose of a test set?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the purpose of a test set?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Estimate performance on unseen data',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Estimate performance on unseen data');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Tune on the test set',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Tune on the test set');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store training labels in outputs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store training labels in outputs');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase model size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase model size');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is recall especially important?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When is recall especially important?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is recall especially important?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When missing positive cases is costly',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When missing positive cases is costly');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When false positives are the only concern',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When false positives are the only concern');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When labels are unavailable',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When labels are unavailable');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Always regardless of task',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Always regardless of task');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is data leakage?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is data leakage?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is data leakage?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Information unavailable at prediction time entering training',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Information unavailable at prediction time entering training');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A model with few parameters',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A model with few parameters');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A balanced dataset',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A balanced dataset');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A validation report',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A validation report');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why inspect subgroup performance?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why inspect subgroup performance?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why inspect subgroup performance?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To identify unequal errors across groups',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To identify unequal errors across groups');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To increase file size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To increase file size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To avoid documenting metrics',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To avoid documenting metrics');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To remove all features',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To remove all features');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What can data drift indicate?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What can data drift indicate?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What can data drift indicate?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The input distribution or relationship with outcomes may have changed',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The input distribution or relationship with outcomes may have changed');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The keyboard is disconnected',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The keyboard is disconnected');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The model is automatically perfect',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The model is automatically perfect');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The dataset is encrypted',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The dataset is encrypted');
SET @course_slug := 'generative-ai-essentials';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Prompt Design, Grounding and AI Output Evaluation. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Prompt Design, Grounding and AI Output Evaluation' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Prompt Design, Grounding and AI Output Evaluation','Create clear prompts with task, context, constraints, examples, and output format. Learn to ground answers in supplied sources, check factual claims, protect sensitive information, and review generated content before use.\n\nKey concepts: prompt structure;context;constraints;few-shot examples;grounding;hallucination;evaluation;privacy.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Prompt Design, Grounding and AI Output Evaluation' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_33_generative-ai-essentials.pdf','uploads/lesson_materials/unit5_33_generative-ai-essentials.pdf','document',2722,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_33_generative-ai-essentials.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which prompt element clarifies the expected result?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which prompt element clarifies the expected result?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which prompt element clarifies the expected result?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Output format',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Output format');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Random punctuation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Random punctuation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unrelated biography',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unrelated biography');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hidden password',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hidden password');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does grounding mean?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does grounding mean?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does grounding mean?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Base an answer on supplied reliable sources',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Base an answer on supplied reliable sources');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ask the model to guess',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ask the model to guess');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove all context',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove all context');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Treat every output as verified',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Treat every output as verified');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How should an uncertain generated claim be handled?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'How should an uncertain generated claim be handled?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How should an uncertain generated claim be handled?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Verify it against reliable evidence',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Verify it against reliable evidence');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Repeat it as fact',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Repeat it as fact');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Invent a citation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Invent a citation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore uncertainty',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore uncertainty');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why avoid entering confidential data into unapproved tools?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why avoid entering confidential data into unapproved tools?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why avoid entering confidential data into unapproved tools?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To reduce privacy and data exposure risks',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To reduce privacy and data exposure risks');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To improve screen brightness',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To improve screen brightness');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To guarantee correctness',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To guarantee correctness');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To train every model',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To train every model');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a useful evaluation step?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a useful evaluation step?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a useful evaluation step?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Check accuracy, relevance, and policy compliance',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Check accuracy, relevance, and policy compliance');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Count the prompt words only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Count the prompt words only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Assume fluency means truth',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Assume fluency means truth');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Skip review',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Skip review');
SET @course_slug := 'business-analytics-excel';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Build a Decision-Ready Excel Dashboard. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a Decision-Ready Excel Dashboard' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Build a Decision-Ready Excel Dashboard','Prepare clean tables, use structured references, summarize data with PivotTables, choose suitable charts, add filters, and communicate a decision with clearly defined metrics and caveats.\n\nKey concepts: data cleaning;structured tables;PivotTables;SUMIFS;XLOOKUP;charts;slicers;KPI.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a Decision-Ready Excel Dashboard' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_25_business-analytics-with-excel.pdf','uploads/lesson_materials/unit5_25_business-analytics-with-excel.pdf','document',2713,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_25_business-analytics-with-excel.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why convert a range into an Excel Table?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why convert a range into an Excel Table?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why convert a range into an Excel Table?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Expand formulas and references consistently',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Expand formulas and references consistently');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Lock every cell',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Lock every cell');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delete headers',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delete headers');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Convert numbers to images',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Convert numbers to images');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a PivotTable help do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a PivotTable help do?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a PivotTable help do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Summarize and reorganize data',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Summarize and reorganize data');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Encrypt a workbook',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Encrypt a workbook');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Write macros automatically',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Write macros automatically');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Repair hardware',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Repair hardware');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is SUMIFS useful?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When is SUMIFS useful?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is SUMIFS useful?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Sum values that meet multiple criteria',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Sum values that meet multiple criteria');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Sort alphabetically only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Sort alphabetically only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a password',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a password');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Draw a shape',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Draw a shape');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a slicer used for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a slicer used for?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a slicer used for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Filter a PivotTable interactively',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Filter a PivotTable interactively');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Change the font',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Change the font');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide workbook formulas',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide workbook formulas');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a new sheet only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a new sheet only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a KPI definition include?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should a KPI definition include?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a KPI definition include?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Metric meaning, calculation, unit, and time period',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Metric meaning, calculation, unit, and time period');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only a color',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only a color');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A chart title alone',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A chart title alone');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An unverified target',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An unverified target');
SET @course_slug := 'cloud-computing-aws';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Design a Secure and Resilient AWS Workload. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Design a Secure and Resilient AWS Workload' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Design a Secure and Resilient AWS Workload','Map a small workload to compute, storage, networking, identity, and monitoring services. Apply least-privilege IAM, private networking where appropriate, backups, multi-AZ resilience, and cost controls.\n\nKey concepts: AWS IAM;VPC;EC2;S3;security groups;CloudWatch;backup;availability zones.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Design a Secure and Resilient AWS Workload' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_27_cloud-computing-with-aws.pdf','uploads/lesson_materials/unit5_27_cloud-computing-with-aws.pdf','document',2717,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_27_cloud-computing-with-aws.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the IAM least-privilege principle?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is the IAM least-privilege principle?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the IAM least-privilege principle?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Grant only required permissions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Grant only required permissions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Give everyone administrator access',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Give everyone administrator access');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Share root keys',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Share root keys');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable audit logs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable audit logs');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a VPC provide?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a VPC provide?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a VPC provide?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A logically isolated network',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A logically isolated network');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A spreadsheet',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A spreadsheet');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A physical keyboard',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A physical keyboard');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A billing invoice',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A billing invoice');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which control limits instance network traffic?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which control limits instance network traffic?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which control limits instance network traffic?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Security groups',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Security groups');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Font settings',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Font settings');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'S3 object names',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='S3 object names');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'DNS comments',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='DNS comments');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why distribute critical workloads across availability zones?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why distribute critical workloads across availability zones?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why distribute critical workloads across availability zones?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reduce the impact of a single-zone failure',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reduce the impact of a single-zone failure');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove backups',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove backups');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable health checks',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable health checks');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Use one unprotected instance',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Use one unprotected instance');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should be checked for cloud cost control?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should be checked for cloud cost control?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should be checked for cloud cost control?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Usage, tags, budgets, and resource sizing',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Usage, tags, budgets, and resource sizing');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only the region name',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only the region name');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The desktop wallpaper',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The desktop wallpaper');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Number of IAM users alone',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Number of IAM users alone');
SET @course_slug := 'cybersecurity-fundamentals';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Incident Response and Everyday Risk Reduction. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Incident Response and Everyday Risk Reduction' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Incident Response and Everyday Risk Reduction','Recognize phishing, weak authentication, malware indicators, and unsafe handling of data. Practice a simple incident response cycle: prepare, identify, contain, eradicate, recover, and learn.\n\nKey concepts: phishing;MFA;patching;least privilege;incident response;backup;encryption;reporting.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Incident Response and Everyday Risk Reduction' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_28_cybersecurity-fundamentals.pdf','uploads/lesson_materials/unit5_28_cybersecurity-fundamentals.pdf','document',2710,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_28_cybersecurity-fundamentals.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a common phishing warning sign?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a common phishing warning sign?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a common phishing warning sign?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unexpected urgency and suspicious links',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unexpected urgency and suspicious links');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A known internal bookmark',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A known internal bookmark');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A scheduled update',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A scheduled update');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A verified sender',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A verified sender');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does MFA add?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does MFA add?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does MFA add?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An additional authentication factor',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An additional authentication factor');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A larger monitor',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A larger monitor');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A public profile',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A public profile');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A faster network',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A faster network');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why install security updates?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why install security updates?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why install security updates?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Fix known vulnerabilities',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Fix known vulnerabilities');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove audit trails',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove audit trails');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable encryption',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable encryption');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Share passwords',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Share passwords');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is containment intended to do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is containment intended to do?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is containment intended to do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Limit spread and further damage',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Limit spread and further damage');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delete all evidence',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delete all evidence');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Publish the incident',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Publish the incident');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore affected systems',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore affected systems');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why test backups?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why test backups?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why test backups?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Confirm data can be restored',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Confirm data can be restored');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase file size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase file size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid recovery planning',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid recovery planning');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace all passwords with one',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace all passwords with one');
SET @course_slug := 'python-data-analysis';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Clean, Transform and Explore Data with Pandas. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Clean, Transform and Explore Data with Pandas' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Clean, Transform and Explore Data with Pandas','Load tabular data, inspect types and missing values, remove duplicates, transform columns, group and aggregate records, join datasets, and communicate findings with reproducible notebooks.\n\nKey concepts: pandas;DataFrame;isna;drop_duplicates;groupby;merge;datetime;visualization.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Clean, Transform and Explore Data with Pandas' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_40_python-for-data-analysis.pdf','uploads/lesson_materials/unit5_40_python-for-data-analysis.pdf','document',2708,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_40_python-for-data-analysis.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a DataFrame represent?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a DataFrame represent?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a DataFrame represent?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A labeled two-dimensional table',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A labeled two-dimensional table');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A network socket',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A network socket');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A compiled binary',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A compiled binary');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A slide deck',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A slide deck');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How can missing values be inspected?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'How can missing values be inspected?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How can missing values be inspected?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'isna() or isnull()',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='isna() or isnull()');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'printscreen()',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='printscreen()');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'random()',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='random()');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'sleep()',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='sleep()');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does groupby enable?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does groupby enable?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does groupby enable?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Summarize records by categories',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Summarize records by categories');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Encrypt a file',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Encrypt a file');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Install a driver',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Install a driver');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Change a font',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Change a font');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is merge used for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is merge used for?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is merge used for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Combine datasets using keys',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Combine datasets using keys');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Sort a chart only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Sort a chart only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delete columns randomly',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delete columns randomly');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a password',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a password');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why keep analysis steps reproducible?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why keep analysis steps reproducible?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why keep analysis steps reproducible?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To rerun, audit, and update the analysis',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To rerun, audit, and update the analysis');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To hide assumptions',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To hide assumptions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To avoid validation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To avoid validation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To guarantee causal conclusions',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To guarantee causal conclusions');
SET @course_slug := 'sql-database-design';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Normalize a Relational Database and Query It Safely. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Normalize a Relational Database and Query It Safely' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Normalize a Relational Database and Query It Safely','Model entities and relationships, identify primary and foreign keys, reduce update anomalies with normalization, write joins and aggregates, and use parameterized queries to reduce injection risk.\n\nKey concepts: entities;primary key;foreign key;1NF;2NF;3NF;JOIN;GROUP BY;parameters.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Normalize a Relational Database and Query It Safely' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_42_sql-database-design.pdf','uploads/lesson_materials/unit5_42_sql-database-design.pdf','document',2719,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_42_sql-database-design.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What uniquely identifies a table row?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What uniquely identifies a table row?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What uniquely identifies a table row?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Primary key',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Primary key');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A display label',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A display label');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A comment',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A comment');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A file extension',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A file extension');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a foreign key enforce?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a foreign key enforce?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a foreign key enforce?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Referential integrity',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Referential integrity');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Font consistency',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Font consistency');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Faster typing',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Faster typing');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Automatic backups',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Automatic backups');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a goal of normalization?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a goal of normalization?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a goal of normalization?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reduce redundancy and anomalies',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reduce redundancy and anomalies');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Duplicate every value',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Duplicate every value');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove all keys',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove all keys');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store tables as images',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store tables as images');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which clause groups rows for aggregates?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which clause groups rows for aggregates?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which clause groups rows for aggregates?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'GROUP BY',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='GROUP BY');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'ORDER BY only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='ORDER BY only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'LIMIT only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='LIMIT only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'DISTINCT only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='DISTINCT only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use parameterized queries?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use parameterized queries?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use parameterized queries?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Separate SQL code from user-supplied values',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Separate SQL code from user-supplied values');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To concatenate raw input',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To concatenate raw input');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To disable constraints',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To disable constraints');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To avoid indexes',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To avoid indexes');
SET @course_slug := 'graphic-design-canva';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Create a Consistent Brand Campaign. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Create a Consistent Brand Campaign' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Create a Consistent Brand Campaign','Build a small campaign using hierarchy, alignment, contrast, spacing, typography, and a limited color system. Prepare reusable layouts and export assets in formats suited to their destinations.\n\nKey concepts: visual hierarchy;alignment;contrast;spacing;typography;color palette;templates;export.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Create a Consistent Brand Campaign' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_34_graphic-design-with-canva.pdf','uploads/lesson_materials/unit5_34_graphic-design-with-canva.pdf','document',2690,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_34_graphic-design-with-canva.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What creates visual hierarchy?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What creates visual hierarchy?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What creates visual hierarchy?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Scale, weight, color, and placement',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Scale, weight, color, and placement');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Random positioning',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Random positioning');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Using every font',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Using every font');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Removing whitespace',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Removing whitespace');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why align elements consistently?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why align elements consistently?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why align elements consistently?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To create order and relationships',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To create order and relationships');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To make text harder to scan',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To make text harder to scan');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To reduce resolution',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To reduce resolution');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To add more colors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To add more colors');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is contrast useful for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is contrast useful for?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is contrast useful for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Improve distinction and readability',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Improve distinction and readability');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide the main message',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide the main message');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace all images',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace all images');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee accessibility',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee accessibility');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When should a template be reused?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When should a template be reused?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When should a template be reused?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To maintain consistency across campaign assets',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To maintain consistency across campaign assets');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To make every asset identical in purpose',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To make every asset identical in purpose');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To avoid audience research',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To avoid audience research');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To remove branding',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To remove branding');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which factor guides export format?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which factor guides export format?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which factor guides export format?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The intended platform and use',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The intended platform and use');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The designer''s monitor size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The designer''s monitor size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The file creation date only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The file creation date only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The number of layers',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The number of layers');
SET @course_slug := 'ui-ux-design-studio';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Prototype and Validate an Accessible User Flow. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Prototype and Validate an Accessible User Flow' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Prototype and Validate an Accessible User Flow','Translate user needs into a task flow, low-fidelity wireframe, interactive prototype, and usability test. Apply readable contrast, clear labels, keyboard access, and iterative improvement from observed user behavior.\n\nKey concepts: personas;user journey;wireframes;prototype;usability testing;accessibility;contrast;iteration.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Prototype and Validate an Accessible User Flow' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_43_ui-ux-design-studio.pdf','uploads/lesson_materials/unit5_43_ui-ux-design-studio.pdf','document',2717,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_43_ui-ux-design-studio.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a user flow?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a user flow?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a user flow?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The steps a user takes to complete a task',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The steps a user takes to complete a task');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A color palette',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A color palette');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database schema',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database schema');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A server log',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A server log');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why begin with wireframes?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why begin with wireframes?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why begin with wireframes?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Explore structure before visual polish',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Explore structure before visual polish');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Finalize every pixel immediately',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Finalize every pixel immediately');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Skip user needs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Skip user needs');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Choose colors randomly',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Choose colors randomly');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a usability test reveal?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a usability test reveal?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a usability test reveal?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Where users struggle or misunderstand',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Where users struggle or misunderstand');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only the designer''s preference',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only the designer''s preference');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The app''s hosting cost',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The app''s hosting cost');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The logo file size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The logo file size');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why label form fields clearly?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why label form fields clearly?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why label form fields clearly?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To make controls understandable and usable',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To make controls understandable and usable');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To decorate a page',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To decorate a page');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To reduce page count',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To reduce page count');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To hide validation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To hide validation');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an iterative design cycle?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is an iterative design cycle?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an iterative design cycle?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Test, learn, refine, and test again',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Test, learn, refine, and test again');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Design once and never change',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Design once and never change');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove feedback',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove feedback');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Add features without evidence',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Add features without evidence');
SET @course_slug := 'python-for-everybody';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Build a Small Python Data Processing Project. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a Small Python Data Processing Project' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Build a Small Python Data Processing Project','Combine functions, collections, file handling, exceptions, and modules in a small data-processing task. Read structured input, validate records, calculate a summary, and write clear output.\n\nKey concepts: functions;lists;dictionaries;files;exceptions;modules;CSV;testing.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a Small Python Data Processing Project' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_2_python-for-everybody.pdf','uploads/lesson_materials/unit5_2_python-for-everybody.pdf','document',2684,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_2_python-for-everybody.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why put repeated logic in a function?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why put repeated logic in a function?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why put repeated logic in a function?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reuse and organize logic',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reuse and organize logic');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase indentation randomly',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase indentation randomly');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace variables',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace variables');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid names',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid names');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which structure maps keys to values?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which structure maps keys to values?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which structure maps keys to values?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Dictionary',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Dictionary');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Tuple only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Tuple only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'String',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='String');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Boolean',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Boolean');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a with block for files?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use a with block for files?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a with block for files?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reliable resource handling',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reliable resource handling');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Automatic internet access',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Automatic internet access');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Encryption by default',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Encryption by default');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Faster CPU',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Faster CPU');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does exception handling provide?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does exception handling provide?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does exception handling provide?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A controlled response to runtime errors',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A controlled response to runtime errors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A way to hide all bugs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A way to hide all bugs');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A replacement for input validation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A replacement for input validation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What makes a useful test?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What makes a useful test?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What makes a useful test?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A check of expected behavior for a known input',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A check of expected behavior for a known input');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A screenshot of code',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A screenshot of code');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A random output',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A random output');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A comment',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A comment');
SET @course_slug := 'web-development-basics';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Make a Responsive and Accessible Web Page. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Make a Responsive and Accessible Web Page' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Make a Responsive and Accessible Web Page','Structure a page with semantic HTML, style it with responsive CSS, add modest JavaScript interaction, and test keyboard navigation, labels, contrast, and layouts at different viewport widths.\n\nKey concepts: semantic HTML;CSS box model;flexbox;grid;media queries;DOM;forms;accessibility.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Make a Responsive and Accessible Web Page' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_5_web-development-basics.pdf','uploads/lesson_materials/unit5_5_web-development-basics.pdf','document',2718,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_5_web-development-basics.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is semantic HTML for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is semantic HTML for?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is semantic HTML for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Give content meaningful structure',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Give content meaningful structure');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store passwords',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store passwords');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Host images',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Host images');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compile CSS',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compile CSS');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does the CSS box model describe?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does the CSS box model describe?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does the CSS box model describe?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Content, padding, border, and margin',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Content, padding, border, and margin');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only text color',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only text color');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only screen size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only screen size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only font weight',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only font weight');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a media query enable?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a media query enable?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a media query enable?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Apply styles at different viewport conditions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Apply styles at different viewport conditions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a database',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a database');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compress videos',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compress videos');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace HTML',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace HTML');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How does JavaScript interact with a page?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'How does JavaScript interact with a page?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How does JavaScript interact with a page?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Manipulate the DOM and respond to events',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Manipulate the DOM and respond to events');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Run SQL directly',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Run SQL directly');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Change the operating system',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Change the operating system');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create DNS records',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create DNS records');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why test keyboard navigation?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why test keyboard navigation?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why test keyboard navigation?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ensure controls can be used without a mouse',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ensure controls can be used without a mouse');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Check only image quality',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Check only image quality');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase animation speed',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase animation speed');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide focus indicators',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide focus indicators');
SET @course_slug := 'digital-marketing-strategy';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Plan a Measurable Multi-Channel Campaign. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Plan a Measurable Multi-Channel Campaign' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Plan a Measurable Multi-Channel Campaign','Define an audience, value proposition, funnel, channel mix, budget, and measurable objectives. Track conversions with consistent attribution assumptions and use experiments to improve campaign performance.\n\nKey concepts: segmentation;positioning;funnel;SEO;paid media;email;conversion;attribution;A/B test.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Plan a Measurable Multi-Channel Campaign' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_30_digital-marketing-strategy.pdf','uploads/lesson_materials/unit5_30_digital-marketing-strategy.pdf','document',2713,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_30_digital-marketing-strategy.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does audience segmentation do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does audience segmentation do?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does audience segmentation do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Groups audiences by relevant characteristics',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Groups audiences by relevant characteristics');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Combines all users into one',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Combines all users into one');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Removes research',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Removes research');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantees sales',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantees sales');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a conversion?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a conversion?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a conversion?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A desired action completed',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A desired action completed');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An ad impression only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An ad impression only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A page color',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A page color');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A social follower count always',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A social follower count always');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why define campaign objectives?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why define campaign objectives?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why define campaign objectives?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Connect activity to measurable outcomes',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Connect activity to measurable outcomes');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Choose channels randomly',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Choose channels randomly');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid budgeting',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid budgeting');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide results',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide results');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an A/B test compare?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does an A/B test compare?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an A/B test compare?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Two variants under a defined test',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Two variants under a defined test');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Two unrelated campaigns',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Two unrelated campaigns');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A single untracked post',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A single untracked post');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A logo redesign',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A logo redesign');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why document attribution assumptions?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why document attribution assumptions?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why document attribution assumptions?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Interpret channel contribution consistently',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Interpret channel contribution consistently');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To claim perfect certainty',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To claim perfect certainty');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To ignore assisted journeys',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To ignore assisted journeys');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To remove tracking',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To remove tracking');
SET @course_slug := 'mathematics-for-computing';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Apply Discrete Mathematics to Computing Problems. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Apply Discrete Mathematics to Computing Problems' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Apply Discrete Mathematics to Computing Problems','Use propositional logic, sets, relations, functions, counting, and graph concepts to reason about program behavior and computational structures. Translate statements into symbolic forms and test validity.\n\nKey concepts: propositions;truth tables;sets;relations;functions;combinatorics;graphs;proof.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Apply Discrete Mathematics to Computing Problems' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_38_mathematics-for-computing.pdf','uploads/lesson_materials/unit5_38_mathematics-for-computing.pdf','document',2697,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_38_mathematics-for-computing.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a proposition?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a proposition?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a proposition?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A statement that is true or false',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A statement that is true or false');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A question only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A question only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A command',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A command');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A variable name',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A variable name');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does set intersection contain?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does set intersection contain?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does set intersection contain?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Elements common to both sets',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Elements common to both sets');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'All elements from either set',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='All elements from either set');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'No elements',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='No elements');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only duplicates in a list',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only duplicates in a list');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a function?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a function?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a function?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A mapping assigning each input exactly one output',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A mapping assigning each input exactly one output');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A random relation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A random relation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A graph path',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A graph path');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A truth table',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A truth table');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a graph model?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a graph model?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a graph model?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Vertices and edges',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Vertices and edges');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only numbers',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only numbers');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A spreadsheet',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A spreadsheet');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A text paragraph',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A text paragraph');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a proof establish?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a proof establish?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a proof establish?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A conclusion follows from stated assumptions and valid reasoning',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A conclusion follows from stated assumptions and valid reasoning');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A guess',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A guess');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A benchmark score',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A benchmark score');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A visual design',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A visual design');
SET @course_slug := 'c-programming-fundamentals';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Pointers, Memory and Safe C Programming. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Pointers, Memory and Safe C Programming' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Pointers, Memory and Safe C Programming','Understand addresses, pointer declarations, dereferencing, arrays, strings, dynamic allocation, and safe memory release. Practice bounds checks and avoid using pointers after memory is freed.\n\nKey concepts: pointers;addresses;dereference;arrays;strings;malloc;free;bounds.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Pointers, Memory and Safe C Programming' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_26_c-programming-fundamentals.pdf','uploads/lesson_materials/unit5_26_c-programming-fundamentals.pdf','document',2669,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_26_c-programming-fundamentals.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a pointer store?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a pointer store?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a pointer store?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A memory address',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A memory address');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A source-code comment',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A source-code comment');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A loop count',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A loop count');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A file path',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A file path');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does dereferencing do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does dereferencing do?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does dereferencing do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Access the value at the pointed address',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Access the value at the pointed address');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compile a program',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compile a program');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a folder',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a folder');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Sort an array',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Sort an array');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why check array bounds?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why check array bounds?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why check array bounds?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Prevent out-of-bounds memory access',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Prevent out-of-bounds memory access');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase array length automatically',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase array length automatically');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Encrypt variables',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Encrypt variables');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove compiler warnings',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove compiler warnings');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should follow successful malloc use?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should follow successful malloc use?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should follow successful malloc use?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Check allocation and release memory when no longer needed',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Check allocation and release memory when no longer needed');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Call free repeatedly',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Call free repeatedly');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore allocation failure',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore allocation failure');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Return allocated memory to a local variable',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Return allocated memory to a local variable');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a dangling pointer?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a dangling pointer?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a dangling pointer?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A pointer to memory that is no longer valid',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A pointer to memory that is no longer valid');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A null-terminated string',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A null-terminated string');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A constant',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A constant');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An array index',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An array index');
SET @course_slug := 'data-structures-algorithms';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Choose Efficient Data Structures and Analyze Complexity. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Choose Efficient Data Structures and Analyze Complexity' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Choose Efficient Data Structures and Analyze Complexity','Compare arrays, linked lists, stacks, queues, hash tables, trees, and graphs. Analyze time and space complexity, choose structures for operations, and explain trade-offs with input constraints.\n\nKey concepts: Big O;arrays;linked lists;stack;queue;hash table;tree;graph;complexity.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Choose Efficient Data Structures and Analyze Complexity' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_29_data-structures-algorithms.pdf','uploads/lesson_materials/unit5_29_data-structures-algorithms.pdf','document',2699,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_29_data-structures-algorithms.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does Big O describe?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does Big O describe?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does Big O describe?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'How resource use grows with input size',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='How resource use grows with input size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Exact runtime on every machine',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Exact runtime on every machine');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Code length',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Code length');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The number of comments',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The number of comments');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which structure follows LIFO?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which structure follows LIFO?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which structure follows LIFO?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Stack',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Stack');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Queue',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Queue');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Graph',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Graph');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Heap',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Heap');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which structure follows FIFO?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which structure follows FIFO?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which structure follows FIFO?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Queue',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Queue');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Stack',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Stack');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Tree',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Tree');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Set',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Set');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a hash table designed for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a hash table designed for?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a hash table designed for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Fast key-based lookup on average',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Fast key-based lookup on average');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Sorted traversal only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Sorted traversal only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Image rendering',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Image rendering');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Memory allocation only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Memory allocation only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why analyze space complexity?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why analyze space complexity?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why analyze space complexity?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Memory requirements also affect design',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Memory requirements also affect design');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It never matters',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It never matters');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It measures code style',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It measures code style');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It replaces testing',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It replaces testing');
SET @course_slug := 'java-programming';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Build Maintainable Java Applications with OOP. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build Maintainable Java Applications with OOP' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Build Maintainable Java Applications with OOP','Apply encapsulation, inheritance, polymorphism, interfaces, exception handling, collections, and unit testing in a small Java application. Separate responsibilities and keep object state valid.\n\nKey concepts: classes;encapsulation;inheritance;polymorphism;interfaces;exceptions;collections;JUnit.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build Maintainable Java Applications with OOP' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_35_java-programming.pdf','uploads/lesson_materials/unit5_35_java-programming.pdf','document',2685,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_35_java-programming.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is encapsulation?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is encapsulation?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is encapsulation?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Protect state through controlled access',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Protect state through controlled access');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Make all fields public',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Make all fields public');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid methods',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid methods');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store source code',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store source code');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does polymorphism allow?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does polymorphism allow?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does polymorphism allow?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Use different implementations through a common type',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Use different implementations through a common type');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Duplicate every class',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Duplicate every class');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove abstraction',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove abstraction');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable overriding',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable overriding');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use an interface?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use an interface?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use an interface?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Define a contract for implementations',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Define a contract for implementations');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store binary files',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store binary files');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace the JVM',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace the JVM');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a database',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a database');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an exception handler for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is an exception handler for?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an exception handler for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Handle exceptional runtime conditions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Handle exceptional runtime conditions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee no bugs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee no bugs');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace validation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace validation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide all failures',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide all failures');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a unit test?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a unit test?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a unit test?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Test one unit of behavior in isolation',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Test one unit of behavior in isolation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Test only deployment',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Test only deployment');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Measure network speed',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Measure network speed');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Format source code',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Format source code');
SET @course_slug := 'javascript-interactive-web';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Build Accessible Interactive Components with JavaScript. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build Accessible Interactive Components with JavaScript' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Build Accessible Interactive Components with JavaScript','Use events, DOM updates, form validation, asynchronous requests, and state management to build a responsive component. Handle errors and avoid unsafe insertion of untrusted HTML.\n\nKey concepts: DOM;events;event listeners;fetch;async/await;validation;state;XSS.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build Accessible Interactive Components with JavaScript' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_36_javascript-for-interactive-web.pdf','uploads/lesson_materials/unit5_36_javascript-for-interactive-web.pdf','document',2699,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_36_javascript-for-interactive-web.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an event listener do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does an event listener do?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an event listener do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Runs a function when an event occurs',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Runs a function when an event occurs');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compiles CSS',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compiles CSS');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Creates a database',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Creates a database');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Stores images',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Stores images');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why validate form input?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why validate form input?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why validate form input?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Check data before processing',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Check data before processing');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace server authorization',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace server authorization');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee identity',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee identity');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Encrypt every field',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Encrypt every field');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does fetch commonly return?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does fetch commonly return?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does fetch commonly return?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A Promise for a response',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A Promise for a response');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A local file',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A local file');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A CSS selector',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A CSS selector');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database table',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database table');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why handle rejected promises?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why handle rejected promises?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why handle rejected promises?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Provide a controlled error path',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Provide a controlled error path');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore network failures',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore network failures');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Repeat requests forever',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Repeat requests forever');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide all errors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide all errors');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What risk comes from unsafe innerHTML?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What risk comes from unsafe innerHTML?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What risk comes from unsafe innerHTML?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Cross-site scripting from untrusted markup',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Cross-site scripting from untrusted markup');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Faster rendering always',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Faster rendering always');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Better accessibility automatically',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Better accessibility automatically');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Smaller images',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Smaller images');
SET @course_slug := 'react-frontend-development';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Manage React State and Build Reusable Interfaces. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Manage React State and Build Reusable Interfaces' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Manage React State and Build Reusable Interfaces','Design reusable components, pass props, manage local state, render lists with stable keys, handle effects carefully, and separate data fetching from presentation. Consider loading, error, and empty states.\n\nKey concepts: components;props;state;hooks;useEffect;keys;controlled inputs;loading states.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Manage React State and Build Reusable Interfaces' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_41_react-frontend-development.pdf','uploads/lesson_materials/unit5_41_react-frontend-development.pdf','document',2718,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_41_react-frontend-development.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What are props used for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What are props used for?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What are props used for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Pass data from parent to child',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Pass data from parent to child');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store global server secrets',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store global server secrets');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace CSS',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace CSS');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create SQL indexes',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create SQL indexes');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does state represent?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does state represent?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does state represent?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Data that can change and trigger rendering',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Data that can change and trigger rendering');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A static image',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A static image');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A URL only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A URL only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database constraint',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database constraint');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use stable keys in lists?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use stable keys in lists?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use stable keys in lists?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Help React identify list items across renders',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Help React identify list items across renders');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Set text alignment',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Set text alignment');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Encrypt a component',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Encrypt a component');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable rendering',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable rendering');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is useEffect appropriate?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When is useEffect appropriate?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is useEffect appropriate?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Synchronize with external systems when needed',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Synchronize with external systems when needed');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'For every calculation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='For every calculation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To replace all event handlers',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To replace all event handlers');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To mutate props',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To mutate props');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why show loading and error states?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why show loading and error states?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why show loading and error states?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Communicate the request lifecycle to users',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Communicate the request lifecycle to users');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To increase bundle size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To increase bundle size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To hide failed requests',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To hide failed requests');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To avoid accessibility',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To avoid accessibility');
SET @course_slug := 'business-communication-essentials';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Write Clear Professional Emails and Briefings. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Write Clear Professional Emails and Briefings' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Write Clear Professional Emails and Briefings','Structure messages around audience, purpose, context, action, and deadline. Use concise subject lines, respectful tone, evidence-based summaries, and clear follow-up expectations.\n\nKey concepts: audience;purpose;subject line;BLUF;tone;action items;meeting notes;proofreading.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Write Clear Professional Emails and Briefings' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_54_business-communication-essentials.pdf','uploads/lesson_materials/unit5_54_business-communication-essentials.pdf','document',2723,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_54_business-communication-essentials.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a subject line communicate?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should a subject line communicate?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a subject line communicate?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The message topic and purpose',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The message topic and purpose');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A joke only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A joke only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A full biography',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A full biography');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An unrelated slogan',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An unrelated slogan');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does BLUF emphasize?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does BLUF emphasize?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does BLUF emphasize?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The main point first',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The main point first');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The conclusion hidden',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The conclusion hidden');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only background details',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only background details');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A long greeting',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A long greeting');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why identify an action owner?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why identify an action owner?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why identify an action owner?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Accountability and follow-through',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Accountability and follow-through');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Decorative formatting',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Decorative formatting');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'More attendees',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='More attendees');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Longer meetings',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Longer meetings');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What makes meeting notes useful?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What makes meeting notes useful?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What makes meeting notes useful?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Decisions, owners, and deadlines',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Decisions, owners, and deadlines');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only verbatim conversation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only verbatim conversation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Personal opinions',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Personal opinions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unrelated history',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unrelated history');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should proofreading check?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should proofreading check?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should proofreading check?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Clarity, tone, names, dates, and errors',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Clarity, tone, names, dates, and errors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only font size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only font size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only page count',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only page count');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only file name',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only file name');
SET @course_slug := 'entrepreneurship-startup-basics';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Validate a Startup Idea with Customer Discovery. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Validate a Startup Idea with Customer Discovery' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Validate a Startup Idea with Customer Discovery','Frame a problem hypothesis, identify a target segment, conduct ethical customer interviews, test a simple value proposition, estimate basic unit economics, and use evidence to decide whether to iterate or pivot.\n\nKey concepts: problem hypothesis;customer interviews;MVP;value proposition;market segment;unit economics;pivot.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Validate a Startup Idea with Customer Discovery' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_55_entrepreneurship-and-startup-basics.pdf','uploads/lesson_materials/unit5_55_entrepreneurship-and-startup-basics.pdf','document',2715,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_55_entrepreneurship-and-startup-basics.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a problem hypothesis describe?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should a problem hypothesis describe?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a problem hypothesis describe?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A customer problem and affected group',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A customer problem and affected group');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A finished brand identity',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A finished brand identity');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A list of features only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A list of features only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A funding target',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A funding target');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is customer discovery for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is customer discovery for?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is customer discovery for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Learn about real customer needs',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Learn about real customer needs');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Convince people to agree',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Convince people to agree');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid listening',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid listening');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Collect passwords',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Collect passwords');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an MVP?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is an MVP?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an MVP?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A small testable version to learn',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A small testable version to learn');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A complete product with every feature',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A complete product with every feature');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A press release',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A press release');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A business registration',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A business registration');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why estimate unit economics?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why estimate unit economics?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why estimate unit economics?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Understand contribution and viability per unit',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Understand contribution and viability per unit');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Choose office furniture',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Choose office furniture');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Set social media colors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Set social media colors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Estimate employee birthdays',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Estimate employee birthdays');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When might a startup pivot?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When might a startup pivot?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When might a startup pivot?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When evidence challenges key assumptions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When evidence challenges key assumptions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Whenever a competitor launches',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Whenever a competitor launches');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To avoid measuring',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To avoid measuring');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'After every interview',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='After every interview');
SET @course_slug := 'cicd-pipeline-foundations';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Create a Reliable CI/CD Pipeline. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Create a Reliable CI/CD Pipeline' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Create a Reliable CI/CD Pipeline','Build a pipeline that checks out code, installs dependencies, runs automated tests, builds a versioned artifact, and deploys through controlled environments with approvals and rollback steps.\n\nKey concepts: pipeline;commit;automated tests;artifact;environment;approval;secrets;rollback.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Create a Reliable CI/CD Pipeline' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_67_ci-cd-pipeline-foundations.pdf','uploads/lesson_materials/unit5_67_ci-cd-pipeline-foundations.pdf','document',2672,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_67_ci-cd-pipeline-foundations.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should trigger a CI pipeline?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should trigger a CI pipeline?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should trigger a CI pipeline?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A code change or pull request',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A code change or pull request');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A monitor refresh',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A monitor refresh');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A user password',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A user password');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database backup only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database backup only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why run tests before deployment?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why run tests before deployment?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why run tests before deployment?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Catch defects before release',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Catch defects before release');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase build size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase build size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace code review',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace code review');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Skip validation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Skip validation');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an artifact?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is an artifact?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an artifact?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A versioned build output',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A versioned build output');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A developer''s laptop',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A developer''s laptop');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A chat message',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A chat message');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A source branch only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A source branch only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Where should deployment secrets live?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Where should deployment secrets live?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Where should deployment secrets live?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A protected secret store',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A protected secret store');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A public repository',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A public repository');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A source comment',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A source comment');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A screenshot',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A screenshot');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is rollback for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is rollback for?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is rollback for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Restore a known-good version after a failed release',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Restore a known-good version after a failed release');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delete the repository',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delete the repository');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore errors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore errors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable monitoring',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable monitoring');
SET @course_slug := 'docker-container-fundamentals';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Package an Application with Docker. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Package an Application with Docker' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Package an Application with Docker','Understand images, containers, Dockerfiles, ports, volumes, environment variables, and registries. Build a small image, run it with configuration, inspect logs, and persist data outside the container filesystem.\n\nKey concepts: image;container;Dockerfile;layers;ports;volumes;environment;registry.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Package an Application with Docker' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_66_docker-and-container-fundamentals.pdf','uploads/lesson_materials/unit5_66_docker-and-container-fundamentals.pdf','document',2682,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_66_docker-and-container-fundamentals.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a container image?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a container image?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a container image?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A packaged filesystem and runtime definition',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A packaged filesystem and runtime definition');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A running process only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A running process only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database row',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database row');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A network cable',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A network cable');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a running container?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a running container?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a running container?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An instance created from an image',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An instance created from an image');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A source branch',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A source branch');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A virtual machine always',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A virtual machine always');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A PDF',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A PDF');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a volume provide?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a volume provide?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a volume provide?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Persistent storage beyond container lifecycle',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Persistent storage beyond container lifecycle');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Faster typing',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Faster typing');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Automatic backups',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Automatic backups');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A DNS record',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A DNS record');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use environment variables?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use environment variables?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use environment variables?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Configure behavior without baking secrets into the image',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Configure behavior without baking secrets into the image');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store passwords in source',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store passwords in source');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace access controls',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace access controls');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Publish tokens',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Publish tokens');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a registry for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a registry for?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a registry for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store and distribute images',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store and distribute images');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Run SQL queries',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Run SQL queries');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Edit source code',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Edit source code');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Monitor keyboard input',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Monitor keyboard input');
SET @course_slug := 'augmented-virtual-reality';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Design an Immersive AR/VR User Experience. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Design an Immersive AR/VR User Experience' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Design an Immersive AR/VR User Experience','Compare augmented and virtual reality, identify tracking and interaction needs, design comfortable spatial interfaces, and evaluate accessibility, motion comfort, privacy, and environmental safety.\n\nKey concepts: AR;VR;tracking;spatial UI;latency;comfort;accessibility;privacy.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Design an Immersive AR/VR User Experience' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_56_augmented-and-virtual-reality.pdf','uploads/lesson_materials/unit5_56_augmented-and-virtual-reality.pdf','document',2678,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_56_augmented-and-virtual-reality.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How does AR differ from VR?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'How does AR differ from VR?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='How does AR differ from VR?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'AR overlays digital content on the real world',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='AR overlays digital content on the real world');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'AR always replaces reality',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='AR always replaces reality');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'VR only uses printed pages',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='VR only uses printed pages');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'They are identical',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='They are identical');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does tracking estimate?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does tracking estimate?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does tracking estimate?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Position or movement of devices or users',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Position or movement of devices or users');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'File compression',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='File compression');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Battery invoices',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Battery invoices');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Text spelling',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Text spelling');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why is low latency important?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why is low latency important?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why is low latency important?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Keep interactions responsive and stable',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Keep interactions responsive and stable');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase motion delay',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase motion delay');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide feedback',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide feedback');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Add unnecessary animation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Add unnecessary animation');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What can reduce motion discomfort?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What can reduce motion discomfort?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What can reduce motion discomfort?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Stable frame rate and user-controlled movement',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Stable frame rate and user-controlled movement');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Rapid forced camera motion',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Rapid forced camera motion');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Flashing effects',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Flashing effects');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unbounded acceleration',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unbounded acceleration');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why consider privacy in AR?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why consider privacy in AR?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why consider privacy in AR?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Cameras and sensors may capture people and spaces',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Cameras and sensors may capture people and spaces');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It only affects colors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It only affects colors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It removes consent needs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It removes consent needs');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It prevents data collection',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It prevents data collection');
SET @course_slug := 'blockchain-web3';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Evaluate Smart Contracts and Decentralized Applications. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Evaluate Smart Contracts and Decentralized Applications' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Evaluate Smart Contracts and Decentralized Applications','Explain blocks, transactions, consensus, wallets, keys, and smart contracts. Review contract permissions, testing, upgradeability, transaction costs, and user custody risks before deployment.\n\nKey concepts: ledger;consensus;wallet;private key;smart contract;gas;audit;decentralization.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Evaluate Smart Contracts and Decentralized Applications' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_24_blockchain-web3.pdf','uploads/lesson_materials/unit5_24_blockchain-web3.pdf','document',2699,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_24_blockchain-web3.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a blockchain maintain?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a blockchain maintain?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a blockchain maintain?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A shared ordered ledger',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A shared ordered ledger');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A private spreadsheet',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A private spreadsheet');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A video stream',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A video stream');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A local cache',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A local cache');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a private key control?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a private key control?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a private key control?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Authority to sign transactions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Authority to sign transactions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A public username',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A public username');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A recovery email',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A recovery email');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A block number',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A block number');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a smart contract?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a smart contract?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a smart contract?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Code that executes according to on-chain rules',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Code that executes according to on-chain rules');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A legal document only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A legal document only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A password manager',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A password manager');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database backup',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database backup');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why audit contract code?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why audit contract code?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why audit contract code?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Errors can be costly and difficult to reverse',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Errors can be costly and difficult to reverse');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It guarantees legal compliance',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It guarantees legal compliance');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It removes all risk',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It removes all risk');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'It makes testing unnecessary',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='It makes testing unnecessary');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a transaction fee often called on Ethereum?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a transaction fee often called on Ethereum?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a transaction fee often called on Ethereum?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Gas',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Gas');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'CSS',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='CSS');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Latency',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Latency');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Markup',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Markup');
SET @course_slug := 'internet-of-things-foundations';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Connect IoT Devices Securely and Reliably. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Connect IoT Devices Securely and Reliably' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Connect IoT Devices Securely and Reliably','Map sensors, actuators, gateways, network protocols, cloud ingestion, and dashboards. Address device identity, secure updates, data minimization, intermittent connectivity, and safe device lifecycle management.\n\nKey concepts: sensors;actuators;gateway;MQTT;device identity;TLS;OTA updates;telemetry.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Connect IoT Devices Securely and Reliably' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_57_internet-of-things-foundations.pdf','uploads/lesson_materials/unit5_57_internet-of-things-foundations.pdf','document',2713,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_57_internet-of-things-foundations.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a sensor do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a sensor do?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a sensor do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Measures an environmental or physical value',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Measures an environmental or physical value');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Changes a physical state',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Changes a physical state');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Stores a password',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Stores a password');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Routes DNS',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Routes DNS');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an actuator do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does an actuator do?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an actuator do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Changes a physical state',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Changes a physical state');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Measures temperature',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Measures temperature');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Encrypts files',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Encrypts files');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Displays charts',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Displays charts');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a gateway?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use a gateway?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a gateway?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Connect local devices to wider services',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Connect local devices to wider services');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace all sensors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace all sensors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee power',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee power');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove authentication',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove authentication');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What protects data in transit?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What protects data in transit?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What protects data in transit?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'TLS',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='TLS');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Plain text',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Plain text');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A larger screen',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A larger screen');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A file extension',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A file extension');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why plan device updates?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why plan device updates?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why plan device updates?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Patch vulnerabilities and maintain compatibility',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Patch vulnerabilities and maintain compatibility');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Freeze firmware forever',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Freeze firmware forever');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable identity',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable identity');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore failures',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore failures');
SET @course_slug := '2d-game-design-godot';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Build a 2D Game Loop and Player Interaction. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a 2D Game Loop and Player Interaction' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Build a 2D Game Loop and Player Interaction','Create a small 2D scene with a player, input actions, movement, collision, collectibles, and a simple game state. Organize scenes and scripts for iteration and testing.\n\nKey concepts: scene;node;input map;delta;collision;signals;state;debugging.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build a 2D Game Loop and Player Interaction' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_59_2d-game-design-with-godot.pdf','uploads/lesson_materials/unit5_59_2d-game-design-with-godot.pdf','document',2663,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_59_2d-game-design-with-godot.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a scene in Godot?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a scene in Godot?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a scene in Godot?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A reusable collection of nodes',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A reusable collection of nodes');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A sound file only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A sound file only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A compiler',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A compiler');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use delta in movement?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use delta in movement?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use delta in movement?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Keep movement consistent across frame rates',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Keep movement consistent across frame rates');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase speed on slow devices',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase speed on slow devices');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore timing',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore timing');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable input',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable input');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does collision detection help determine?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does collision detection help determine?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does collision detection help determine?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Whether objects overlap or interact',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Whether objects overlap or interact');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The color palette',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The color palette');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The project name',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The project name');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The audio volume',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The audio volume');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a signal useful for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a signal useful for?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a signal useful for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Communicate events between nodes',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Communicate events between nodes');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace all scripts',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace all scripts');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store passwords',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store passwords');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compile textures only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compile textures only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why separate game states?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why separate game states?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why separate game states?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Manage menus, playing, pause, and game over',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Manage menus, playing, pause, and game over');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase sprite size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase sprite size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove testing',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove testing');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid input',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid input');
SET @course_slug := 'game-development';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Prototype a Game with Core Mechanics and Feedback. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Prototype a Game with Core Mechanics and Feedback' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Prototype a Game with Core Mechanics and Feedback','Define a core gameplay loop, player goals, controls, challenge, feedback, and win/lose conditions. Build a small prototype and use playtesting to tune difficulty and clarity.\n\nKey concepts: core loop;mechanics;feedback;controls;difficulty;playtesting;iteration.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Prototype a Game with Core Mechanics and Feedback' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_32_game-development.pdf','uploads/lesson_materials/unit5_32_game-development.pdf','document',2669,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_32_game-development.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a core gameplay loop?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a core gameplay loop?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a core gameplay loop?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Repeated actions that drive play',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Repeated actions that drive play');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A game''s logo',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A game''s logo');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A store page',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A store page');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A soundtrack only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A soundtrack only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why provide player feedback?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why provide player feedback?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why provide player feedback?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Show the result of player actions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Show the result of player actions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide important state',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide important state');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delay every response',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delay every response');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove goals',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove goals');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a prototype test?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a prototype test?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a prototype test?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Test a key design assumption',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Test a key design assumption');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Finalize every asset',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Finalize every asset');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace the game engine',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace the game engine');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid user input',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid user input');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why playtest with others?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why playtest with others?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why playtest with others?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Observe usability and player understanding',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Observe usability and player understanding');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Collect only developer opinions',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Collect only developer opinions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Skip iteration',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Skip iteration');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee popularity',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee popularity');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is difficulty tuning?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is difficulty tuning?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is difficulty tuning?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Adjust challenge to player skill and goals',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Adjust challenge to player skill and goals');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Randomize all values',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Randomize all values');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove progression',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove progression');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Add unrelated mechanics',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Add unrelated mechanics');
SET @course_slug := 'unity-game-development';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Create a Unity Scene with Components and Physics. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Create a Unity Scene with Components and Physics' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Create a Unity Scene with Components and Physics','Organize GameObjects and components, attach scripts, use transforms and colliders, configure Rigidbody behavior, and manage prefabs and scenes. Test physics interactions and keep scripts focused.\n\nKey concepts: GameObject;component;Transform;Collider;Rigidbody;Prefab;scene;C#.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Create a Unity Scene with Components and Physics' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_58_unity-game-development.pdf','uploads/lesson_materials/unit5_58_unity-game-development.pdf','document',2684,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_58_unity-game-development.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a GameObject?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a GameObject?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a GameObject?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'An entity in a Unity scene',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='An entity in a Unity scene');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A C# namespace',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A C# namespace');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A texture format',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A texture format');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a component provide?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does a component provide?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does a component provide?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reusable behavior or data',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reusable behavior or data');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A separate operating system',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A separate operating system');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A video file',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A video file');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A network port',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A network port');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does Transform control?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does Transform control?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does Transform control?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Position, rotation, and scale',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Position, rotation, and scale');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only audio',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only audio');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only lighting',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only lighting');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only scripts',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only scripts');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a prefab?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use a prefab?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a prefab?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reuse configured objects consistently',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reuse configured objects consistently');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store passwords',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store passwords');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace source control',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace source control');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a web server',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a web server');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a Collider for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a Collider for?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a Collider for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Define a shape for collision interactions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Define a shape for collision interactions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Render text',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Render text');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compress assets',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compress assets');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Manage user accounts',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Manage user accounts');
SET @course_slug := 'search-engine-optimization';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Improve Technical and On-Page SEO. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Improve Technical and On-Page SEO' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Improve Technical and On-Page SEO','Research search intent, organize page titles and headings, write useful content, improve crawlability, add descriptive links, optimize performance, and measure organic search outcomes without deceptive tactics.\n\nKey concepts: search intent;title tags;headings;internal links;crawlability;indexing;Core Web Vitals;Search Console.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Improve Technical and On-Page SEO' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_60_search-engine-optimization.pdf','uploads/lesson_materials/unit5_60_search-engine-optimization.pdf','document',2715,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_60_search-engine-optimization.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is search intent?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is search intent?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is search intent?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The goal behind a search',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The goal behind a search');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A domain extension',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A domain extension');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A page color',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A page color');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A keyword count only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A keyword count only');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why write a unique title tag?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why write a unique title tag?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why write a unique title tag?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Describe page topic clearly in results',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Describe page topic clearly in results');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Repeat keywords endlessly',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Repeat keywords endlessly');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide content',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide content');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Use unrelated titles',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Use unrelated titles');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an XML sitemap help with?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does an XML sitemap help with?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an XML sitemap help with?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Discover URLs on a site',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Discover URLs on a site');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee top ranking',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee top ranking');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace robots rules',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace robots rules');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Store passwords',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Store passwords');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why improve page speed?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why improve page speed?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why improve page speed?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Improve user experience and performance',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Improve user experience and performance');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase image dimensions',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase image dimensions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide content',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide content');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove navigation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove navigation');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should SEO measurement track?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should SEO measurement track?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should SEO measurement track?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Relevant impressions, clicks, rankings, and conversions',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Relevant impressions, clicks, rankings, and conversions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only social likes',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only social likes');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only page colors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only page colors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unrelated server logs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unrelated server logs');
SET @course_slug := 'social-media-marketing';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Plan a Social Content Calendar and Measure Engagement. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Plan a Social Content Calendar and Measure Engagement' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Plan a Social Content Calendar and Measure Engagement','Set channel goals, define audience and content pillars, schedule a balanced calendar, create accessible posts, moderate community interactions, and evaluate meaningful engagement and conversion metrics.\n\nKey concepts: content pillars;calendar;reach;engagement;CTR;community moderation;accessibility;analytics.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Plan a Social Content Calendar and Measure Engagement' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_61_social-media-marketing.pdf','uploads/lesson_materials/unit5_61_social-media-marketing.pdf','document',2708,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_61_social-media-marketing.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a content pillar?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a content pillar?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a content pillar?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A recurring theme for content',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A recurring theme for content');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A billing address',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A billing address');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A password',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A password');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A one-time error',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A one-time error');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does reach measure?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does reach measure?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does reach measure?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unique people exposed to content',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unique people exposed to content');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Number of drafts',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Number of drafts');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Total file size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Total file size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only comments',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only comments');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does engagement rate help assess?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does engagement rate help assess?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does engagement rate help assess?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Interaction relative to an audience or exposure measure',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Interaction relative to an audience or exposure measure');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Server uptime',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Server uptime');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Image resolution',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Image resolution');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Email bounce rate',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Email bounce rate');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why include alt text?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why include alt text?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why include alt text?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Make visual content more accessible',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Make visual content more accessible');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Improve keyword stuffing',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Improve keyword stuffing');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide captions',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide captions');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase post length',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase post length');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a content calendar coordinate?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should a content calendar coordinate?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should a content calendar coordinate?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Topics, formats, owners, and publishing dates',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Topics, formats, owners, and publishing dates');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only logo colors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only logo colors');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Personal passwords',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Personal passwords');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Unrelated sales invoices',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Unrelated sales invoices');
SET @course_slug := 'discrete-mathematics-computing';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Use Logic, Relations and Graphs to Model Systems. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Use Logic, Relations and Graphs to Model Systems' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Use Logic, Relations and Graphs to Model Systems','Represent statements with propositional logic, reason with truth tables, model relations and functions, and use graph terminology to describe networks, dependencies, and paths.\n\nKey concepts: logic;truth tables;implication;relations;functions;vertices;edges;paths.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Use Logic, Relations and Graphs to Model Systems' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_63_discrete-mathematics-for-computing.pdf','uploads/lesson_materials/unit5_63_discrete-mathematics-for-computing.pdf','document',2690,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_63_discrete-mathematics-for-computing.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does implication mean in logic?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does implication mean in logic?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does implication mean in logic?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'If P then Q',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='If P then Q');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'P and Q',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='P and Q');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'P or Q',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='P or Q');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Not P',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Not P');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is a conjunction true?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When is a conjunction true?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is a conjunction true?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When both statements are true',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When both statements are true');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When either is false',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When either is false');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Always',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Always');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Never',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Never');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a relation?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a relation?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a relation?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A set of ordered pairs connecting elements',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A set of ordered pairs connecting elements');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A single integer',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A single integer');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A programming loop',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A programming loop');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A chart',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A chart');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What are vertices and edges?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What are vertices and edges?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What are vertices and edges?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Nodes and connections',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Nodes and connections');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Rows and columns',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Rows and columns');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Files and folders',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Files and folders');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Pixels and colors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Pixels and colors');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a path?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a path?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a path?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A sequence of connected vertices',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A sequence of connected vertices');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A random set',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A random set');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A truth value',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A truth value');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database key',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database key');
SET @course_slug := 'statistics-for-data-literacy';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Interpret Data with Descriptive Statistics. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Interpret Data with Descriptive Statistics' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Interpret Data with Descriptive Statistics','Summarize a dataset using mean, median, mode, range, variance, and standard deviation. Explore distributions, outliers, sampling, correlation, and the difference between association and causation.\n\nKey concepts: mean;median;mode;range;standard deviation;outlier;sample;correlation.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Interpret Data with Descriptive Statistics' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_62_statistics-for-data-literacy.pdf','uploads/lesson_materials/unit5_62_statistics-for-data-literacy.pdf','document',2680,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_62_statistics-for-data-literacy.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the median?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is the median?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is the median?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The middle value after ordering',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The middle value after ordering');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The most frequent value',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The most frequent value');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The largest value',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The largest value');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The sum',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The sum');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which measure is sensitive to extreme values?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Which measure is sensitive to extreme values?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Which measure is sensitive to extreme values?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Mean',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Mean');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Median',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Median');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Mode',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Mode');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Minimum',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Minimum');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does standard deviation describe?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does standard deviation describe?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does standard deviation describe?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Spread around the mean',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Spread around the mean');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The sample size only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The sample size only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The maximum value',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The maximum value');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'The category names',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='The category names');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does correlation indicate?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does correlation indicate?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does correlation indicate?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Association between variables',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Association between variables');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Proof of causation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Proof of causation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A data type',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A data type');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A random assignment',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A random assignment');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a representative sample?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use a representative sample?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use a representative sample?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reduce selection bias and improve generalizability',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reduce selection bias and improve generalizability');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee perfect accuracy',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee perfect accuracy');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid data collection',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid data collection');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Remove all variation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Remove all variation');
SET @course_slug := 'android-app-development-basics';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Build an Android Screen with Lifecycle-Aware State. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build an Android Screen with Lifecycle-Aware State' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Build an Android Screen with Lifecycle-Aware State','Understand activities, layouts, resources, intents, permissions, and lifecycle callbacks. Build a simple screen, preserve state across configuration changes, and request only permissions the app needs.\n\nKey concepts: Activity;layout;resources;Intent;permissions;lifecycle;state;Android Studio.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Build an Android Screen with Lifecycle-Aware State' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_64_android-app-development-basics.pdf','uploads/lesson_materials/unit5_64_android-app-development-basics.pdf','document',2693,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_64_android-app-development-basics.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an Activity?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is an Activity?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is an Activity?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A screen-level app component',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A screen-level app component');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A database index',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A database index');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A CSS file',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A CSS file');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A network cable',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A network cable');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an Intent commonly do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does an Intent commonly do?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does an Intent commonly do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Request an action or pass information',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Request an action or pass information');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compress an image',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compress an image');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compile Kotlin only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compile Kotlin only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a password',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a password');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why understand lifecycle callbacks?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why understand lifecycle callbacks?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why understand lifecycle callbacks?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Manage state as an app moves between states',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Manage state as an app moves between states');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore recreation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore recreation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Keep all work in onPause',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Keep all work in onPause');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable rotation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable rotation');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When should an app request a permission?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When should an app request a permission?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When should an app request a permission?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When the feature needs it and with context',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When the feature needs it and with context');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'At first launch without explanation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='At first launch without explanation');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'For every sensor',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='For every sensor');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Never',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Never');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Where should reusable strings be stored?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Where should reusable strings be stored?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Where should reusable strings be stored?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'String resources',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='String resources');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hard-coded duplicated text only',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hard-coded duplicated text only');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A log file',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A log file');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A screenshot',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A screenshot');
SET @course_slug := 'cross-platform-apps-flutter';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Compose Responsive Flutter Interfaces. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Compose Responsive Flutter Interfaces' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Compose Responsive Flutter Interfaces','Build a widget tree, manage state, navigate between screens, adapt layouts to available space, and handle asynchronous data with loading, success, and error states.\n\nKey concepts: widgets;widget tree;StatelessWidget;StatefulWidget;setState;navigation;FutureBuilder;responsive layout.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Compose Responsive Flutter Interfaces' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_65_cross-platform-apps-with-flutter.pdf','uploads/lesson_materials/unit5_65_cross-platform-apps-with-flutter.pdf','document',2700,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_65_cross-platform-apps-with-flutter.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a widget in Flutter?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is a widget in Flutter?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is a widget in Flutter?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A building block of the interface',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A building block of the interface');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A SQL table',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A SQL table');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A device driver',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A device driver');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A server process',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A server process');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is StatefulWidget useful?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'When is StatefulWidget useful?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='When is StatefulWidget useful?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When the UI depends on mutable state',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When the UI depends on mutable state');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'When nothing changes',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='When nothing changes');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only for images',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only for images');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'To replace routes',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='To replace routes');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does setState do?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What does setState do?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What does setState do?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Request a rebuild after state changes',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Request a rebuild after state changes');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Save a PDF',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Save a PDF');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Install packages',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Install packages');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Create a database',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Create a database');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use responsive constraints?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use responsive constraints?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use responsive constraints?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Adapt layout to available screen space',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Adapt layout to available screen space');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Force one fixed width',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Force one fixed width');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide overflow',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide overflow');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Ignore orientation',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Ignore orientation');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should async UI display?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What should async UI display?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What should async UI display?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Loading, success, and error states',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Loading, success, and error states');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'A blank screen forever',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='A blank screen forever');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Only a spinner',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Only a spinner');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'No feedback',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='No feedback');
SET @course_slug := 'mobile-app-development';
SET @course_id := (SELECT id FROM courses WHERE slug=@course_slug ORDER BY id LIMIT 1);
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);
INSERT INTO course_units (course_id,title,description,sort_order)
SELECT @course_id,'Unit 5: Applied Practice','Course-specific capstone topic: Design a Secure Mobile App Data Flow. Includes a lesson, study guide and five-question assessment.',5
WHERE EXISTS (SELECT 1 FROM courses WHERE id=@course_id) AND @unit_id IS NULL;
SET @unit_id := (SELECT id FROM course_units WHERE course_id=@course_id AND title='Unit 5: Applied Practice' ORDER BY id LIMIT 1);

SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Design a Secure Mobile App Data Flow' ORDER BY id LIMIT 1);
INSERT INTO lessons (unit_id,title,content,video_url,sort_order)
SELECT @unit_id,'Design a Secure Mobile App Data Flow','Plan the flow between mobile UI, local storage, APIs, authentication, and backend services. Apply secure token handling, transport encryption, input validation, offline behavior, and privacy-conscious permissions.\n\nKey concepts: API;authentication;token storage;TLS;local storage;offline sync;permissions;validation.\n\nPractical activity: Create a small example or case study using these concepts. Document your objective, steps, result, limitations, and one improvement.','',1
WHERE @unit_id IS NOT NULL AND @lesson_id IS NULL;
SET @lesson_id := (SELECT id FROM lessons WHERE unit_id=@unit_id AND title='Design a Secure Mobile App Data Flow' ORDER BY id LIMIT 1);

INSERT INTO lesson_materials (lesson_id,title,original_name,file_path,file_type,file_size,sort_order)
SELECT @lesson_id,'Unit 5 Study Guide','unit5_39_mobile-app-development.pdf','uploads/lesson_materials/unit5_39_mobile-app-development.pdf','document',2702,1
WHERE @lesson_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM lesson_materials WHERE lesson_id=@lesson_id AND original_name='unit5_39_mobile-app-development.pdf');

SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);
INSERT INTO quizzes (unit_id,title,pass_mark)
SELECT @unit_id,'Unit 5 Knowledge Check',60
WHERE @unit_id IS NOT NULL AND @quiz_id IS NULL;
SET @quiz_id := (SELECT id FROM quizzes WHERE unit_id=@unit_id AND title='Unit 5 Knowledge Check' ORDER BY id LIMIT 1);


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use TLS for API traffic?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why use TLS for API traffic?',1,1
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why use TLS for API traffic?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Protect data in transit',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Protect data in transit');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Increase screen size',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Increase screen size');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Compress source code',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Compress source code');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace authentication',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace authentication');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Where should sensitive tokens be stored?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Where should sensitive tokens be stored?',1,2
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Where should sensitive tokens be stored?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Use platform-provided secure storage',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Use platform-provided secure storage');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Put tokens in public source',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Put tokens in public source');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Save in screenshots',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Save in screenshots');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Share in logs',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Share in logs');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is input validation for?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'What is input validation for?',1,3
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='What is input validation for?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reject invalid or unexpected data',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reject invalid or unexpected data');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Replace authorization',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Replace authorization');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Guarantee business logic',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Guarantee business logic');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Hide errors',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Hide errors');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why design offline states?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why design offline states?',1,4
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why design offline states?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Handle temporary network loss gracefully',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Handle temporary network loss gracefully');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Assume connectivity always',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Assume connectivity always');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Delete user data',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Delete user data');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Disable retries',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Disable retries');


SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why minimize permissions?' ORDER BY id LIMIT 1);
INSERT INTO quiz_questions (quiz_id,question_text,points,sort_order)
SELECT @quiz_id,'Why minimize permissions?',1,5
WHERE @quiz_id IS NOT NULL AND @question_id IS NULL;
SET @question_id := (SELECT id FROM quiz_questions WHERE quiz_id=@quiz_id AND question_text='Why minimize permissions?' ORDER BY id LIMIT 1);


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Reduce unnecessary access to user data',1
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Reduce unnecessary access to user data');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Request every permission',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Request every permission');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Avoid explaining use',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Avoid explaining use');


INSERT INTO quiz_options (question_id,option_text,is_correct)
SELECT @question_id,'Collect data by default',0
WHERE @question_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM quiz_options WHERE question_id=@question_id AND option_text='Collect data by default');


COMMIT;
-- 9. VERIFICATION


-- FINAL VERIFICATION: counts and catalogue status totals.
SELECT 'users' AS table_name, COUNT(*) AS row_count FROM users
UNION ALL SELECT 'courses', COUNT(*) FROM courses
UNION ALL SELECT 'course_units', COUNT(*) FROM course_units
UNION ALL SELECT 'lessons', COUNT(*) FROM lessons
UNION ALL SELECT 'lesson_materials', COUNT(*) FROM lesson_materials
UNION ALL SELECT 'quizzes', COUNT(*) FROM quizzes
UNION ALL SELECT 'quiz_questions', COUNT(*) FROM quiz_questions
UNION ALL SELECT 'quiz_options', COUNT(*) FROM quiz_options
UNION ALL SELECT 'enrollments', COUNT(*) FROM enrollments
UNION ALL SELECT 'lesson_progress', COUNT(*) FROM lesson_progress
UNION ALL SELECT 'quiz_attempts', COUNT(*) FROM quiz_attempts
UNION ALL SELECT 'quiz_responses', COUNT(*) FROM quiz_responses
UNION ALL SELECT 'certificates', COUNT(*) FROM certificates
UNION ALL SELECT 'course_results', COUNT(*) FROM course_results
UNION ALL SELECT 'audit_logs', COUNT(*) FROM audit_logs
UNION ALL SELECT 'user_sessions', COUNT(*) FROM user_sessions
UNION ALL SELECT 'notifications', COUNT(*) FROM notifications
UNION ALL SELECT 'course_resources', COUNT(*) FROM course_resources
UNION ALL SELECT 'instructor_assignments', COUNT(*) FROM instructor_assignments;

SELECT status, COUNT(*) AS course_count
FROM courses
GROUP BY status
ORDER BY FIELD(status,'published','coming_soon','draft');

SELECT id,title,slug,category,level,status
FROM courses
ORDER BY FIELD(status,'published','coming_soon','draft'),category,title;

-- Admin account is not created/promoted automatically.
-- After registering the intended administrator, run this manually:
-- UPDATE users SET role='admin' WHERE email='your-admin-email@example.com';
