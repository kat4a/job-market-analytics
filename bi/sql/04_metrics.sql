-- Metrics. build_db.py saves each query (separated by "-- metric: <name>") to out/<name>.csv
-- and uses them for the dashboard.

-- metric: kpis
SELECT
    COUNT(*)                                                     AS postings,
    COUNT(DISTINCT company)                                      AS companies,
    SUM(COALESCE(priority, '') LIKE 'A%')                                      AS priority_a,
    SUM(applied)                                                 AS applications,
    SUM(response IS NOT NULL)                                    AS responses,
    ROUND(100.0 * SUM(work_mode IN ('hybrid', 'remote')) / COUNT(*), 1) AS pct_hybrid_or_remote
FROM postings;

-- metric: by_role_family
SELECT role_family,
       COUNT(*)                       AS postings,
       SUM(COALESCE(priority, '') LIKE 'A%')        AS priority_a,
       SUM(applied)                   AS applications
FROM postings
GROUP BY role_family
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
