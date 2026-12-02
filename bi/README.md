# BI layer: SQL data model, data-quality tests and dashboard

This folder turns the postings collected by the pipeline into a small BI workflow:

1. **Load** the tracker export (CSV) into a SQLite table `postings_raw`, all fields as text.
2. **Clean** with a SQL view `postings` (`sql/02_clean.sql`): typed dates and pay, city parsed from the LinkedIn location, work mode, role family from title keywords, posting age in days parsed from text such as "Reposted 4 days ago".
3. **Test** data quality with SQL (`sql/03_data_quality_tests.sql`): each test returns the rows that fail it. The build stops with an error if any test fails. Tests cover unique and numeric IDs, required fields, valid dates, application dates consistent with the posting date, an agreed priority scale, plausible pay values, and posting-age parsing.
4. **Measure** with SQL (`sql/04_metrics.sql`): KPIs, postings by role family, city, work mode and posting age, repeat employers, my application funnel, and applications by tailoring level.
5. **Report**: `python/build_db.py` saves every metric as CSV and renders an HTML dashboard (a full version for me and a public version without my application data).

```
python python/build_db.py data/postings.csv
```

![Public dashboard](../figures/dashboard_public.png)

*First run, 2 December 2026: 73 postings from 58 companies; all 10 data-quality tests passed.*

## Why the tests exist

On the first day of the project a set of fields was written to the wrong row of the sheet (the row of a different posting). It was caught by hand. The current tests check the consistency rules that such errors tend to break, for example an application date before the date the posting was seen, an application without a tailoring level, or a priority value outside the agreed scale. A test that cross-checks each row against the application log is planned.

## Next

- Load the LLM-extracted fields (`LLM extraction` tab) as a second table and join on `job_id`, to report required skills, language requirements and pay across the market.
- Test agreement between the two extractions and against a hand-labelled sample.
- Rebuild the dashboard in Tableau once there are a few weeks of data.

The data stays in a private Google Sheet; `data/` is not published.
