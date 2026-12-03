-- Raw tables: one per tab of the tracker, loaded as-is (all text). Every table carries job_id,
-- the LinkedIn posting ID that links the tabs together.
--
--   postings_raw      "Postings dataset"  one row per posting seen: what the company publishes, plus the
--                                         structured fields Claude reads from the posting text
--   screening_raw     "Screening"         our quick assessment of every posting
--   applications_raw  "Applications"      the shortlist: status and what was done for each application

DROP TABLE IF EXISTS postings_raw;
CREATE TABLE postings_raw (
    job_id               TEXT,
    source               TEXT,
    date_seen            TEXT,
    posted_ago_when_seen TEXT,
    applicants           TEXT,
    company              TEXT,
    title                TEXT,
    location             TEXT,
    company_size         TEXT,
    posting_language     TEXT,
    -- structured fields read from the posting text (see docs/data_schema.md)
    work_mode               TEXT,
    schedule                TEXT,
    hours_per_week          TEXT,
    contract_type           TEXT,
    uni_route_mentioned     TEXT,
    thesis_possible         TEXT,
    hiring_after_mentioned  TEXT,
    duration_months         TEXT,
    application_deadline    TEXT,
    pay_min_eur_month       TEXT,
    pay_max_eur_month       TEXT,
    pay_basis               TEXT,
    meal_eur_day            TEXT,
    eligibility             TEXT,
    degree_level            TEXT,
    degree_fields           TEXT,
    italian_required        TEXT,
    english_required        TEXT,
    tools_required          TEXT,
    tools_nice              TEXT,
    methods                 TEXT,
    genai_mentioned         TEXT,
    domain                  TEXT,
    role_family             TEXT,
    extracted_by            TEXT,
    extracted_on            TEXT
);

DROP TABLE IF EXISTS screening_raw;
CREATE TABLE screening_raw (
    job_id       TEXT,
    priority     TEXT,
    reason       TEXT,
    screened_on  TEXT,
    source       TEXT
);

DROP TABLE IF EXISTS applications_raw;
CREATE TABLE applications_raw (
    app_job_id        TEXT,
    app_company       TEXT,
    app_role          TEXT,
    app_status        TEXT,
    app_date_applied  TEXT,
    tailoring_level   TEXT,
    time_spent_min    TEXT
);

-- Long table built by build_db.py from the "; "-separated lists in postings_raw:
-- one row per posting and tool or method, so they can be counted with GROUP BY.
DROP TABLE IF EXISTS posting_terms;
CREATE TABLE posting_terms (
    job_id  TEXT,
    kind    TEXT,   -- tool_required | tool_nice | method | degree_field
    term    TEXT
);
