-- Data-quality tests. Each test returns the rows that FAIL it; an empty result means the test passes.
-- build_db.py runs every query separated by "-- test:" and reports pass/fail with the failing rows.

-- test: job_id is unique
SELECT job_id, COUNT(*) AS n FROM postings_raw GROUP BY job_id HAVING COUNT(*) > 1;

-- test: job_id is a numeric LinkedIn ID
SELECT job_id FROM postings_raw WHERE job_id = '' OR job_id GLOB '*[^0-9]*';

-- test: company, title and location are filled
SELECT job_id FROM postings_raw
WHERE TRIM(COALESCE(company, '')) = '' OR TRIM(COALESCE(title, '')) = '' OR TRIM(COALESCE(location, '')) = '';

-- test: date_seen is a valid date
SELECT job_id, date_seen FROM postings_raw WHERE DATE(date_seen) IS NULL;

-- test: an application has a date, and the date is not before the posting was seen
SELECT job_id, applied, date_applied, date_seen FROM postings
WHERE applied = 1 AND (date_applied IS NULL OR date_applied < date_seen);

-- test: a date_applied exists only for applied postings
SELECT job_id FROM postings WHERE applied = 0 AND date_applied IS NOT NULL;

-- test: priority uses the agreed scale (A, A-, B+, B, B-, C or skip)
SELECT job_id, priority FROM postings
WHERE priority IS NOT NULL AND priority NOT IN ('A', 'A-', 'B+', 'B', 'B-', 'C') AND priority NOT LIKE 'skip%';

-- test: pay is a plausible monthly internship amount (EUR 200-4000)
SELECT job_id, pay_eur_month FROM postings
WHERE pay_eur_month IS NOT NULL AND (pay_eur_month < 200 OR pay_eur_month > 4000);

-- test: tailoring level is recorded for every application
SELECT job_id FROM postings WHERE applied = 1 AND tailoring_level IS NULL;

-- test: posting age could be parsed whenever LinkedIn showed one
SELECT job_id, posted_ago_when_seen FROM postings_raw p JOIN postings c USING (job_id)
WHERE TRIM(COALESCE(p.posted_ago_when_seen, '')) <> '' AND c.posted_days_ago IS NULL;

-- test: Applications status uses the dropdown values
SELECT app_job_id, app_company, app_status FROM applications_raw
WHERE app_status NOT IN ('To apply', 'Applied', 'Screening', 'Technical interview', 'Final interview',
                         'Offer', 'Rejected', 'No response', 'Dropped', 'Closed');

-- test: every shortlisted job_id exists in the postings dataset (catches typos and rows written to the wrong place)
SELECT app_job_id, app_company, app_role FROM applications_raw
WHERE TRIM(app_job_id) <> '' AND app_job_id NOT IN (SELECT job_id FROM postings_raw);

-- test: a job_id appears only once in Applications
SELECT app_job_id, COUNT(*) AS n FROM applications_raw
WHERE TRIM(app_job_id) <> '' GROUP BY app_job_id HAVING COUNT(*) > 1;
