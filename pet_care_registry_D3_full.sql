/* =====================================================================
   Pet Care & Adoption Registry
   CS351 - Fundamentals of Database Systems
   Deliverable 3 (A): SQL Scripts
   Target DBMS: MySQL 8.0.16 or later
   ===================================================================== */

DROP DATABASE IF EXISTS pet_care_registry;
CREATE DATABASE pet_care_registry
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE pet_care_registry;

/* =====================================================================
   PART 1: DATABASE CREATION (DDL)
   ===================================================================== */

-- USER_ACCOUNT
CREATE TABLE USER_ACCOUNT (
    user_id        INT           NOT NULL AUTO_INCREMENT,
    username       VARCHAR(50)   NOT NULL,
    password_hash  VARCHAR(255)  NOT NULL,
    email          VARCHAR(100)  NOT NULL,
    full_name      VARCHAR(100),
    role           VARCHAR(20)   NOT NULL,
    CONSTRAINT pk_user_account  PRIMARY KEY (user_id),
    CONSTRAINT uq_user_username UNIQUE (username),
    CONSTRAINT uq_user_email    UNIQUE (email),
    CONSTRAINT ck_user_role CHECK (role IN
        ('administrator','clinic_staff','veterinarian','shelter_staff','owner','adopter'))
) ENGINE=InnoDB;

