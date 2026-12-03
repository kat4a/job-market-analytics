-- Clean view: one row per posting, with typed columns, joined with screening and applications.
-- Both are LEFT JOINed on job_id, so a posting that has not been screened or shortlisted yet
-- still appears (with NULLs). The structured fields live in the postings table itself.
DROP VIEW IF EXISTS postings;
CREATE VIEW postings AS
SELECT
    p.job_id,
    DATE(p.date_seen)                                 AS date_seen,
    TRIM(p.company)                                   AS company,
    TRIM(p.title)                                     AS title,

    -- City: text before " (" and before ",", e.g. "Milan, Lombardy (Hybrid)" -> "Milan"
    CASE WHEN p.location LIKE 'Greater Milan%' THEN 'Milan'
         ELSE (SELECT TRIM(CASE WHEN INSTR(x, ',') > 0 THEN SUBSTR(x, 1, INSTR(x, ',') - 1) ELSE x END)
               FROM (SELECT CASE WHEN INSTR(p.location, ' (') > 0
                                 THEN SUBSTR(p.location, 1, INSTR(p.location, ' (') - 1)
                                 ELSE p.location END AS x))
    END                                               AS city,

    -- Work mode: from the posting text if it says so, otherwise from LinkedIn's location label
    CASE
        WHEN p.work_mode IN ('on-site', 'hybrid', 'remote') THEN p.work_mode
        WHEN p.location LIKE '%(Remote)%'  THEN 'remote'
        WHEN p.location LIKE '%(Hybrid)%'  THEN 'hybrid'
        WHEN p.location LIKE '%(On-site)%' THEN 'on-site'
        ELSE 'not stated'
    END                                               AS work_mode,

    -- Posting age in days when first seen, from "3 weeks ago", "Reposted 4 days ago", "10 hours ago".
    -- SQLite casts the leading number of a string, so "4 days ago" -> 4 once "reposted" is removed.
    CASE
        WHEN p.posted_ago_when_seen LIKE '%minute%' OR p.posted_ago_when_seen LIKE '%hour%' THEN 0
        WHEN p.posted_ago_when_seen LIKE '%day%'   THEN 1  * CAST(LTRIM(REPLACE(LOWER(p.posted_ago_when_seen), 'reposted', '')) AS INTEGER)
        WHEN p.posted_ago_when_seen LIKE '%week%'  THEN 7  * CAST(LTRIM(REPLACE(LOWER(p.posted_ago_when_seen), 'reposted', '')) AS INTEGER)
        WHEN p.posted_ago_when_seen LIKE '%month%' THEN 30 * CAST(LTRIM(REPLACE(LOWER(p.posted_ago_when_seen), 'reposted', '')) AS INTEGER)
        ELSE NULL
    END                                               AS posted_days_ago,
    CASE WHEN p.posted_ago_when_seen LIKE 'Reposted%' THEN 1 ELSE 0 END AS reposted,
    NULLIF(p.posting_language, '')                    AS posting_language,

    -- Fields read from the posting text by Claude
    TRIM(COALESCE(p.extracted_by, '')) <> ''          AS extracted,
    COALESCE(NULLIF(p.role_family, ''), 'not extracted') AS role_family,
    NULLIF(p.domain, '')                              AS domain,
    NULLIF(p.contract_type, '')                       AS contract_type,
    NULLIF(p.schedule, '')                            AS schedule,
    CAST(NULLIF(p.pay_min_eur_month, '') AS REAL)     AS pay_min_eur_month,
    CAST(NULLIF(p.pay_max_eur_month, '') AS REAL)     AS pay_max_eur_month,
    NULLIF(p.pay_basis, '')                           AS pay_basis,
    CAST(NULLIF(p.duration_months, '') AS REAL)       AS duration_months,
    NULLIF(p.eligibility, '')                         AS eligibility,
    NULLIF(p.degree_level, '')                        AS degree_level,
    NULLIF(p.italian_required, '')                    AS italian_required,
    -- Italian is effectively needed if the posting asks for it or is written only in Italian
    CASE WHEN p.italian_required IN ('basic', 'fluent', 'native') THEN 1
         WHEN p.posting_language = 'Italian' THEN 1 ELSE 0 END AS italian_needed,
    CASE WHEN UPPER(p.uni_route_mentioned) = 'TRUE'    THEN 1 ELSE 0 END AS uni_route_mentioned,
    CASE WHEN UPPER(p.thesis_possible) = 'TRUE'        THEN 1 ELSE 0 END AS thesis_possible,
    CASE WHEN UPPER(p.hiring_after_mentioned) = 'TRUE' THEN 1 ELSE 0 END AS hiring_after_mentioned,
    CASE WHEN UPPER(p.genai_mentioned) = 'TRUE'        THEN 1 ELSE 0 END AS genai_mentioned,

    -- Our screening of the posting
    NULLIF(s.priority, '')                            AS priority,
    NULLIF(s.reason, '')                              AS skip_reason,

    -- Application status lives in the "Applications" tab (one place to update it)
    a.app_status                                      AS status,
    CASE WHEN a.app_job_id IS NOT NULL THEN 1 ELSE 0 END AS shortlisted,
    CASE WHEN a.app_status IN ('Applied', 'Screening', 'Technical interview', 'Final interview',
                               'Offer', 'Rejected', 'No response') THEN 1 ELSE 0 END AS applied,
    -- "Date applied" is written as DD.MM.YYYY in the sheet
    DATE(SUBSTR(a.app_date_applied, 7, 4) || '-' || SUBSTR(a.app_date_applied, 4, 2) || '-'
         || SUBSTR(a.app_date_applied, 1, 2))          AS date_applied,
    CASE WHEN a.app_status IN ('Screening', 'Technical interview', 'Final interview', 'Offer', 'Rejected')
         THEN a.app_status END                        AS response,
    NULLIF(a.tailoring_level, '')                     AS tailoring_level
FROM postings_raw p
LEFT JOIN screening_raw s ON s.job_id = p.job_id
LEFT JOIN (SELECT * FROM applications_raw WHERE TRIM(app_job_id) <> '') a ON a.app_job_id = p.job_id;
