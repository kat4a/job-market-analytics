-- Clean view: typed columns and fields derived from the raw text.
DROP VIEW IF EXISTS postings;
CREATE VIEW postings AS
SELECT
    job_id,
    DATE(date_seen)                                   AS date_seen,
    TRIM(company)                                     AS company,
    TRIM(title)                                       AS title,

    -- City: text before " (" in the LinkedIn location, e.g. "Milan (Hybrid)" -> "Milan"
    CASE WHEN location LIKE 'Greater Milan%' THEN 'Milan'
         ELSE TRIM(CASE WHEN INSTR(location, ' (') > 0
                        THEN SUBSTR(location, 1, INSTR(location, ' (') - 1)
                        ELSE location END)
    END                                               AS city,

    -- Work mode: from the extracted field if present, otherwise from the location label
    CASE
        WHEN LOWER(work_mode) IN ('on-site', 'hybrid', 'remote') THEN LOWER(work_mode)
        WHEN location LIKE '%(Remote)%'  THEN 'remote'
        WHEN location LIKE '%(Hybrid)%'  THEN 'hybrid'
        WHEN location LIKE '%(On-site)%' THEN 'on-site'
        ELSE 'not stated'
    END                                               AS work_mode,

    -- Role family from keywords in the title (order matters: first match wins)
    CASE
        WHEN LOWER(title) LIKE '%data scien%' OR LOWER(title) LIKE '%machine learning%'
          OR LOWER(title) LIKE '% ai %' OR LOWER(title) LIKE '%ai %' OR LOWER(title) LIKE '%quant%'
                                                      THEN 'Data science / ML / quant'
        WHEN LOWER(title) LIKE '%business intelligence%' OR LOWER(title) LIKE '% bi %'
          OR LOWER(title) LIKE '%reporting%'          THEN 'Business intelligence'
        WHEN LOWER(title) LIKE '%data engineer%' OR LOWER(title) LIKE '%master data%'
                                                      THEN 'Data engineering'
        WHEN LOWER(title) LIKE '%risk%' OR LOWER(title) LIKE '%credit%' OR LOWER(title) LIKE '%crediti%'
          OR LOWER(title) LIKE '%aml%'                THEN 'Risk / credit'
        WHEN LOWER(title) LIKE '%clinical%' OR LOWER(title) LIKE '%health%' OR LOWER(title) LIKE '%medical%'
          OR LOWER(title) LIKE '%life science%'       THEN 'Health / clinical'
        WHEN LOWER(title) LIKE '%analyst%' OR LOWER(title) LIKE '%analytics%' OR LOWER(title) LIKE '%analysis%'
          OR LOWER(title) LIKE '%insight%'            THEN 'Data / business analysis'
        ELSE 'Other'
    END                                               AS role_family,

    -- Extracurricular / graduate-only flags from the title
    CASE WHEN LOWER(title) LIKE '%extracurricular%' OR LOWER(title) LIKE '%extra curriculare%'
              OR LOWER(title) LIKE '%extracurriculare%' THEN 1 ELSE 0 END AS extracurricular_in_title,
    CASE WHEN LOWER(title) LIKE '%graduate%' THEN 1 ELSE 0 END          AS graduate_in_title,

    -- Posting age in days when first seen, from "3 weeks ago", "Reposted 4 days ago", "10 hours ago".
    -- SQLite casts the leading number of a string, so "4 days ago" -> 4 once "reposted" is removed.
    CASE
        WHEN posted_ago_when_seen LIKE '%hour%'  THEN 0
        WHEN posted_ago_when_seen LIKE '%day%'   THEN 1  * CAST(LTRIM(REPLACE(LOWER(posted_ago_when_seen), 'reposted', '')) AS INTEGER)
        WHEN posted_ago_when_seen LIKE '%week%'  THEN 7  * CAST(LTRIM(REPLACE(LOWER(posted_ago_when_seen), 'reposted', '')) AS INTEGER)
        WHEN posted_ago_when_seen LIKE '%month%' THEN 30 * CAST(LTRIM(REPLACE(LOWER(posted_ago_when_seen), 'reposted', '')) AS INTEGER)
        ELSE NULL
    END                                               AS posted_days_ago,

    CAST(NULLIF(pay_eur_month, '') AS REAL)           AS pay_eur_month,
    NULLIF(priority, '')                              AS priority,

    -- Application status lives in the "Applications" tab (one place to update it);
    -- it is joined here by job_id. Postings that are not shortlisted have no status.
    a.app_status                                      AS status,
    CASE WHEN a.app_job_id IS NOT NULL THEN 1 ELSE 0 END AS shortlisted,
    CASE WHEN a.app_status IN ('Applied', 'Screening', 'Technical interview', 'Final interview',
                               'Offer', 'Rejected', 'No response') THEN 1 ELSE 0 END AS applied,
    -- "Date applied" is written as DD.MM.YYYY in the sheet
    DATE(SUBSTR(a.app_date_applied, 7, 4) || '-' || SUBSTR(a.app_date_applied, 4, 2) || '-'
         || SUBSTR(a.app_date_applied, 1, 2))          AS date_applied,
    CASE WHEN a.app_status IN ('Screening', 'Technical interview', 'Final interview', 'Offer', 'Rejected')
         THEN a.app_status END                        AS response,
    NULLIF(tailoring_level, '')                       AS tailoring_level
FROM postings_raw
LEFT JOIN (SELECT * FROM applications_raw WHERE TRIM(app_job_id) <> '') a
       ON a.app_job_id = postings_raw.job_id;
