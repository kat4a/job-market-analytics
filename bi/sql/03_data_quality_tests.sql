-- Data-quality tests. Each test returns the rows that FAIL it; an empty result means the test passes.
-- build_db.py runs every query separated by "-- test:" and reports pass/fail with the failing rows.

-- test: job_id is unique in the postings dataset
SELECT job_id, COUNT(*) AS n FROM postings_raw GROUP BY job_id HAVING COUNT(*) > 1;

-- test: job_id is a numeric LinkedIn ID
SELECT job_id FROM postings_raw WHERE job_id = '' OR job_id GLOB '*[^0-9]*';

-- test: company, title and location are filled
SELECT job_id FROM postings_raw
WHERE TRIM(COALESCE(company, '')) = '' OR TRIM(COALESCE(title, '')) = '' OR TRIM(COALESCE(location, '')) = '';

-- test: date_seen is a valid date
SELECT job_id, date_seen FROM postings_raw WHERE DATE(date_seen) IS NULL;

-- test: posting age could be parsed whenever LinkedIn showed one
SELECT p.job_id, p.posted_ago_when_seen FROM postings_raw p JOIN postings c USING (job_id)
WHERE TRIM(COALESCE(p.posted_ago_when_seen, '')) <> '' AND c.posted_days_ago IS NULL;

-- test: every posting has been screened (a row in Screening with a priority)
SELECT p.job_id, p.company, p.title FROM postings_raw p
LEFT JOIN screening_raw s ON s.job_id = p.job_id
WHERE s.job_id IS NULL OR TRIM(COALESCE(s.priority, '')) = '';

-- test: Screening has no job_id that is missing from the postings dataset, and no duplicates
SELECT job_id, 'not in postings' AS problem FROM screening_raw WHERE job_id NOT IN (SELECT job_id FROM postings_raw)
UNION ALL
SELECT job_id, 'duplicate' FROM screening_raw GROUP BY job_id HAVING COUNT(*) > 1;

-- test: priority uses the agreed scale (A, A-, B+, B, B-, C or skip), and a skip has a reason
SELECT job_id, priority, reason FROM screening_raw
WHERE TRIM(COALESCE(priority, '')) <> ''
  AND (priority NOT IN ('A', 'A-', 'B+', 'B', 'B-', 'C', 'skip')
       OR (priority = 'skip' AND TRIM(COALESCE(reason, '')) = ''));

-- test: every posting has its structured fields filled (extracted_by is set)
SELECT job_id, company, title FROM postings_raw WHERE TRIM(COALESCE(extracted_by, '')) = '';

-- test: extracted categories use the agreed lists
SELECT job_id, role_family, domain, contract_type FROM postings_raw
WHERE role_family NOT IN ('data science/ML', 'data analysis', 'business intelligence/reporting', 'risk/quant/credit',
                          'data engineering', 'clinical/health data', 'consulting/strategy', 'finance/controlling',
                          'operations/supply chain', 'marketing/product analytics', 'other')
   OR domain NOT IN ('banking', 'insurance', 'asset management', 'fintech', 'consulting', 'healthcare/pharma/medtech',
                     'consumer goods/retail', 'fashion/luxury', 'tech/software', 'telecom/media', 'marketing/advertising',
                     'energy/utilities',
                     'manufacturing/industrial', 'automotive', 'logistics', 'public sector/education', 'other')
   OR contract_type NOT IN ('curricular', 'extracurricular', 'either', 'apprenticeship', 'employment', 'not stated');

-- test: internship pay is a plausible monthly amount (EUR 200-4000), and min <= max for every posting
-- (salaried jobs and graduate programmes that slip into the search can legitimately pay more)
SELECT job_id, contract_type, pay_min_eur_month, pay_max_eur_month FROM postings
WHERE (contract_type IN ('curricular', 'extracurricular', 'either')
       AND ((pay_min_eur_month IS NOT NULL AND (pay_min_eur_month < 200 OR pay_min_eur_month > 4000))
         OR (pay_max_eur_month IS NOT NULL AND (pay_max_eur_month < 200 OR pay_max_eur_month > 4000))))
   OR pay_min_eur_month > pay_max_eur_month;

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

-- test: an application has a date, and the date is not before the posting was seen
SELECT job_id, date_applied, date_seen FROM postings
WHERE applied = 1 AND (date_applied IS NULL OR date_applied < date_seen);

-- test: tailoring level is recorded for every application
SELECT job_id FROM postings WHERE applied = 1 AND tailoring_level IS NULL;
