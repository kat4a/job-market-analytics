# Data schema

The tracker is a Google Sheet with three layers, joined on `job_id`:

1. **Postings dataset**: what the company published. I add nothing here.
2. **Screening**: my decision about each posting (priority, or skip with a reason).
3. **Applications**: what I did and what happened, only for postings I apply to.

A fourth tab, **LLM extraction**, holds structured fields that the Claude API extracts from the posting text. It is the single source for posting fields such as pay, contract type and language requirements.

## `Postings dataset` (one row per posting, company data only)

| Column | Meaning |
|---|---|
| `job_id` | LinkedIn job ID (primary key) |
| `source` | Where the posting was found |
| `url` | Posting URL |
| `date_seen` | Date the posting was first collected |
| `posted_ago_when_seen` | Posting age shown by LinkedIn on that date ("2 weeks ago", "Reposted 4 days ago") |
| `applicants` | Applicant count as shown |
| `company`, `title`, `location` | As shown in the posting |
| `company_size` | As shown on LinkedIn, if collected |
| `posting_language` | Language of the posting text |
| `notes` | Collection notes (e.g. "closed when checked") |
| `full_text` | Full posting text |

## `Screening` (one row per posting)

| Column | Meaning |
|---|---|
| `job_id` | Key to `Postings dataset` |
| `company`, `title` | Looked up from `Postings dataset` by a formula, for reading only |
| `priority` | A, A-, B+, B, B-, C or skip |
| `reason` | Why (required for skip) |
| `screened_on` | Date of the decision |
| `source` | Who screened: me, or Claude for my review |

## `Applications` (one row per posting I apply to or plan to)

| Column | Meaning |
|---|---|
| `job_id` | Key to `Postings dataset` |
| `Company` … `Permit check` | Role, city, link, pay, deadline, date applied, status, next step and its date, contact, notes, hours per week, permit check |
| `Status` | To apply / Applied / Screening / Technical interview / Final interview / Offer / Rejected / Dropped / Closed |
| `cv_variant`, `cover_letter` | Which CV and letter were sent |
| `applicants_at_apply`, `posting_age_at_apply_days` | Competition and posting age when I applied |
| `application_channel`, `ats_platform` | Where and through which system |
| `tailoring_level`, `new_project_for_posting` | How much the CV was adapted |
| `keyword_match_required`, `keyword_match_plus` | Share of the posting's required and nice-to-have terms the CV covers |
| `visa_question_answer`, `application_language`, `time_spent_min` | Application details |
| `first_response_date`, `response_type`, `interview_stages` | Outcome |

## `LLM extraction` (one row per posting processed by the Claude API)

| Column | Meaning |
|---|---|
| `job_id` | Key to `Postings dataset` |
| `model`, `prompt_version`, `extracted_at` | Model, prompt version and timestamp |
| `work_mode`, `office_days_per_week` | on-site / hybrid / remote / not stated; office days for hybrid |
| `schedule`, `hours_per_week` | full-time / part-time; hours |
| `contract_type` | curricular / extracurricular / either / apprenticeship / employment / not stated |
| `uni_route_mentioned`, `thesis_possible`, `hiring_after_mentioned` | TRUE/FALSE, only if the text says so |
| `duration_months`, `start`, `application_deadline` | As stated |
| `pay_min_eur_month`, `pay_max_eur_month`, `pay_basis`, `pay_note` | Monthly pay range in EUR (yearly amounts divided by 12), gross/net, short note |
| `meal_eur_day` | Meal vouchers per day |
| `eligibility`, `graduation_window`, `degree_level`, `degree_fields` | Who can apply |
| `italian_required`, `english_required` | no / not listed / basic / fluent / native |
| `tools_required`, `tools_nice`, `methods` | Lists separated by "; " |
| `genai_mentioned` | TRUE if the posting mentions generative AI or LLMs |
| `domain`, `role_family` | One value each from fixed lists (see the prompt in `Code.gs`) |
| `input_tokens`, `output_tokens`, `cost_usd` | Usage and cost of the call |
| `raw_json` | Raw model output, kept for auditing |

Older extraction runs are kept in hidden tabs (`LLM extraction v1`), and their cost is still counted in the spend total.

### Known extraction issues and manual fixes

- Prompt v2 did not count an internship's "rimborso spese" as pay in 3 of 99 postings. The amounts were entered by hand (marked "fixed by hand" in `pay_note`) and the prompt was changed (v2.1).
- Two `domain` values outside the agreed list were set by hand to "marketing/advertising".
- Pay ranges published as yearly full-time salary bands (e.g. a bank placement, a pay-transparency range) are kept as extracted. Pay metrics count internships only: `employment` and `apprenticeship` rows are excluded.
