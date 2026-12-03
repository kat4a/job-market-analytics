# BI layer: SQL data model, data-quality tests and dashboard

This folder turns the postings collected by the pipeline into a small BI workflow:

1. **Load** three tracker exports (CSV) into SQLite tables, all fields as text (`sql/01_schema.sql`): `postings_raw` (with the 28 extracted fields), `screening_raw`, `applications_raw`. List fields such as required tools are also split into a long table `posting_terms` (one row per posting and term).
2. **Clean** with a SQL view `postings` (`sql/02_clean.sql`): one row per posting, joining the three layers on `job_id`. Typed dates and pay, city parsed from the LinkedIn location ("Milan, Lombardy (Hybrid)" → Milan), work mode from the posting text or else from LinkedIn's label, posting age in days parsed from text such as "Reposted 4 days ago", the LLM fields, my priority, and the application status.
3. **Test** data quality with SQL (`sql/03_data_quality_tests.sql`): 16 tests, each returning the rows that fail it. The build stops with an error if any test fails. Tests cover unique and numeric IDs, required fields, valid dates, every posting screened and with its fields filled, IDs in Screening and Applications that exist in the postings, the agreed priority scale and status values, extracted categories within the agreed lists, plausible internship pay, application dates consistent with the posting date, and posting-age parsing.
4. **Measure** with SQL (`sql/04_metrics.sql`): KPIs, postings by role family, domain, city, work mode, contract type and posting age, top required tools and methods, internship pay by role family, repeat employers, my application funnel, and applications by tailoring level.
5. **Report**: `python/build_db.py` saves every metric as CSV, renders an HTML dashboard (a full version for me and a public version without my application data), and writes a weekly report (`sql/05_weekly_report.sql`): new postings, my to-apply list, follow-ups due, funnel, and postings not screened yet.

```
python python/build_db.py data/
```

![Public dashboard](../figures/dashboard_public.png)

*First run, 2 December 2026: 73 postings from 58 companies.*

## Why the tests exist

On the first day of the project a set of fields was written to the wrong row of the sheet (the row of a different posting). It was caught by hand. The current tests check the consistency rules that such errors tend to break, for example an application date before the date the posting was seen, an application without a tailoring level, or a priority value outside the agreed scale. A test that cross-checks each row against the application log is planned.

Run of 3 December 2026: 99 postings, 99 screened, 99 extracted, 35 application rows; all 16 tests passed. A text search over the postings found 3 internships where the extraction missed a "rimborso spese" as pay; these were fixed by hand and the prompt was changed (see `docs/data_schema.md`).

## Next

- Measure the extraction against a hand-labelled sample, field by field.
- Rebuild the dashboard in Tableau once there are a few weeks of data.

The data stays in a private Google Sheet; `data/` is not published.
