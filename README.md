# Job-market analytics for my own internship search

A small end-to-end data project built on my own search for a data-science internship in Italy (2026–2027).

Every week new internship postings are collected, the full text of each posting is sent to an LLM (Claude API) to extract structured fields, and a summary is sent to me in Telegram. Alongside the postings I record what I did (applied or not, which CV) and what happened (response, interview, offer). The goal is to describe the market for data internships in Milan and Bologna and, once enough applications have an outcome, to model which applications get a response.

**Status:** data collection, LLM extraction and a first SQL data model with a dashboard (`bi/`) running since December 2026. Evaluation of the extraction and modelling are planned (see Roadmap).

## Pipeline

```
LinkedIn postings (weekly)
        │  saved with full text
        ▼
Google Sheet "Postings dataset" ──► Apps Script: extractNewPostings()
        │                                 │  Claude API (Haiku), JSON output
        │                                 ▼
        │                        "LLM extraction" tab (one row per posting,
        │                         with token counts and cost)
        ▼
"Applications" tab (my actions and outcomes)
        │
        └──► Apps Script: sendWeeklyStats() ──► Telegram bot (weekly summary)
```

- **Where it runs:** Google Apps Script bound to the sheet, on time-based triggers: extraction every morning, weekly summary on Thursday evening (with an extraction pass right before it).
- **Secrets:** Telegram token, chat ID and Anthropic API key are stored in Script Properties, never in the code.
- **Cost:** each posting costs well under a cent to process with Claude Haiku; the weekly summary reports spend for the week and in total.

## Repository

| Path | What it is |
|---|---|
| `apps_script/Code.gs` | The whole pipeline: Claude API extraction, weekly statistics, Telegram messages, trigger setup |
| `docs/data_schema.md` | Columns of the postings dataset and of the LLM extraction table |
| `bi/` | BI layer: SQLite data model, SQL cleaning view, SQL data-quality tests, SQL metrics and an HTML dashboard ([details](bi/README.md)) |

The data itself is not in this repository: it stays in a private Google Sheet because it includes my own application history.

## Extracted fields

For every posting the model returns one JSON object with: work mode, contract type (curricular / extracurricular), whether the university route is mentioned, duration, start, monthly pay, meal vouchers, Italian and English requirements, degree, required skills, nice-to-have skills, domain and role family. The prompt asks the model to use only what the text says and to return "not stated" or null otherwise.

## Roadmap

1. **Evaluate the extraction.** Label a sample of postings by hand and measure, field by field, how often the model agrees, and where it fails (for example, LinkedIn shows "On-site" in the header while the posting text says nothing about work mode).
2. **Describe the market.** First version done in `bi/` (SQL metrics and dashboard by role family, city, work mode and posting age). Next: required skills, Italian requirements and pay from the LLM fields; Tableau dashboard.
3. **Model responses.** Once applications have outcomes: which posting and application features are associated with getting a response (logistic regression with honest uncertainty; the sample will be small).
4. **Smaller fixes:** proper median for an even number of values, a synonym list to normalise skills ("Python 3" = "Python"), validation of the model's categorical values.

## Setup (to reuse)

1. In a Google Sheet with tabs `Postings dataset` (columns `job_id`, `date_seen`, `priority`, `full_text`, …) and `Applications` (columns `Status`, `Date applied`, …), open Extensions → Apps Script and paste `apps_script/Code.gs`.
2. Project Settings → Script Properties: add `TELEGRAM_TOKEN`, `TELEGRAM_CHAT_ID`, `ANTHROPIC_API_KEY`.
3. Run `testTelegram` and `testClaude` once (this also grants permissions), then `setupTriggers`.

## Tools

Google Sheets, Google Apps Script (JavaScript), Claude API, Telegram Bot API, SQL (SQLite), Python (matplotlib). Modelling will be done in R.
