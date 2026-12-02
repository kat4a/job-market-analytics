# Data schema

## `Postings dataset` (one row per posting)

| Column | Meaning |
|---|---|
| `job_id` | LinkedIn job ID (primary key) |
| `source` | Where the posting was found |
| `url` | Posting URL |
| `date_seen` | Date the posting was first collected |
| `posted_ago_when_seen` | Posting age shown by LinkedIn on that date |
| `applicants` | Applicant count as shown (e.g. "100+ clicked apply") |
| `company`, `title`, `location` | As shown in the posting |
| `work_mode` … `posting_language` | Structured fields filled at collection time (see below) |
| `fields_filled_by` | Who filled the structured fields and when (LLM during collection, or manual) |
| `priority` | My own fit rating (A / B / C or skip with a reason) |
| `applied`, `date_applied`, `cv_variant`, `cover_letter` | What I did |
| `response`, `response_date`, `max_stage`, `offer` | What happened |
| `notes` | Free text |
| `full_text` | Full posting text without company boilerplate |

Structured fields: `work_mode`, `contract_type`, `uni_route_mentioned`, `duration_months`, `start`, `pay_eur_month`, `meal_eur_day`, `italian_required`, `english_required`, `degree_required`, `required_skills`, `nice_to_have_skills`, `domain`, `company_size`, `posting_language`.

## `LLM extraction` (one row per posting processed by the Claude API)

| Column | Meaning |
|---|---|
| `job_id` | Key to `Postings dataset` |
| `model`, `extracted_at` | Model name and timestamp |
| `work_mode` | on-site / hybrid / remote / not stated |
| `contract_type` | curricular / extracurricular / either / not stated |
| `uni_route_mentioned` | TRUE if the text says the internship can go through the university |
| `duration_months`, `start` | As stated |
| `pay_eur_month`, `meal_eur_day` | Numbers, empty if not stated |
| `italian_required`, `english_required` | no / not listed / basic / fluent / native |
| `degree_required` | Short text |
| `required_skills`, `nice_to_have_skills` | Lists separated by "; " |
| `domain`, `role_family` | Short labels |
| `input_tokens`, `output_tokens`, `cost_usd` | Usage and cost of the call |
| `raw_json` | Raw model output, kept for auditing |

Having two extractions of the same fields (one made during collection, one by the API) plus a hand-labelled sample makes it possible to measure agreement between them.
