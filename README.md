# Job-market analytics for my own internship search

A small end-to-end data project built on my own search for a data-science internship in Italy (2026–2027).

Every week new internship postings are collected, an LLM (Claude) reads the full text of each posting and fills 28 structured fields, and a summary is sent to me in Telegram. The data has three layers joined on `job_id`: the postings with their extracted fields, my decision about each posting (screening), and what I did and what happened (applications: CV and letter used, tailoring, response, interviews). The goal is to describe the market for data internships in Milan and Bologna and, once enough applications have an outcome, to model which applications get a response.

**Status:** data collection, LLM extraction and a first SQL data model with a dashboard (`bi/`) running since December 2026. Evaluation of the extraction and modelling are planned (see Roadmap).

## Pipeline

```
LinkedIn postings (weekly, collected by a scheduled Claude task)
        │  full text saved, 28 fields read from the text
        ▼
Google Sheet "Postings dataset" (one row per posting)
        ▼
"Screening" tab (my priority or skip, per posting)
        ▼
"Applications" tab (my actions and outcomes)
        │
        ├──► Apps Script: sendWeeklyStats() ──► Telegram bot (weekly summary)
        └──► CSV export ──► bi/ (SQLite model, tests, metrics, dashboard)
```

- **Where it runs:** collection and extraction run as a scheduled Claude task every Thursday morning; the weekly summary is Google Apps Script bound to the sheet, sent on Thursday evening.
- **Extraction, two ways:** the first 99 postings were processed through the Claude API from Apps Script (Haiku, JSON output, about $0.14 for all runs, cost logged per posting). Since then Claude fills the same fields by the same rules during the weekly collection, at no extra cost. The API path stays in `Code.gs` behind a switch (`USE_API`).
- **Secrets:** Telegram token, chat ID and Anthropic API key are stored in Script Properties, never in the code.

## Repository

| Path | What it is |
|---|---|
| `apps_script/Code.gs` | Weekly statistics and Telegram messages, the extraction prompt and field rules, and the optional Claude API extraction (`USE_API`) |
| `docs/data_schema.md` | The three tabs (postings with extracted fields, screening, applications), their columns, who fills the fields, and known extraction fixes |
| `bi/` | BI layer: SQLite data model, SQL cleaning view, SQL data-quality tests, SQL metrics and an HTML dashboard ([details](bi/README.md)) |

The data itself is not in this repository: it stays in a private Google Sheet because it includes my own application history.

## Extracted fields

For every posting Claude fills 28 fields: work mode and office days, schedule and hours, contract type (curricular / extracurricular / apprenticeship / employment), whether the university route, a thesis or a hire afterwards is mentioned, duration, start, deadline, monthly pay range (gross or net) and meal vouchers, eligibility, graduation window, degree level and fields, Italian and English requirements, required tools, nice-to-have tools, analytical methods, whether generative AI is mentioned, domain and role family. Domain and role family come from fixed lists, and tools use canonical names, so they can be counted. The rules ask the model to use only what the text says and to return "not stated" or null otherwise. Each row records who filled the fields and when.

## Roadmap

1. **Evaluate the extraction.** Label a sample of postings by hand and measure, field by field, how often the model agrees, and where it fails (for example, LinkedIn shows "On-site" in the header while the posting text says nothing about work mode).
2. **Describe the market.** Done in `bi/`: SQL metrics and dashboard by role family, domain, city, work mode, contract type and posting age, top required tools and methods, Italian and GenAI shares, pay by role family. Next: Tableau dashboard.
3. **Model responses.** Once applications have outcomes: which posting and application features are associated with getting a response (logistic regression with honest uncertainty; the sample will be small).
4. **Smaller fixes:** proper median for an even number of values, company size for the first 73 postings.

## Setup (to reuse)

1. In a Google Sheet with tabs `Postings dataset` (columns `job_id`, `date_seen`, the 28 fields, `extracted_by`, `extracted_on`, `full_text`, …), `Screening` (`job_id`, `priority`, …) and `Applications` (`Status`, `Date applied`, …), open Extensions → Apps Script and paste `apps_script/Code.gs`. To let Apps Script fill the fields through the API, set `USE_API = true`.
2. Project Settings → Script Properties: add `TELEGRAM_TOKEN`, `TELEGRAM_CHAT_ID`, `ANTHROPIC_API_KEY`.
3. Run `testTelegram` and `testClaude` once (this also grants permissions), then `setupTriggers`.

## Tools

Google Sheets, Google Apps Script (JavaScript), Claude API, Telegram Bot API, SQL (SQLite), Python (matplotlib). Modelling will be done in R.
