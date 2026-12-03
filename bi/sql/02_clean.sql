-- Clean view: one row per posting, with typed columns, joined with screening, applications and
-- the LLM-extracted fields. Every source is LEFT JOINed on job_id, so a posting that has not been
-- screened, shortlisted or extracted yet still appears (with NULLs).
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
        WHEN l.work_mode IN ('on-site', 'hybrid', 'remote') THEN l.work_mode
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

    -- Fields extracted by the LLM from the posting text
    l.job_id IS NOT NULL                              AS extracted,
    COALESCE(NULLIF(l.role_family, ''), 'not extracted') AS role_family,
    NULLIF(l.domain, '')                              AS domain,
    NULLIF(l.contract_type, '')                       AS contract_type,
    NULLIF(l.schedule, '')                            AS schedule,
    CAST(NULLIF(l.pay_min_eur_month, '') AS REAL)     AS pay_min_eur_month,
    CAST(NULLIF(l.pay_max_eur_month, '') AS REAL)     AS pay_max_eur_month,
    NULLIF(l.pay_basis, '')                           AS pay_basis,
    CAST(NULLIF(l.duration_months, '') AS REAL)       AS duration_months,
    NULLIF(l.eligibility, '')                         AS eligibility,
    NULLIF(l.degree_level, '')                        AS degree_level,
    NULLIF(l.italian_required, '')                    AS italian_required,
    -- Italian is effectively needed if the posting asks for it or is written only in Italian
    CASE WHEN l.italian_required IN ('basic', 'fluent', 'native') THEN 1
         WHEN p.posting_language = 'Italian' THEN 1 ELSE 0 END AS italian_needed,
    CASE WHEN UPPER(l.uni_route_mentioned) = 'TRUE'    THEN 1 ELSE 0 END AS uni_route_mentioned,
    CASE WHEN UPPER(l.thesis_possible) = 'TRUE'        THEN 1 ELSE 0 END AS thesis_possible,
    CASE WHEN UPPER(l.hiring_after_mentioned) = 'TRUE' THEN 1 ELSE 0 END AS hiring_after_mentioned,
    CASE WHEN UPPER(l.genai_mentioned) = 'TRUE'        THEN 1 ELSE 0 END AS genai_mentioned,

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
LEFT JOIN (SELECT * FROM applications_raw WHERE TRIM(app_job_id) <> '') a ON a.app_job_id = p.job_id
LEFT JOIN llm_raw l ON l.job_id = p.job_id;
