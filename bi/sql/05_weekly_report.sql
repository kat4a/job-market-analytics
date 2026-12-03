-- Weekly report: what to act on after each export.
-- build_db.py prints each query (separated by "-- report: <name>") and saves it to out/weekly_report.txt.
-- Personal application data: the output stays local and is not published.

-- report: New postings in the last 7 days, by role family
SELECT role_family, COUNT(*) AS new_postings
FROM postings
WHERE date_seen >= DATE('now', '-7 days')
GROUP BY role_family
ORDER BY new_postings DESC;

-- report: To do: priority A, not applied yet (freshest first)
-- age_now = age when first seen + days since then
SELECT company, title, city,
       CAST(posted_days_ago + julianday('now') - julianday(date_seen) AS INTEGER) AS age_now_days
FROM postings
WHERE priority LIKE 'A%' AND applied = 0 AND COALESCE(status, '') NOT IN ('Dropped', 'Closed')
ORDER BY age_now_days IS NULL, age_now_days;  -- unknown age last

-- report: Follow up: applied 14+ days ago, no response yet
SELECT company, title, date_applied,
       CAST(julianday('now') - julianday(date_applied) AS INTEGER) AS days_waiting
FROM postings
WHERE applied = 1 AND response IS NULL
  AND date_applied <= DATE('now', '-14 days')
ORDER BY days_waiting DESC;

-- report: Funnel with conversion rates
SELECT COUNT(*)                                    AS seen,
       SUM(COALESCE(priority, '') LIKE 'A%')       AS priority_a,
       SUM(shortlisted)                            AS shortlisted,
       SUM(applied)                                AS applied,
       SUM(response IS NOT NULL)                   AS responses,
       ROUND(100.0 * SUM(response IS NOT NULL) / NULLIF(SUM(applied), 0), 1) AS pct_response
FROM postings;

-- report: Responses by tailoring level (meaningful after about 15-20 applications)
SELECT tailoring_level,
       COUNT(*)                  AS applications,
       SUM(response IS NOT NULL) AS responses
FROM postings
WHERE applied = 1
GROUP BY tailoring_level;

-- report: Pay by role family, internships only (with_pay = postings where pay is stated; lower end of the range)
SELECT role_family,
       COUNT(pay_min_eur_month)      AS with_pay,
       ROUND(AVG(pay_min_eur_month)) AS avg_pay_min_eur_month
FROM postings
WHERE contract_type NOT IN ('employment', 'apprenticeship')   -- internships only
GROUP BY role_family
HAVING COUNT(pay_min_eur_month) > 0
ORDER BY avg_pay_min_eur_month DESC;

-- report: Not screened yet (add a priority in the Screening tab)
SELECT job_id, company, title
FROM postings
WHERE priority IS NULL
ORDER BY date_seen;