-- OWNER
CREATE TABLE OWNER (
    owner_id    INT           NOT NULL AUTO_INCREMENT,
    first_name  VARCHAR(50)   NOT NULL,
    last_name   VARCHAR(50)   NOT NULL,
    phone       VARCHAR(20)   NOT NULL,
    email       VARCHAR(100),
    address     VARCHAR(200),
    user_id     INT           NULL,
    CONSTRAINT pk_owner      PRIMARY KEY (owner_id),
    CONSTRAINT uq_owner_user UNIQUE (user_id),
    CONSTRAINT fk_owner_user FOREIGN KEY (user_id)
        REFERENCES USER_ACCOUNT (user_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- CLINIC
CREATE TABLE CLINIC (
    clinic_id    INT           NOT NULL AUTO_INCREMENT,
    clinic_name  VARCHAR(100)  NOT NULL,
    address      VARCHAR(200)  NOT NULL,
    phone        VARCHAR(20),
    email        VARCHAR(100),
    CONSTRAINT pk_clinic PRIMARY KEY (clinic_id)
) ENGINE=InnoDB;

-- VETERINARIAN
CREATE TABLE VETERINARIAN (
    vet_id          INT          NOT NULL AUTO_INCREMENT,
    first_name      VARCHAR(50),
    last_name       VARCHAR(50),
    specialization  VARCHAR(100),
    license_no      VARCHAR(30),
    phone           VARCHAR(20),
    clinic_id       INT          NOT NULL,
    CONSTRAINT pk_vet        PRIMARY KEY (vet_id),
    CONSTRAINT uq_vet_license UNIQUE (license_no),
    CONSTRAINT fk_vet_clinic FOREIGN KEY (clinic_id)
        REFERENCES CLINIC (clinic_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- PET
CREATE TABLE PET (
    pet_id         INT           NOT NULL AUTO_INCREMENT,
    name           VARCHAR(50)   NOT NULL,
    species        VARCHAR(30)   NOT NULL,
    breed          VARCHAR(60),
    birth_date     DATE          NOT NULL,
    gender         VARCHAR(10),
    health_status  VARCHAR(50),
    owner_id       INT           NULL,
    CONSTRAINT pk_pet       PRIMARY KEY (pet_id),
    CONSTRAINT fk_pet_owner FOREIGN KEY (owner_id)
        REFERENCES OWNER (owner_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;
CREATE INDEX idx_pet_search ON PET (species, breed, health_status);   -- Supports search and filtering (FR7)

-- APPOINTMENT
CREATE TABLE APPOINTMENT (
    appointment_id  INT          NOT NULL AUTO_INCREMENT,
    appt_date       DATE         NOT NULL,
    start_time      TIME         NOT NULL,
    end_time        TIME         NOT NULL,
    reason          VARCHAR(200),
    status          VARCHAR(15)  NOT NULL DEFAULT 'scheduled',
    pet_id          INT          NOT NULL,
    vet_id          INT          NOT NULL,
    CONSTRAINT pk_appointment PRIMARY KEY (appointment_id),
    CONSTRAINT uq_appt_slot   UNIQUE (vet_id, appt_date, start_time),
    CONSTRAINT ck_appt_status CHECK (status IN ('scheduled','completed','cancelled')),
    CONSTRAINT ck_appt_time   CHECK (end_time > start_time),
    CONSTRAINT fk_appt_pet FOREIGN KEY (pet_id)
        REFERENCES PET (pet_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_appt_vet FOREIGN KEY (vet_id)
        REFERENCES VETERINARIAN (vet_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- VACCINATION
CREATE TABLE VACCINATION (
    vaccination_id       INT          NOT NULL AUTO_INCREMENT,
    vaccine_type         VARCHAR(60)  NOT NULL,
    administration_date  DATE         NOT NULL,
    next_due_date        DATE,
    pet_id               INT          NOT NULL,
    vet_id               INT          NOT NULL,
    CONSTRAINT pk_vaccination PRIMARY KEY (vaccination_id),
    CONSTRAINT ck_vacc_dates  CHECK (next_due_date IS NULL OR next_due_date >= administration_date),
    CONSTRAINT fk_vacc_pet FOREIGN KEY (pet_id)
        REFERENCES PET (pet_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_vacc_vet FOREIGN KEY (vet_id)
        REFERENCES VETERINARIAN (vet_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- MEDICAL_RECORD
CREATE TABLE MEDICAL_RECORD (
    record_id       INT          NOT NULL AUTO_INCREMENT,
    visit_date      DATE         NOT NULL,
    diagnosis       VARCHAR(200) NOT NULL,
    treatment       VARCHAR(300),
    visit_notes     TEXT,
    pet_id          INT          NOT NULL,
    vet_id          INT          NOT NULL,
    appointment_id  INT          NULL,
    CONSTRAINT pk_medical_record PRIMARY KEY (record_id),
    CONSTRAINT uq_record_appt    UNIQUE (appointment_id),
    CONSTRAINT fk_rec_pet  FOREIGN KEY (pet_id)
        REFERENCES PET (pet_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_rec_vet  FOREIGN KEY (vet_id)
        REFERENCES VETERINARIAN (vet_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_rec_appt FOREIGN KEY (appointment_id)
        REFERENCES APPOINTMENT (appointment_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ADOPTION_LISTING
CREATE TABLE ADOPTION_LISTING (
    listing_id       INT          NOT NULL AUTO_INCREMENT,
    listing_date     DATE         NOT NULL DEFAULT (CURRENT_DATE),
    description      VARCHAR(500),
    adoption_status  VARCHAR(15)  NOT NULL DEFAULT 'available',
    pet_id           INT          NOT NULL,
    created_by       INT          NOT NULL,
    CONSTRAINT pk_listing PRIMARY KEY (listing_id),
    CONSTRAINT ck_listing_status CHECK (adoption_status IN ('available','pending','adopted')),
    CONSTRAINT fk_listing_pet  FOREIGN KEY (pet_id)
        REFERENCES PET (pet_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_listing_user FOREIGN KEY (created_by)
        REFERENCES USER_ACCOUNT (user_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ADOPTION_APPLICATION
CREATE TABLE ADOPTION_APPLICATION (
    application_id    INT          NOT NULL AUTO_INCREMENT,
    application_date  DATE         NOT NULL DEFAULT (CURRENT_DATE),
    reason            VARCHAR(500),
    status            VARCHAR(15)  NOT NULL DEFAULT 'pending',
    review_date       DATE         NULL,
    listing_id        INT          NOT NULL,
    applicant_id      INT          NOT NULL,
    reviewed_by       INT          NULL,
    CONSTRAINT pk_application PRIMARY KEY (application_id),
    CONSTRAINT uq_app_listing_applicant UNIQUE (listing_id, applicant_id),
    CONSTRAINT ck_app_status CHECK (status IN ('pending','approved','rejected')),
    CONSTRAINT ck_app_review_date CHECK (review_date IS NULL OR review_date >= application_date),
    CONSTRAINT fk_app_listing   FOREIGN KEY (listing_id)
        REFERENCES ADOPTION_LISTING (listing_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_app_applicant FOREIGN KEY (applicant_id)
        REFERENCES USER_ACCOUNT (user_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_app_reviewer  FOREIGN KEY (reviewed_by)
        REFERENCES USER_ACCOUNT (user_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB;

/* ---------------------------------------------------------------------
   TRIGGERS: prevent overlapping appointments for the same veterinarian
   --------------------------------------------------------------------- */
DELIMITER $$

CREATE TRIGGER trg_appt_no_overlap_insert
BEFORE INSERT ON APPOINTMENT
FOR EACH ROW
BEGIN
    IF NEW.status <> 'cancelled' AND EXISTS (
        SELECT 1 FROM APPOINTMENT a
        WHERE a.vet_id    = NEW.vet_id
          AND a.appt_date = NEW.appt_date
          AND a.status   <> 'cancelled'
          AND NEW.start_time < a.end_time
          AND NEW.end_time   > a.start_time
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Overlapping appointment for this veterinarian';
    END IF;
END$$

CREATE TRIGGER trg_appt_no_overlap_update
BEFORE UPDATE ON APPOINTMENT
FOR EACH ROW
BEGIN
    IF NEW.status <> 'cancelled' AND EXISTS (
        SELECT 1 FROM APPOINTMENT a
        WHERE a.vet_id    = NEW.vet_id
          AND a.appt_date = NEW.appt_date
          AND a.status   <> 'cancelled'
          AND a.appointment_id <> NEW.appointment_id
          AND NEW.start_time < a.end_time
          AND NEW.end_time   > a.start_time
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Overlapping appointment for this veterinarian';
    END IF;
END$$

DELIMITER ;

/* =====================================================================
   PART 2: DATA POPULATION
   ===================================================================== */

-- USER_ACCOUNT
INSERT INTO USER_ACCOUNT (user_id, username, password_hash, email, full_name, role) VALUES
(1,  'admin_sara',      SHA2('Sara@2026',256),    'sara.alharbi@petregistry.sa',     'Sara Alharbi',      'administrator'),
(2,  'clinic_noura',    SHA2('Noura@2026',256),   'noura.alqahtani@petregistry.sa',  'Noura Alqahtani',   'clinic_staff'),
(3,  'dr_khalid',       SHA2('Khalid@2026',256),  'khalid.alotaibi@petregistry.sa',  'Khalid Alotaibi',   'veterinarian'),
(4,  'dr_lama',         SHA2('Lama@2026',256),    'lama.alshehri@petregistry.sa',    'Lama Alshehri',     'veterinarian'),
(5,  'shelter_faisal',  SHA2('Faisal@2026',256),  'faisal.aldosari@petregistry.sa',  'Faisal Aldosari',   'shelter_staff'),
(6,  'shelter_reem',    SHA2('Reem@2026',256),    'reem.almutairi@petregistry.sa',   'Reem Almutairi',    'shelter_staff'),
(7,  'owner_abdullah',  SHA2('Abdullah@2026',256),'abdullah.alghamdi@example.com',   'Abdullah Alghamdi', 'owner'),
(8,  'owner_maha',      SHA2('Maha@2026',256),    'maha.alzahrani@example.com',      'Maha Alzahrani',    'owner'),
(9,  'owner_yousef',    SHA2('Yousef@2026',256),  'yousef.alsubaie@example.com',     'Yousef Alsubaie',   'owner'),
(10, 'adopter_dana',    SHA2('Dana@2026',256),    'dana.alanazi@example.com',        'Dana Alanazi',      'adopter'),
(11, 'adopter_omar',    SHA2('Omar@2026',256),    'omar.alshammari@example.com',     'Omar Alshammari',   'adopter'),
(12, 'adopter_hind',    SHA2('Hind@2026',256),    'hind.alharthi@example.com',       'Hind Alharthi',     'adopter');

-- OWNER
INSERT INTO OWNER (owner_id, first_name, last_name, phone, email, address, user_id) VALUES
(1, 'Abdullah', 'Alghamdi', '0501234567', 'abdullah.alghamdi@example.com', 'Al Olaya, Riyadh',   7),
(2, 'Maha',     'Alzahrani','0502345678', 'maha.alzahrani@example.com',    'Al Malqa, Riyadh',   8),
(3, 'Yousef',   'Alsubaie', '0503456789', 'yousef.alsubaie@example.com',   'Al Khobar',          9),
(4, 'Lujain',   'Alrashid', '0504567890', 'lujain.alrashid@example.com',   'Al Hamra, Jeddah',   NULL),
(5, 'Turki',    'Alsaleh',  '0505678901', NULL,                            'Al Yasmin, Riyadh',  NULL);

-- CLINIC
INSERT INTO CLINIC (clinic_id, clinic_name, address, phone, email) VALUES
(1, 'Happy Paws Veterinary Clinic', 'King Fahd Road, Riyadh',        '0112345678', 'info@happypaws.sa'),
(2, 'Royal Vet Care',               'Tahlia Street, Jeddah',         '0126789012', 'contact@royalvet.sa'),
(3, 'Desert Pet Hospital',          'Prince Faisal Street, Dammam',  '0138901234', 'hello@desertpet.sa');

-- VETERINARIAN
INSERT INTO VETERINARIAN (vet_id, first_name, last_name, specialization, license_no, phone, clinic_id) VALUES
(1, 'Khalid', 'Alotaibi', 'Surgery',           'VET-1001', '0551110001', 1),
(2, 'Lama',   'Alshehri', 'Dermatology',       'VET-1002', '0551110002', 1),
(3, 'Ahmed',  'Alyami',   'General Practice',  'VET-1003', '0551110003', 2),
(4, 'Huda',   'Albalawi', 'Internal Medicine', 'VET-1004', '0551110004', 2),
(5, 'Majed',  'Alharbi',  'Exotic Animals',    'VET-1005', '0551110005', 3);

-- PET
INSERT INTO PET (pet_id, name, species, breed, birth_date, gender, health_status, owner_id) VALUES
(1,  'Luna',   'Cat',    'Persian',          '2021-03-14', 'Female', 'Healthy',         1),
(2,  'Max',    'Dog',    'German Shepherd',  '2020-07-02', 'Male',   'Healthy',         1),
(3,  'Coco',   'Cat',    'Siamese',          '2022-01-20', 'Female', 'Under Treatment', 2),
(4,  'Rocky',  'Dog',    'Golden Retriever', '2019-11-08', 'Male',   'Healthy',         3),
(5,  'Bella',  'Dog',    'Labrador',         '2023-05-17', 'Female', 'Healthy',         NULL),
(6,  'Kiwi',   'Bird',   'Cockatiel',        '2022-09-30', 'Male',   'Healthy',         5),
(7,  'Shadow', 'Cat',    'Domestic Shorthair','2024-02-11','Male',   'Healthy',         NULL),
(8,  'Daisy',  'Dog',    'Husky',            '2023-08-25', 'Female', 'Recovering',      NULL),
(9,  'Oreo',   'Cat',    'British Shorthair','2024-06-05', 'Male',   'Healthy',         NULL),
(10, 'Snow',   'Rabbit', 'Holland Lop',      '2024-10-12', 'Female', 'Healthy',         NULL);

-- APPOINTMENT
INSERT INTO APPOINTMENT (appointment_id, appt_date, start_time, end_time, reason, status, pet_id, vet_id) VALUES
(1,  '2026-10-05', '09:00:00', '09:30:00', 'Annual check-up',  'completed', 1, 1),
(2,  '2026-10-05', '09:30:00', '10:00:00', 'Skin allergy',     'completed', 3, 2),
(3,  '2026-10-12', '10:00:00', '10:45:00', 'Vaccination',      'completed', 2, 3),
(4,  '2026-10-20', '11:00:00', '11:30:00', 'Dental cleaning',  'completed', 4, 4),
(5,  '2026-11-03', '09:00:00', '09:30:00', 'Limping',          'completed', 8, 3),
(6,  '2026-11-10', '13:00:00', '13:30:00', 'Wing check',       'completed', 6, 5),
(7,  '2026-11-18', '10:00:00', '10:30:00', 'Follow-up',        'cancelled', 3, 2),
(8,  '2026-12-10', '09:00:00', '09:30:00', 'Annual check-up',  'scheduled', 5, 4),
(9,  '2026-12-12', '10:30:00', '11:00:00', 'Booster vaccine',  'scheduled', 7, 3),
(10, '2026-12-15', '14:00:00', '14:30:00', 'Follow-up',        'scheduled', 3, 2);

-- VACCINATION
INSERT INTO VACCINATION (vaccination_id, vaccine_type, administration_date, next_due_date, pet_id, vet_id) VALUES
(1,  'Rabies',      '2026-10-12', '2027-10-12', 2,  3),
(2,  'DHPP',        '2026-10-12', '2027-10-12', 2,  3),
(3,  'FVRCP',       '2025-11-01', '2026-11-01', 1,  1),
(4,  'Rabies',      '2025-12-01', '2026-12-01', 4,  4),
(5,  'Rabies',      '2026-03-10', '2027-03-10', 5,  3),
(6,  'FVRCP',       '2026-06-15', '2026-12-20', 7,  3),
(7,  'Bordetella',  '2026-01-20', '2026-12-15', 8,  3),
(8,  'Rabies',      '2026-05-05', '2027-05-05', 9,  5),
(9,  'Myxomatosis', '2026-02-14', '2027-02-14', 10, 5),
(10, 'FeLV',        '2026-04-22', '2026-12-22', 3,  2);

-- MEDICAL_RECORD
INSERT INTO MEDICAL_RECORD (record_id, visit_date, diagnosis, treatment, visit_notes, pet_id, vet_id, appointment_id) VALUES
(1, '2026-10-05', 'Healthy - routine exam',         'No treatment required',                  'Weight stable, coat in good condition.',          1, 1, 1),
(2, '2026-10-05', 'Allergic dermatitis',            'Antihistamine and medicated shampoo',    'Re-check in two weeks.',                          3, 2, 2),
(3, '2026-10-12', 'Healthy - pre-vaccination exam', 'Vaccines administered',                  'No adverse reaction observed.',                   2, 3, 3),
(4, '2026-10-20', 'Dental tartar',                  'Scaling and polishing',                  'Recommend dental chews.',                         4, 4, 4),
(5, '2026-11-03', 'Mild paw sprain',                'Rest and anti-inflammatory medication',  'Limit exercise for one week.',                    8, 3, 5),
(6, '2026-11-10', 'Stress-related feather plucking','Environmental enrichment',               'Add toys and increase out-of-cage time.',         6, 5, 6),
(7, '2026-09-15', 'Upper respiratory infection',    'Course of antibiotics',                  'Walk-in visit at the shelter.',                   7, 3, NULL),
(8, '2026-08-20', 'Intestinal parasites',           'Deworming treatment',                    'Walk-in visit; repeat stool test in one month.',  9, 5, NULL);

-- ADOPTION_LISTING
INSERT INTO ADOPTION_LISTING (listing_id, listing_date, description, adoption_status, pet_id, created_by) VALUES
(1, '2026-09-20', 'Shadow is a calm, affectionate shorthair cat.',        'available', 7,  5),
(2, '2026-10-01', 'Daisy is an energetic husky who needs an active home.','adopted',   8,  5),
(3, '2026-10-10', 'Oreo is a playful and friendly British Shorthair.',    'available', 9,  6),
(4, '2026-11-05', 'Snow is a gentle rabbit, good with children.',         'available', 10, 6),
(5, '2026-07-10', 'Bella is a friendly young Labrador.',                  'adopted',   5,  6);

-- ADOPTION_APPLICATION
INSERT INTO ADOPTION_APPLICATION (application_id, application_date, reason, status, review_date, listing_id, applicant_id, reviewed_by) VALUES
(1, '2026-09-25', 'I live in a quiet apartment and work from home.',  'pending',  NULL,         1, 10, NULL),
(2, '2026-09-28', 'We would like a companion for our children.',       'rejected', '2026-10-02',  1, 11, 5),
(3, '2026-10-05', 'I have a large garden and experience with huskies.','approved', '2026-10-09',  2, 12, 5),
(4, '2026-10-15', 'I have owned British Shorthair cats before.',       'pending',  NULL,         3, 10, NULL),
(5, '2026-11-08', 'Our family is ready for a pet rabbit.',             'pending',  NULL,         4, 11, NULL),
(6, '2026-11-12', 'I want a calm pet for my small apartment.',         'pending',  NULL,         4, 12, NULL),
(7, '2026-07-20', 'I am looking for a jogging partner.',               'approved', '2026-07-25',  5, 10, 6);

/* =====================================================================
   ROW COUNT VERIFICATION
   ===================================================================== */
SHOW TABLES;

SELECT 'USER_ACCOUNT' AS table_name, COUNT(*) AS row_count FROM USER_ACCOUNT
UNION ALL SELECT 'OWNER',                COUNT(*) FROM OWNER
UNION ALL SELECT 'CLINIC',               COUNT(*) FROM CLINIC
UNION ALL SELECT 'VETERINARIAN',         COUNT(*) FROM VETERINARIAN
UNION ALL SELECT 'PET',                  COUNT(*) FROM PET
UNION ALL SELECT 'APPOINTMENT',          COUNT(*) FROM APPOINTMENT
UNION ALL SELECT 'VACCINATION',          COUNT(*) FROM VACCINATION
UNION ALL SELECT 'MEDICAL_RECORD',       COUNT(*) FROM MEDICAL_RECORD
UNION ALL SELECT 'ADOPTION_LISTING',     COUNT(*) FROM ADOPTION_LISTING
UNION ALL SELECT 'ADOPTION_APPLICATION', COUNT(*) FROM ADOPTION_APPLICATION;


/* =====================================================================
   Pet Care & Adoption Registry
   CS351 - Fundamentals of Database Systems
   Deliverable 3 (B): Query Development
   Target DBMS: MySQL 8.0.16 or later
   Run this file AFTER Part A (pet_care_registry_D3A.sql).
   ---------------------------------------------------------------------
   Reference date used in date filters: 2026-12-05 (today, for the demo)
   Contents
     PART 3 : Queries per table (5+ queries and 2+ aggregate functions
              for each of the 10 tables)
     PART 4 : Views
     PART 5 : Set operations (UNION / UNION ALL, IN, NOT IN)
     PART 6 : Triggers (extra business rules) and trigger tests
   ===================================================================== */

USE pet_care_registry;

/* =====================================================================
   PART 3: QUERIES PER TABLE
   ===================================================================== */

/* ---------------------------------------------------------------------
   TABLE 1: USER_ACCOUNT
   --------------------------------------------------------------------- */

-- Q1.1  List all user accounts, sorted by role and then by username
SELECT user_id, username, full_name, role
FROM USER_ACCOUNT
ORDER BY role ASC, username ASC;

-- Q1.2  Show only staff accounts (clinic staff, vets, shelter staff)
SELECT username, full_name, role
FROM USER_ACCOUNT
WHERE role IN ('clinic_staff', 'veterinarian', 'shelter_staff');

-- Q1.3  Find public users (owners and adopters) whose email ends with @example.com
SELECT username, email, role
FROM USER_ACCOUNT
WHERE email LIKE '%@example.com'
ORDER BY username;

-- Q1.4  [AGGREGATE: COUNT] Number of users in each role
SELECT role, COUNT(*) AS number_of_users
FROM USER_ACCOUNT
GROUP BY role
ORDER BY number_of_users DESC;

-- Q1.5  [GROUP BY + HAVING] Roles that have at least 3 users
SELECT role, COUNT(*) AS number_of_users
FROM USER_ACCOUNT
GROUP BY role
HAVING COUNT(*) >= 3;

-- Q1.6  [INNER JOIN + AGGREGATE: COUNT, MAX] For each user who applied
--       to adopt, how many applications they sent and their latest one
SELECT u.username, u.full_name,
       COUNT(a.application_id) AS total_applications,
       MAX(a.application_date) AS last_application_date
FROM USER_ACCOUNT AS u
INNER JOIN ADOPTION_APPLICATION AS a ON u.user_id = a.applicant_id
GROUP BY u.user_id, u.username, u.full_name;

-- Q1.7  [LEFT OUTER JOIN] Owner and adopter accounts with their owner profile
--       (adopters have no owner profile, so their owner columns show NULL)
SELECT u.username, u.role, o.owner_id, o.phone
FROM USER_ACCOUNT AS u
LEFT JOIN OWNER AS o ON u.user_id = o.user_id
WHERE u.role IN ('owner', 'adopter');

-- Q1.8  [SUBQUERY + NOT IN] Users who never submitted an adoption application
SELECT username, role
FROM USER_ACCOUNT
WHERE user_id NOT IN (SELECT applicant_id FROM ADOPTION_APPLICATION);

/* ---------------------------------------------------------------------
   TABLE 2: OWNER
   --------------------------------------------------------------------- */

-- Q2.1  Owners who live in Riyadh, sorted by last name
SELECT first_name, last_name, phone, address
FROM OWNER
WHERE address LIKE '%Riyadh%'
ORDER BY last_name;

-- Q2.2  Owners with missing information (no email OR no login account)
SELECT owner_id, first_name, last_name, email, user_id
FROM OWNER
WHERE email IS NULL OR user_id IS NULL;

-- Q2.3  [AGGREGATE: COUNT] Total owners, owners with email, owners with an account
--       (COUNT(column) skips NULL values, COUNT(*) counts every row)
SELECT COUNT(*)       AS total_owners,
       COUNT(email)   AS owners_with_email,
       COUNT(user_id) AS owners_with_account
FROM OWNER;

-- Q2.4  [INNER JOIN] Each owner with the pets they own
SELECT o.first_name, o.last_name, p.name AS pet_name, p.species
FROM OWNER AS o
INNER JOIN PET AS p ON o.owner_id = p.owner_id
ORDER BY o.last_name, p.name;

-- Q2.5  [LEFT OUTER JOIN + AGGREGATE: COUNT, MIN] Every owner with number of pets
--       and the birth date of their oldest pet (owners with no pets show 0)
SELECT o.owner_id, o.first_name, o.last_name,
       COUNT(p.pet_id)   AS number_of_pets,
       MIN(p.birth_date) AS oldest_pet_birth_date
FROM OWNER AS o
LEFT JOIN PET AS p ON o.owner_id = p.owner_id
GROUP BY o.owner_id, o.first_name, o.last_name;

-- Q2.6  [GROUP BY + HAVING] Owners who own more than one pet
SELECT o.first_name, o.last_name, COUNT(p.pet_id) AS number_of_pets
FROM OWNER AS o
INNER JOIN PET AS p ON o.owner_id = p.owner_id
GROUP BY o.owner_id, o.first_name, o.last_name
HAVING COUNT(p.pet_id) > 1;

/* ---------------------------------------------------------------------
   TABLE 3: CLINIC
   --------------------------------------------------------------------- */

-- Q3.1  All clinics sorted alphabetically by name
SELECT clinic_name, address, phone
FROM CLINIC
ORDER BY clinic_name ASC;

-- Q3.2  Clinics located in Riyadh or Jeddah
SELECT clinic_name, address
FROM CLINIC
WHERE address LIKE '%Riyadh' OR address LIKE '%Jeddah';

-- Q3.3  [INNER JOIN] Each clinic with its veterinarians
SELECT c.clinic_name, v.first_name, v.last_name, v.specialization
FROM CLINIC AS c
INNER JOIN VETERINARIAN AS v ON c.clinic_id = v.clinic_id
ORDER BY c.clinic_name, v.last_name;

-- Q3.4  [LEFT OUTER JOIN + AGGREGATE: COUNT] Number of vets working in each clinic
SELECT c.clinic_name, COUNT(v.vet_id) AS number_of_vets
FROM CLINIC AS c
LEFT JOIN VETERINARIAN AS v ON c.clinic_id = v.clinic_id
GROUP BY c.clinic_id, c.clinic_name;

-- Q3.5  [REPORT FR8 + AGGREGATE: COUNT, MIN, MAX] Appointments by clinic
SELECT c.clinic_name,
       COUNT(a.appointment_id) AS total_appointments,
       MIN(a.appt_date)        AS first_appointment,
       MAX(a.appt_date)        AS last_appointment
FROM CLINIC AS c
INNER JOIN VETERINARIAN AS v ON c.clinic_id = v.clinic_id
INNER JOIN APPOINTMENT  AS a ON v.vet_id    = a.vet_id
GROUP BY c.clinic_id, c.clinic_name;

-- Q3.6  [GROUP BY + HAVING] Clinics with at least 2 completed appointments
SELECT c.clinic_name, COUNT(*) AS completed_appointments
FROM CLINIC AS c
INNER JOIN VETERINARIAN AS v ON c.clinic_id = v.clinic_id
INNER JOIN APPOINTMENT  AS a ON v.vet_id    = a.vet_id
WHERE a.status = 'completed'
GROUP BY c.clinic_id, c.clinic_name
HAVING COUNT(*) >= 2;

/* ---------------------------------------------------------------------
   TABLE 4: VETERINARIAN
   --------------------------------------------------------------------- */

-- Q4.1  All vets with column aliases, sorted by last name
SELECT first_name AS "First Name", last_name AS "Last Name",
       specialization AS "Specialization", license_no AS "License"
FROM VETERINARIAN
ORDER BY last_name;

-- Q4.2  Vets who work in clinic 2 OR who specialise in Surgery
SELECT first_name, last_name, specialization, clinic_id
FROM VETERINARIAN
WHERE clinic_id = 2 OR specialization = 'Surgery';

-- Q4.3  [INNER JOIN + AGGREGATE: COUNT] Workload: number of appointments per vet
SELECT v.first_name, v.last_name, COUNT(a.appointment_id) AS total_appointments
FROM VETERINARIAN AS v
INNER JOIN APPOINTMENT AS a ON v.vet_id = a.vet_id
GROUP BY v.vet_id, v.first_name, v.last_name
ORDER BY total_appointments DESC;

-- Q4.4  [LEFT OUTER JOIN + AGGREGATE: COUNT, MAX] Vaccinations given by every vet
--       and the date of the last one
SELECT v.first_name, v.last_name,
       COUNT(vc.vaccination_id)    AS vaccinations_given,
       MAX(vc.administration_date) AS last_vaccination_date
FROM VETERINARIAN AS v
LEFT JOIN VACCINATION AS vc ON v.vet_id = vc.vet_id
GROUP BY v.vet_id, v.first_name, v.last_name;

-- Q4.5  [WHERE + GROUP BY + HAVING] Vets with more than 2 appointments that are not cancelled
SELECT v.first_name, v.last_name, COUNT(*) AS active_appointments
FROM VETERINARIAN AS v
INNER JOIN APPOINTMENT AS a ON v.vet_id = a.vet_id
WHERE a.status <> 'cancelled'
GROUP BY v.vet_id, v.first_name, v.last_name
HAVING COUNT(*) > 2;

-- Q4.6  [SUBQUERY + NOT IN] Vets who have no scheduled (upcoming) appointment
SELECT first_name, last_name, specialization
FROM VETERINARIAN
WHERE vet_id NOT IN (SELECT vet_id FROM APPOINTMENT WHERE status = 'scheduled');

/* ---------------------------------------------------------------------
   TABLE 5: PET
   --------------------------------------------------------------------- */

-- Q5.1  [SEARCH FR7] Healthy dogs, youngest first
SELECT name, breed, birth_date, health_status
FROM PET
WHERE species = 'Dog' AND health_status = 'Healthy'
ORDER BY birth_date DESC;

-- Q5.2  Pets born between 2022 and 2023 (BETWEEN on dates)
SELECT name, species, birth_date
FROM PET
WHERE birth_date BETWEEN '2022-01-01' AND '2023-12-31'
ORDER BY birth_date;

-- Q5.3  Pets with no owner (shelter animals)
SELECT pet_id, name, species, breed
FROM PET
WHERE owner_id IS NULL;

-- Q5.4  [AGGREGATE: COUNT, MIN, MAX] Per species: number of pets,
--       oldest birth date and youngest birth date
SELECT species,
       COUNT(*)        AS number_of_pets,
       MIN(birth_date) AS oldest_birth_date,
       MAX(birth_date) AS youngest_birth_date
FROM PET
GROUP BY species
ORDER BY number_of_pets DESC;

-- Q5.5  [GROUP BY + HAVING] Species that have at least 2 healthy pets
SELECT species, COUNT(*) AS healthy_pets
FROM PET
WHERE health_status = 'Healthy'
GROUP BY species
HAVING COUNT(*) >= 2;

-- Q5.6  [LEFT OUTER JOIN] All pets with their owner's name (NULL = no owner)
SELECT p.name AS pet_name, p.species, o.first_name AS owner_first_name, o.last_name AS owner_last_name
FROM PET AS p
LEFT JOIN OWNER AS o ON p.owner_id = o.owner_id
ORDER BY p.pet_id;

-- Q5.7  [SUBQUERY + NOT IN] Pets that have never had an appointment
SELECT name, species
FROM PET
WHERE pet_id NOT IN (SELECT pet_id FROM APPOINTMENT);

/* ---------------------------------------------------------------------
   TABLE 6: APPOINTMENT
   --------------------------------------------------------------------- */

-- Q6.1  Upcoming scheduled appointments after the reference date, in time order
SELECT appointment_id, appt_date, start_time, end_time, reason
FROM APPOINTMENT
WHERE status = 'scheduled' AND appt_date > '2026-12-05'
ORDER BY appt_date, start_time;

-- Q6.2  [INNER JOIN, 3 tables] Full appointment details: pet name and vet name
SELECT a.appt_date, a.start_time, p.name AS pet_name,
       v.first_name AS vet_first_name, v.last_name AS vet_last_name,
       a.reason, a.status
FROM APPOINTMENT AS a
INNER JOIN PET          AS p ON a.pet_id = p.pet_id
INNER JOIN VETERINARIAN AS v ON a.vet_id = v.vet_id
ORDER BY a.appt_date;

-- Q6.3  [AGGREGATE: COUNT] Number of appointments in each status
SELECT status, COUNT(*) AS number_of_appointments
FROM APPOINTMENT
GROUP BY status;

-- Q6.4  [GROUP BY + HAVING + AGGREGATE: COUNT, MIN, MAX] Pets with more than
--       one appointment, with their first and last appointment dates
SELECT p.name AS pet_name,
       COUNT(*)         AS number_of_appointments,
       MIN(a.appt_date) AS first_visit,
       MAX(a.appt_date) AS last_visit
FROM APPOINTMENT AS a
INNER JOIN PET AS p ON a.pet_id = p.pet_id
GROUP BY p.pet_id, p.name
HAVING COUNT(*) > 1;

-- Q6.5  [LEFT OUTER JOIN] Every appointment with its medical-record diagnosis
--       (scheduled and cancelled appointments have no record, so NULL)
SELECT a.appointment_id, a.appt_date, a.status, m.diagnosis
FROM APPOINTMENT AS a
LEFT JOIN MEDICAL_RECORD AS m ON a.appointment_id = m.appointment_id
ORDER BY a.appointment_id;

-- Q6.6  Check-up and follow-up visits (pattern search on the reason)
SELECT appointment_id, appt_date, reason, status
FROM APPOINTMENT
WHERE reason LIKE '%check%' OR reason LIKE 'Follow%';

/* ---------------------------------------------------------------------
   TABLE 7: VACCINATION
   --------------------------------------------------------------------- */

-- Q7.1  [REPORT FR8 + INNER JOIN] Overdue vaccinations (due date already passed)
SELECT p.name AS pet_name, v.vaccine_type, v.next_due_date
FROM VACCINATION AS v
INNER JOIN PET AS p ON v.pet_id = p.pet_id
WHERE v.next_due_date < '2026-12-05'
ORDER BY v.next_due_date;

-- Q7.2  [REPORT FR8] Vaccinations due later this month (upcoming)
SELECT pet_id, vaccine_type, next_due_date
FROM VACCINATION
WHERE next_due_date BETWEEN '2026-12-05' AND '2026-12-31'
ORDER BY next_due_date;

-- Q7.3  [AGGREGATE: COUNT, MIN, MAX] How many times each vaccine type was given,
--       and the first and last time
SELECT vaccine_type,
       COUNT(*)                 AS times_given,
       MIN(administration_date) AS first_given,
       MAX(administration_date) AS last_given
FROM VACCINATION
GROUP BY vaccine_type
ORDER BY times_given DESC;

-- Q7.4  [GROUP BY + HAVING] Vaccine types given more than once
SELECT vaccine_type, COUNT(*) AS times_given
FROM VACCINATION
GROUP BY vaccine_type
HAVING COUNT(*) > 1;

-- Q7.5  [RIGHT OUTER JOIN] All pets with their vaccinations
--       (a pet with no vaccination still appears, with NULL vaccine columns)
SELECT p.name AS pet_name, p.species, v.vaccine_type, v.administration_date
FROM VACCINATION AS v
RIGHT JOIN PET AS p ON v.pet_id = p.pet_id
ORDER BY p.pet_id;

-- Q7.6  [SUBQUERY IN WHERE] Pets that received a Rabies vaccine
SELECT name, species
FROM PET
WHERE pet_id IN (SELECT pet_id FROM VACCINATION WHERE vaccine_type = 'Rabies');

/* ---------------------------------------------------------------------
   TABLE 8: MEDICAL_RECORD
   --------------------------------------------------------------------- */

-- Q8.1  Medical history of one pet (pet_id 3 = Coco), newest visit first
SELECT visit_date, diagnosis, treatment, visit_notes
FROM MEDICAL_RECORD
WHERE pet_id = 3
ORDER BY visit_date DESC;

-- Q8.2  Walk-in visits (records not linked to any appointment)
SELECT record_id, visit_date, diagnosis, pet_id
FROM MEDICAL_RECORD
WHERE appointment_id IS NULL;

-- Q8.3  [INNER JOIN, 3 tables] Which vet diagnosed what, for which pet
SELECT m.visit_date, p.name AS pet_name, v.last_name AS vet_last_name, m.diagnosis
FROM MEDICAL_RECORD AS m
INNER JOIN PET          AS p ON m.pet_id = p.pet_id
INNER JOIN VETERINARIAN AS v ON m.vet_id = v.vet_id
ORDER BY m.visit_date;

-- Q8.4  [AGGREGATE: COUNT, MIN, MAX] Medical records per species,
--       with the first and most recent visit
SELECT p.species,
       COUNT(m.record_id) AS number_of_records,
       MIN(m.visit_date)  AS first_visit,
       MAX(m.visit_date)  AS last_visit
FROM MEDICAL_RECORD AS m
INNER JOIN PET AS p ON m.pet_id = p.pet_id
GROUP BY p.species;

-- Q8.5  [GROUP BY + HAVING] Vets who wrote at least 2 medical records
SELECT v.first_name, v.last_name, COUNT(*) AS records_written
FROM MEDICAL_RECORD AS m
INNER JOIN VETERINARIAN AS v ON m.vet_id = v.vet_id
GROUP BY v.vet_id, v.first_name, v.last_name
HAVING COUNT(*) >= 2;

-- Q8.6  Records with a real health problem (diagnosis does NOT start with 'Healthy')
SELECT record_id, diagnosis, treatment
FROM MEDICAL_RECORD
WHERE diagnosis NOT LIKE 'Healthy%';

-- Q8.7  [SUBQUERY + IN] Medical records of pets that are listed for adoption
SELECT record_id, pet_id, visit_date, diagnosis
FROM MEDICAL_RECORD
WHERE pet_id IN (SELECT pet_id FROM ADOPTION_LISTING);

/* ---------------------------------------------------------------------
   TABLE 9: ADOPTION_LISTING
   --------------------------------------------------------------------- */

-- Q9.1  [INNER JOIN] Available pets for adoption, with pet details
SELECT l.listing_id, p.name AS pet_name, p.species, p.breed, l.listing_date, l.description
FROM ADOPTION_LISTING AS l
INNER JOIN PET AS p ON l.pet_id = p.pet_id
WHERE l.adoption_status = 'available'
ORDER BY l.listing_date;

-- Q9.2  [REPORT FR8 + AGGREGATE: COUNT] Number of listings in each status
--       (the 'adopted' row is the number of completed adoptions)
SELECT adoption_status, COUNT(*) AS number_of_listings
FROM ADOPTION_LISTING
GROUP BY adoption_status;

-- Q9.3  [INNER JOIN + AGGREGATE: COUNT, MIN] Listings created by each staff member
--       and the date of their first listing
SELECT u.full_name AS created_by,
       COUNT(l.listing_id) AS listings_created,
       MIN(l.listing_date) AS first_listing_date
FROM ADOPTION_LISTING AS l
INNER JOIN USER_ACCOUNT AS u ON l.created_by = u.user_id
GROUP BY u.user_id, u.full_name;

-- Q9.4  [LEFT OUTER JOIN + AGGREGATE: COUNT] Every listing with its number of applications
SELECT l.listing_id, p.name AS pet_name, l.adoption_status,
       COUNT(a.application_id) AS number_of_applications
FROM ADOPTION_LISTING AS l
INNER JOIN PET AS p ON l.pet_id = p.pet_id
LEFT JOIN ADOPTION_APPLICATION AS a ON l.listing_id = a.listing_id
GROUP BY l.listing_id, p.name, l.adoption_status;

-- Q9.5  [GROUP BY + HAVING] Popular listings (more than one application)
SELECT l.listing_id, COUNT(a.application_id) AS number_of_applications
FROM ADOPTION_LISTING AS l
INNER JOIN ADOPTION_APPLICATION AS a ON l.listing_id = a.listing_id
GROUP BY l.listing_id
HAVING COUNT(a.application_id) > 1;

-- Q9.6  Listings created during October 2026
SELECT listing_id, listing_date, adoption_status
FROM ADOPTION_LISTING
WHERE listing_date BETWEEN '2026-10-01' AND '2026-10-31';

-- Q9.7  [SUBQUERY + NOT IN] Pets that are NOT listed for adoption
SELECT pet_id, name, species
FROM PET
WHERE pet_id NOT IN (SELECT pet_id FROM ADOPTION_LISTING);

/* ---------------------------------------------------------------------
   TABLE 10: ADOPTION_APPLICATION
   --------------------------------------------------------------------- */

-- Q10.1  Pending applications, oldest first (waiting for review)
SELECT application_id, application_date, listing_id, applicant_id
FROM ADOPTION_APPLICATION
WHERE status = 'pending'
ORDER BY application_date ASC;

-- Q10.2  [INNER JOIN, 4 tables] Application details: applicant, pet and listing status
SELECT a.application_id, u.full_name AS applicant, p.name AS pet_name,
       a.status AS application_status, l.adoption_status AS listing_status
FROM ADOPTION_APPLICATION AS a
INNER JOIN USER_ACCOUNT     AS u ON a.applicant_id = u.user_id
INNER JOIN ADOPTION_LISTING AS l ON a.listing_id   = l.listing_id
INNER JOIN PET              AS p ON l.pet_id       = p.pet_id
ORDER BY a.application_id;

-- Q10.3  [LEFT OUTER JOIN] Applications with the name of the staff member who
--        reviewed them (pending applications have no reviewer, so NULL)
SELECT a.application_id, a.status, a.review_date, r.full_name AS reviewed_by
FROM ADOPTION_APPLICATION AS a
LEFT JOIN USER_ACCOUNT AS r ON a.reviewed_by = r.user_id
ORDER BY a.application_id;

-- Q10.4  [AGGREGATE: COUNT, MIN, MAX] Applications per status,
--        with the oldest and newest application date
SELECT status,
       COUNT(*)              AS number_of_applications,
       MIN(application_date) AS oldest,
       MAX(application_date) AS newest
FROM ADOPTION_APPLICATION
GROUP BY status;

-- Q10.5  [GROUP BY + HAVING] Applicants who applied more than twice
SELECT u.full_name, COUNT(*) AS number_of_applications
FROM ADOPTION_APPLICATION AS a
INNER JOIN USER_ACCOUNT AS u ON a.applicant_id = u.user_id
GROUP BY u.user_id, u.full_name
HAVING COUNT(*) > 2;

-- Q10.6  [SUBQUERY WITH GROUP BY + HAVING] Applications for listings that
--        have competition (more than one applicant)
SELECT application_id, listing_id, applicant_id, status
FROM ADOPTION_APPLICATION
WHERE listing_id IN (SELECT listing_id
                     FROM ADOPTION_APPLICATION
                     GROUP BY listing_id
                     HAVING COUNT(*) > 1)
ORDER BY listing_id;

-- Q10.7  [SUBQUERY IN FROM + AVG] Average number of applications per listing
SELECT AVG(app_count) AS avg_applications_per_listing
FROM (
    SELECT listing_id, COUNT(*) AS app_count
    FROM ADOPTION_APPLICATION
    GROUP BY listing_id
) AS per_listing;

/* =====================================================================
   PART 4: VIEWS
   ===================================================================== */

-- V1  Pet profile: every pet with its owner (LEFT JOIN keeps pets without owner)
CREATE VIEW vw_pet_profile AS
SELECT p.pet_id, p.name AS pet_name, p.species, p.breed, p.birth_date,
       p.gender, p.health_status,
       o.first_name AS owner_first_name, o.last_name AS owner_last_name, o.phone AS owner_phone
FROM PET AS p
LEFT JOIN OWNER AS o ON p.owner_id = o.owner_id;

-- Use V1: search cats through the view
SELECT pet_name, breed, health_status, owner_first_name
FROM vw_pet_profile
WHERE species = 'Cat';

-- V2  Vaccination schedule: pet, vaccine, due date and the vet who gave it
CREATE VIEW vw_vaccination_schedule AS
SELECT p.name AS pet_name, v.vaccine_type, v.administration_date, v.next_due_date,
       vt.first_name AS vet_first_name, vt.last_name AS vet_last_name
FROM VACCINATION AS v
INNER JOIN PET          AS p  ON v.pet_id = p.pet_id
INNER JOIN VETERINARIAN AS vt ON v.vet_id = vt.vet_id;

-- Use V2: vaccinations due before the end of 2026 (overdue + upcoming)
SELECT pet_name, vaccine_type, next_due_date
FROM vw_vaccination_schedule
WHERE next_due_date <= '2026-12-31'
ORDER BY next_due_date;

-- V3  Appointments by clinic (FR8)
CREATE VIEW vw_clinic_appointments AS
SELECT c.clinic_name, v.first_name AS vet_first_name, v.last_name AS vet_last_name,
       a.appointment_id, a.appt_date, a.start_time, a.status, p.name AS pet_name
FROM APPOINTMENT AS a
INNER JOIN VETERINARIAN AS v ON a.vet_id    = v.vet_id
INNER JOIN CLINIC       AS c ON v.clinic_id = c.clinic_id
INNER JOIN PET          AS p ON a.pet_id    = p.pet_id;

-- Use V3: count appointments per clinic and status, using the view
SELECT clinic_name, status, COUNT(*) AS number_of_appointments
FROM vw_clinic_appointments
GROUP BY clinic_name, status
ORDER BY clinic_name, status;

-- V4  Pets currently available for adoption (what adopters see)
CREATE VIEW vw_available_pets AS
SELECT l.listing_id, p.name AS pet_name, p.species, p.breed, p.gender,
       p.health_status, l.listing_date, l.description
FROM ADOPTION_LISTING AS l
INNER JOIN PET AS p ON l.pet_id = p.pet_id
WHERE l.adoption_status = 'available';

-- Use V4: available cats only
SELECT pet_name, breed, description
FROM vw_available_pets
WHERE species = 'Cat';

-- V5  Adoption application summary with applicant and pet names
CREATE VIEW vw_application_summary AS
SELECT a.application_id, a.application_date, a.status,
       u.full_name AS applicant, p.name AS pet_name, l.listing_id
FROM ADOPTION_APPLICATION AS a
INNER JOIN USER_ACCOUNT     AS u ON a.applicant_id = u.user_id
INNER JOIN ADOPTION_LISTING AS l ON a.listing_id   = l.listing_id
INNER JOIN PET              AS p ON l.pet_id       = p.pet_id;

-- Use V5: number of applications per pet, only pets with 2 or more
SELECT pet_name, COUNT(*) AS number_of_applications
FROM vw_application_summary
GROUP BY pet_name
HAVING COUNT(*) >= 2;

/* =====================================================================
   PART 5: SET OPERATIONS
   ===================================================================== */

-- S1  [UNION] One phone directory for owners, vets and clinics
SELECT first_name AS name, phone, 'Owner' AS contact_type FROM OWNER
UNION
SELECT first_name, phone, 'Veterinarian' FROM VETERINARIAN
UNION
SELECT clinic_name, phone, 'Clinic' FROM CLINIC
ORDER BY contact_type, name;

-- S2  [UNION ALL] Every pet_id that appears in vaccinations or medical records
--     (duplicates are kept, so a pet appears once for every row)
SELECT pet_id, 'Vaccination' AS source FROM VACCINATION
UNION ALL
SELECT pet_id, 'Medical record' FROM MEDICAL_RECORD
ORDER BY pet_id;

-- S3  [INTERSECT using IN] Pets that have BOTH a vaccination AND a medical record
SELECT pet_id, name
FROM PET
WHERE pet_id IN (SELECT pet_id FROM VACCINATION)
  AND pet_id IN (SELECT pet_id FROM MEDICAL_RECORD);

-- S4  [EXCEPT using NOT IN] Pets that have a vaccination but NO medical record
SELECT pet_id, name
FROM PET
WHERE pet_id IN (SELECT pet_id FROM VACCINATION)
  AND pet_id NOT IN (SELECT pet_id FROM MEDICAL_RECORD);

/* =====================================================================
   PART 6: TRIGGERS (extra business rules)
   Same structure as the overlap triggers in Part A.
   ===================================================================== */

DELIMITER $$

-- T1  Block an application for a pet that is already adopted (FR6)
CREATE TRIGGER trg_app_block_adopted_listing
BEFORE INSERT ON ADOPTION_APPLICATION
FOR EACH ROW
BEGIN
    IF EXISTS (
        SELECT 1 FROM ADOPTION_LISTING l
        WHERE l.listing_id = NEW.listing_id
          AND l.adoption_status = 'adopted'
    ) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'This pet has already been adopted';
    END IF;
END$$

-- T2  When an application is approved, mark its listing as adopted (FR5, FR6)
CREATE TRIGGER trg_app_approved_mark_adopted
AFTER UPDATE ON ADOPTION_APPLICATION
FOR EACH ROW
BEGIN
    IF NEW.status = 'approved' AND OLD.status <> 'approved' THEN
        UPDATE ADOPTION_LISTING
        SET adoption_status = 'adopted'
        WHERE listing_id = NEW.listing_id;
    END IF;
END$$

-- T3  When a medical record is linked to an appointment, mark it completed (FR4)
CREATE TRIGGER trg_record_complete_appointment
AFTER INSERT ON MEDICAL_RECORD
FOR EACH ROW
BEGIN
    IF NEW.appointment_id IS NOT NULL THEN
        UPDATE APPOINTMENT
        SET status = 'completed'
        WHERE appointment_id = NEW.appointment_id;
    END IF;
END$$

DELIMITER ;

/* ---------------------------------------------------------------------
   TRIGGER TESTS
   These change the sample data, so they come last.
   --------------------------------------------------------------------- */

-- Test T1: listing 2 (Daisy) is already adopted, so this INSERT is rejected
-- with 'This pet has already been adopted'. It is commented out because an
-- error stops the rest of the script. Remove the -- to try it.
-- INSERT INTO ADOPTION_APPLICATION (application_date, reason, listing_id, applicant_id)
-- VALUES ('2026-12-05', 'I love huskies.', 2, 10);

-- Test T2: approve Omar's application for Snow (application 5, listing 4)
SELECT listing_id, adoption_status FROM ADOPTION_LISTING WHERE listing_id = 4;   -- before: available
UPDATE ADOPTION_APPLICATION
SET status = 'approved', review_date = '2026-12-05', reviewed_by = 6
WHERE application_id = 5;
SELECT listing_id, adoption_status FROM ADOPTION_LISTING WHERE listing_id = 4;   -- after: adopted

-- Test T3: book a new appointment, then write its medical record
INSERT INTO APPOINTMENT (appointment_id, appt_date, start_time, end_time, reason, status, pet_id, vet_id)
VALUES (11, '2026-12-05', '15:00:00', '15:30:00', 'Skin re-check', 'scheduled', 3, 2);
SELECT appointment_id, status FROM APPOINTMENT WHERE appointment_id = 11;         -- before: scheduled
INSERT INTO MEDICAL_RECORD (visit_date, diagnosis, treatment, visit_notes, pet_id, vet_id, appointment_id)
VALUES ('2026-12-05', 'Allergic dermatitis - improving', 'Continue shampoo', 'Skin much better.', 3, 2, 11);
SELECT appointment_id, status FROM APPOINTMENT WHERE appointment_id = 11;         -- after: completed

SHOW TRIGGERS;
