-- Metrics. build_db.py saves each query (separated by "-- metric: <name>") to out/<name>.csv
-- and uses them for the dashboard.

-- metric: kpis
SELECT
    COUNT(*)                                                     AS postings,
    COUNT(DISTINCT company)                                      AS companies,
    SUM(COALESCE(priority, '') LIKE 'A%')                        AS priority_a,
    SUM(shortlisted)                                             AS shortlisted,
    SUM(applied)                                                 AS applications,
    SUM(response IS NOT NULL)                                    AS responses,
    ROUND(100.0 * SUM(work_mode IN ('hybrid', 'remote')) / COUNT(*), 1) AS pct_hybrid_or_remote,
    ROUND(100.0 * SUM(italian_required IN ('basic', 'fluent', 'native')) / COUNT(*), 1) AS pct_italian_asked,
    ROUND(100.0 * SUM(posting_language = 'Italian') / COUNT(*), 1) AS pct_written_in_italian,
    ROUND(100.0 * SUM(genai_mentioned) / COUNT(*), 1)            AS pct_genai
FROM postings;

-- metric: by_role_family
SELECT role_family,
       COUNT(*)                                AS postings,
       SUM(COALESCE(priority, '') LIKE 'A%')   AS priority_a,
       SUM(applied)                            AS applications
FROM postings
GROUP BY role_family
ORDER BY postings DESC;

-- metric: by_domain
SELECT COALESCE(domain, 'not extracted') AS domain, COUNT(*) AS postings
FROM postings
GROUP BY 1
ORDER BY postings DESC;

-- metric: by_city
SELECT city, COUNT(*) AS postings
FROM postings
GROUP BY city
ORDER BY postings DESC;

-- metric: by_work_mode
SELECT work_mode, COUNT(*) AS postings
FROM postings
GROUP BY work_mode
ORDER BY postings DESC;

-- metric: by_contract_type
SELECT COALESCE(contract_type, 'not extracted') AS contract_type, COUNT(*) AS postings
FROM postings
GROUP BY 1
ORDER BY postings DESC;

-- metric: posting_age
SELECT CASE
           WHEN posted_days_ago IS NULL THEN '5 unknown'
           WHEN posted_days_ago <= 2   THEN '1 0-2 days'
           WHEN posted_days_ago <= 7   THEN '2 3-7 days'
           WHEN posted_days_ago <= 21  THEN '3 1-3 weeks'
           ELSE                             '4 over 3 weeks'
       END AS age_bucket,
       COUNT(*) AS postings
FROM postings
GROUP BY age_bucket
ORDER BY age_bucket;

-- metric: top_tools_required
SELECT term AS tool, COUNT(DISTINCT job_id) AS postings
FROM posting_terms
WHERE kind = 'tool_required'
GROUP BY term
ORDER BY postings DESC, term
LIMIT 15;

-- metric: top_methods
SELECT term AS method, COUNT(DISTINCT job_id) AS postings
FROM posting_terms
WHERE kind = 'method'
GROUP BY term
ORDER BY postings DESC, term
LIMIT 15;

-- metric: pay_by_role_family
SELECT role_family,
       COUNT(pay_min_eur_month)        AS with_pay,
       ROUND(AVG(pay_min_eur_month))   AS avg_pay_min,
       MIN(pay_min_eur_month)          AS lowest,
       MAX(pay_max_eur_month)          AS highest
FROM postings
WHERE contract_type NOT IN ('employment', 'apprenticeship')   -- internships only
GROUP BY role_family
HAVING COUNT(pay_min_eur_month) > 0
ORDER BY avg_pay_min DESC;

-- metric: top_companies
SELECT company, COUNT(*) AS postings
FROM postings
GROUP BY company
HAVING COUNT(*) > 1
ORDER BY postings DESC, company;

-- metric: funnel
SELECT 'Seen' AS stage, COUNT(*) AS n, 1 AS ord FROM postings
UNION ALL SELECT 'Priority A', SUM(COALESCE(priority, '') LIKE 'A%'), 2 FROM postings
UNION ALL SELECT 'Shortlisted', SUM(shortlisted), 3 FROM postings
UNION ALL SELECT 'Applied', SUM(applied), 4 FROM postings
UNION ALL SELECT 'Response', SUM(response IS NOT NULL), 5 FROM postings
ORDER BY ord;

-- metric: applications_by_tailoring
SELECT tailoring_level,
       COUNT(*)                      AS applications,
       SUM(response IS NOT NULL)     AS responses
FROM postings
WHERE applied = 1
GROUP BY tailoring_level;
