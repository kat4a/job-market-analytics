/**
 * Job-market analytics — pipeline inside the "Internship tracker 2027" Google Sheet.
 *
 * What it does
 *   1. sendWeeklyStats(): computes weekly statistics from the tracker and sends them
 *      to Katy's Telegram bot.
 *   2. extractNewPostings() (off by default, see USE_API): sends the full text of each posting
 *      in "Postings dataset" that has no extracted fields yet to the Claude API and writes the
 *      fields into the same row. Since Dec 2026 the fields are filled by Claude during the weekly
 *      collection instead, so the pipeline has no API cost.
 *
 * Secrets live in Project Settings → Script Properties (never in this code):
 *   TELEGRAM_TOKEN, TELEGRAM_CHAT_ID, ANTHROPIC_API_KEY
 */

// ---------- settings ----------
const DATASET_SHEET = 'Postings dataset';
const APPS_SHEET = 'Applications';
const LLM_SHEET = 'LLM extraction';   // hidden archive of the API runs of Dec 2026 (cost per row)
const SCREEN_SHEET = 'Screening';
const MODEL = 'claude-haiku-5-5';
const PRICE_IN = 0.10 / 1e6;   // USD per input token (Haiku 5.5, prompts <= 100K tokens)
const PRICE_OUT = 0.50 / 1e6;  // USD per output token
const MAX_PER_RUN = 30;        // Apps Script runs are limited to ~6 minutes
const BUDGET_USD = 5;          // balance topped up in Claude Console
// Since Dec 2026 the fields are filled by Claude in the weekly collection task (no API cost).
// Set to true to let the Apps Script triggers call the Claude API again.
const USE_API = false;

const FIELDS = [
  'work_mode', 'office_days_per_week', 'schedule', 'hours_per_week',
  'contract_type', 'uni_route_mentioned', 'thesis_possible', 'hiring_after_mentioned',
  'duration_months', 'start', 'application_deadline',
  'pay_min_eur_month', 'pay_max_eur_month', 'pay_basis', 'pay_note', 'meal_eur_day',
  'eligibility', 'graduation_window', 'degree_level', 'degree_fields',
  'italian_required', 'english_required',
  'tools_required', 'tools_nice', 'methods', 'genai_mentioned',
  'domain', 'role_family'
];
const PROMPT_VERSION = 'v2.1-2026-12-03';  // v2.1: rimborso spese counts as pay

const SYSTEM_PROMPT = [
  'You extract structured data from internship job postings (Italian or English).',
  'Return ONLY one JSON object, no prose, with exactly these keys:',
  '- work_mode: "on-site" | "hybrid" | "remote" | "not stated"',
  '- office_days_per_week: number of office days for hybrid roles, or null',
  '- schedule: "full-time" | "part-time" | "not stated"',
  '- hours_per_week: number or null',
  '- contract_type: "curricular" | "extracurricular" | "either" | "apprenticeship" | "employment" | "not stated"',
  '  (curricular = tirocinio curriculare, done for university credits; extracurricular = tirocinio extracurriculare)',
  '- uni_route_mentioned: true if the internship can be done through the university',
  '  (tirocinio curriculare, convenzione, learning agreement, credits), else false',
  '- thesis_possible: true if the posting says a thesis can be written during the internship (e.g. "tirocinio tesi"), else false',
  '- hiring_after_mentioned: true if the posting mentions a possible hire or job offer after the internship, else false',
  '- duration_months: number or null',
  '- start: start as written (e.g. "January 2027", "ASAP") or "not stated"',
  '- application_deadline: "YYYY-MM-DD" if a deadline is stated, else "not stated"',
  '- pay_min_eur_month, pay_max_eur_month: monthly pay in EUR as numbers. One amount: put it in both.',
  '  A range ("600-1.000 euro", "from 500 to 800"): min and max. If pay differs by contract type, give the',
  '  lowest and highest amounts. Convert yearly amounts (RAL) to monthly by dividing by 12. null if not stated.',
  '  For an internship, a monthly "rimborso spese" or "indennita di partecipazione" IS the pay: put it here.',
  '- pay_basis: "gross" | "net" | "not stated" (lordo = gross, netto = net)',
  '- pay_note: one short line on pay conditions (e.g. "EUR 500 curricular / 1000 extracurricular"), or ""',
  '- meal_eur_day: meal vouchers (buoni pasto, ticket) in EUR per day as a number, or null',
  '- eligibility: "enrolled student" | "recent graduate" | "student or graduate" | "not stated"',
  '- graduation_window: required graduation period as written (e.g. "Dec 2027 - Aug 2028"), or "not stated"',
  '- degree_level: "bachelor" | "master" | "bachelor or master" | "phd" | "not stated"',
  '- degree_fields: array, only from: "statistics", "mathematics", "economics", "finance", "engineering",',
  '  "computer science", "physics", "management", "life sciences/medicine", "marketing/communication", "other"',
  '- italian_required: "no" | "not listed" | "basic" | "fluent" | "native". Count Italian as required whenever the posting',
  '  asks for it in any form (e.g. "ottima conoscenza dell\'italiano", writing reports in Italian, "Italian mandatory").',
  '- english_required: "no" | "not listed" | "basic" | "fluent" | "native"',
  '- tools_required: array of software tools and languages that are REQUIRED. Use canonical names when they apply:',
  '  "Python", "R", "SQL", "SAS", "Excel", "VBA", "Power BI", "Tableau", "Qlik", "Looker", "Google Analytics", "Matlab",',
  '  "Stata", "SPSS", "SAP", "Salesforce", "Git", "Spark", "Databricks", "Snowflake", "BigQuery", "AWS", "Azure", "GCP",',
  '  "Power Query", "PowerPoint", "Google Sheets"; for other tools use the usual product name. No soft skills.',
  '- tools_nice: array of tools listed as a plus (same naming rules)',
  '- methods: array of analytical methods or topics asked for, short names such as "statistics", "machine learning",',
  '  "deep learning", "NLP", "LLM/GenAI", "forecasting", "time series", "A/B testing", "econometrics", "optimization",',
  '  "data visualization", "data quality", "ETL/data pipelines", "credit risk", "market risk", "valuation", "KPI reporting".',
  '  No soft skills.',
  '- genai_mentioned: true if the posting mentions generative AI, LLMs, ChatGPT/Copilot-style tools or AI agents, else false',
  '- domain: one of "banking", "insurance", "asset management", "fintech", "consulting", "healthcare/pharma/medtech",',
  '  "consumer goods/retail", "fashion/luxury", "tech/software", "telecom/media", "marketing/advertising", "energy/utilities",',
  '  "manufacturing/industrial", "automotive", "logistics", "public sector/education", "other"',
  '- role_family: one of "data science/ML", "data analysis", "business intelligence/reporting", "risk/quant/credit",',
  '  "data engineering", "clinical/health data", "consulting/strategy", "finance/controlling",',
  '  "operations/supply chain", "marketing/product analytics", "other"',
  'Use only what the text says. Do not guess: use "not stated", null, false or [] when the text is silent.'
].join('\n');

// ---------- helpers ----------
function prop_(name) {
  const v = PropertiesService.getScriptProperties().getProperty(name);
  if (!v) throw new Error('Missing Script Property: ' + name);
  return v.trim();
}

function readTable_(sheetName) {
  const sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(sheetName);
  if (!sh) return { sheet: null, header: [], rows: [] };
  const values = sh.getDataRange().getValues();
  const header = values.length ? values[0].map(String) : [];
  const rows = values.slice(1).filter(r => r.some(c => c !== '' && c !== null));
  return { sheet: sh, header: header, rows: rows };
}

function col_(header, name) {
  const i = header.indexOf(name);
  if (i < 0) throw new Error('Column not found: ' + name);
  return i;
}

function toDate_(v) {
  if (v instanceof Date) return v;
  if (!v) return null;
  const d = new Date(String(v));
  return isNaN(d) ? null : d;
}

function esc_(s) {
  return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

// ---------- Telegram ----------
function sendTelegram_(html) {
  const url = 'https://api.telegram.org/bot' + prop_('TELEGRAM_TOKEN') + '/sendMessage';
  const res = UrlFetchApp.fetch(url, {
    method: 'post',
    contentType: 'application/json',
    payload: JSON.stringify({
      chat_id: prop_('TELEGRAM_CHAT_ID'),
      text: html,
      parse_mode: 'HTML',
      disable_web_page_preview: true
    }),
    muteHttpExceptions: true
  });
  if (res.getResponseCode() !== 200) {
    throw new Error('Telegram error ' + res.getResponseCode() + ': ' + res.getContentText());
  }
}

// ---------- Claude API ----------
function callClaude_(text) {
  const res = UrlFetchApp.fetch('https://api.anthropic.com/v1/messages', {
    method: 'post',
    contentType: 'application/json',
    headers: {
      'x-api-key': prop_('ANTHROPIC_API_KEY'),
      'anthropic-version': '2023-06-01'
    },
    payload: JSON.stringify({
      model: MODEL,
      max_tokens: 3000,
      system: SYSTEM_PROMPT,
      messages: [{ role: 'user', content: 'Job posting:\n\n' + text.slice(0, 20000) }]
    }),
    muteHttpExceptions: true
  });
  const code = res.getResponseCode();
  const body = JSON.parse(res.getContentText());
  if (code !== 200) throw new Error('Claude API error ' + code + ': ' + JSON.stringify(body.error || body));
  const out = body.content.filter(b => b.type === 'text').map(b => b.text).join('');
  const s = out.indexOf('{'), e = out.lastIndexOf('}');
  if (s < 0 || e <= s) throw new Error('No JSON (stop_reason=' + body.stop_reason + '): ' + out.slice(0, 300));
  let json;
  try { json = JSON.parse(out.slice(s, e + 1)); }
  catch (err) { throw new Error('Bad JSON (stop_reason=' + body.stop_reason + '): ' + out.slice(0, 300)); }
  return { json: json, raw: out, usage: body.usage };
}

// ---------- 1. LLM extraction (optional, USE_API) ----------
// Fills the FIELDS columns, extracted_by and extracted_on of every posting that has text but no
// extracted_by yet. Each call's cost is added to the API_SPEND_USD script property.
function extractNewPostings() {
  if (!USE_API) { console.log('USE_API is false: extraction is done in the weekly task'); return { extracted: 0, cost: 0, left: 0, errors: [] }; }
  const sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(DATASET_SHEET);
  const values = sh.getDataRange().getValues();
  const header = values[0].map(String);
  const iText = col_(header, 'full_text'), iBy = col_(header, 'extracted_by'), iOn = col_(header, 'extracted_on');
  const iFirst = col_(header, FIELDS[0]);
  FIELDS.forEach((k, j) => { if (header[iFirst + j] !== k) throw new Error('Column order in ' + DATASET_SHEET + ' differs from FIELDS at ' + k); });
  const todo = [];
  for (let i = 1; i < values.length; i++) {
    if (String(values[i][iText]).trim() && !String(values[i][iBy]).trim()) todo.push(i);
  }
  const props = PropertiesService.getScriptProperties();
  let n = 0, cost = 0, errors = [];
  for (const i of todo.slice(0, MAX_PER_RUN)) {
    try {
      const out = callClaude_(String(values[i][iText]));
      const f = out.json;
      const row = FIELDS.map(k => {
        const v = f[k];
        if (Array.isArray(v)) return v.join('; ');
        return v === null || v === undefined ? '' : v;
      });
      sh.getRange(i + 1, iFirst + 1, 1, FIELDS.length).setValues([row]);
      sh.getRange(i + 1, iBy + 1, 1, 2).setValues([['Claude API (Haiku), prompt ' + PROMPT_VERSION, new Date()]]);
      cost += out.usage.input_tokens * PRICE_IN + out.usage.output_tokens * PRICE_OUT;
      n++;
    } catch (e) {
      errors.push(String(values[i][col_(header, 'job_id')]) + ': ' + e.message);
    }
  }
  props.setProperty('API_SPEND_USD', String((Number(props.getProperty('API_SPEND_USD')) || 0) + cost));
  const left = Math.max(todo.length - MAX_PER_RUN, 0);
  console.log('Extracted ' + n + ', cost $' + cost.toFixed(4) + ', left ' + left + ', errors ' + errors.length);
  if (errors.length) console.log(errors.join('\n'));
  return { extracted: n, cost: cost, left: left, errors: errors };
}

// ---------- 2. weekly statistics ----------
function topCounts_(values, k) {
  const m = {};
  values.forEach(v => String(v).split(/[;,]/).forEach(s => {
    const t = s.replace(/\(.*?\)/g, '').trim().toLowerCase();
    if (t && t !== 'not stated') m[t] = (m[t] || 0) + 1;
  }));
  return Object.keys(m).sort((a, b) => m[b] - m[a]).slice(0, k).map(t => t + ' (' + m[t] + ')');
}

function buildStats_() {
  const now = new Date(), weekAgo = new Date(now.getTime() - 7 * 864e5);
  const ds = readTable_(DATASET_SHEET);
  const iSeen = col_(ds.header, 'date_seen'), iText = col_(ds.header, 'full_text');
  const total = ds.rows.length;
  const newWeek = ds.rows.filter(r => { const d = toDate_(r[iSeen]); return d && d >= weekAgo; }).length;
  const withText = ds.rows.filter(r => String(r[iText]).trim()).length;
  // our quick assessment of every posting lives in the "Screening" tab
  const sc = readTable_(SCREEN_SHEET);
  const priA = sc.rows.length ? sc.rows.filter(r => String(r[col_(sc.header, 'priority')]).indexOf('A') === 0).length : 0;

  const ap = readTable_(APPS_SHEET);
  const iStatus = col_(ap.header, 'Status'), iDate = col_(ap.header, 'Date applied');
  const status = {};
  ap.rows.forEach(r => { const s = String(r[iStatus]) || '—'; status[s] = (status[s] || 0) + 1; });
  const appliedWeek = ap.rows.filter(r => { const d = toDate_(r[iDate]); return d && d >= weekAgo; }).length;
  // sent = a date applied is filled (Closed/Dropped rows that were never sent do not count)
  const sent = ap.rows.filter(r => toDate_(r[iDate])).length;
  const answered = ['Screening', 'Technical interview', 'Final interview', 'Offer', 'Rejected']
    .reduce((s, k) => s + (status[k] || 0), 0);

  // API spend: earlier runs kept their cost per row in the archived "LLM extraction" tabs,
  // later runs (if USE_API is switched on again) add to the API_SPEND_USD script property
  let archived = 0;
  SpreadsheetApp.getActiveSpreadsheet().getSheets().forEach(s => {
    if (s.getName().indexOf(LLM_SHEET) === 0) {
      const t = readTable_(s.getName());
      const ic = t.header.indexOf('cost_usd');
      if (ic >= 0) archived += t.rows.reduce((a, r) => a + (Number(r[ic]) || 0), 0);
    }
  });
  const spent = archived + (Number(PropertiesService.getScriptProperties().getProperty('API_SPEND_USD')) || 0);
  const spend = '\n<b>Claude API</b>\n' + (USE_API ? 'Включён' : 'Выключен: поля заполняет Claude при выгрузке, бесплатно') +
    '\nПотрачено всего: $' + spent.toFixed(2) + ' из $' + BUDGET_USD + '\n';

  const iBy = col_(ds.header, 'extracted_by');
  const rows = ds.rows.filter(r => String(r[iBy]).trim());
  let market = '';
  if (rows.length) {
    const h = ds.header;
    const share = (name, test) => Math.round(100 * rows.filter(r => test(String(r[col_(h, name)]))).length / rows.length);
    const pays = rows.filter(r => !['employment', 'apprenticeship'].includes(String(r[col_(h, 'contract_type')])))
      .map(r => Number(r[col_(h, 'pay_min_eur_month')])).filter(x => x > 0).sort((a, b) => a - b);
    const median = pays.length ? pays[Math.floor(pays.length / 2)] : null;
    market =
      '\n<b>Рынок (по ' + rows.length + ' вакансиям, поля извлечены Claude)</b>\n' +
      'Топ обязательных инструментов: ' + esc_(topCounts_(rows.map(r => r[col_(h, 'tools_required')]), 6).join(', ')) + '\n' +
      'Топ методов: ' + esc_(topCounts_(rows.map(r => r[col_(h, 'methods')]), 5).join(', ')) + '\n' +
      'Итальянский требуют: ' + share('italian_required', v => ['basic', 'fluent', 'native'].indexOf(v) >= 0) + '%\n' +
      'Можно через университет (упомянуто): ' + share('uni_route_mentioned', v => v === 'true' || v === 'TRUE') + '%\n' +
      'Удалёнка или гибрид (по тексту вакансии): ' + share('work_mode', v => v === 'remote' || v === 'hybrid') + '%\n' +
      'Упоминают GenAI/LLM: ' + share('genai_mentioned', v => v === 'true' || v === 'TRUE') + '%\n' +
      'Медианная оплата стажировок (нижняя граница): ' + (median ? '€' + median + ' (указана в ' + pays.length + ')' : 'нет данных') + '\n';
  }
  const notExtracted = ds.rows.filter(r => String(r[iText]).trim() && !String(r[iBy]).trim()).length;

  return '<b>📊 Поиск стажировки — неделя до ' +
    Utilities.formatDate(now, Session.getScriptTimeZone(), 'dd.MM.yyyy') + '</b>\n\n' +
    '<b>Вакансии</b>\n' +
    'В датасете: ' + total + ' (+' + newWeek + ' за неделю)\n' +
    'С полным текстом: ' + withText + ' из ' + total + '\n' +
    (notExtracted ? '⚠️ Без извлечённых полей: ' + notExtracted + '\n' : '') +
    'Приоритет A (лист Screening): ' + priA + '\n\n' +
    '<b>Отклики</b>\n' +
    'Отправлено всего: ' + sent + ' (за неделю: ' + appliedWeek + ')\n' +
    'Ещё не отправлено: ' + (status['To apply'] || 0) + '\n' +
    'Получен ответ: ' + answered + (sent ? ' (' + Math.round(100 * answered / sent) + '%)' : '') + '\n' +
    'Собеседования: ' + ((status['Screening'] || 0) + (status['Technical interview'] || 0) + (status['Final interview'] || 0)) +
    ' · Офферы: ' + (status['Offer'] || 0) + '\n' +
    market + spend + '\n' +
    '<a href="' + SpreadsheetApp.getActiveSpreadsheet().getUrl() + '">Открыть трекер</a>';
}

function sendWeeklyStats() {
  // with USE_API on, first extract fields from this week's new texts
  let r = { left: 0 };
  if (USE_API) { try { r = extractNewPostings(); } catch (e) { console.log('Extraction before stats failed: ' + e.message); } }
  sendTelegram_(buildStats_() + (r.left ? '\n(ещё ' + r.left + ' вакансий ждут извлечения, обработаются утром)' : ''));
}

// ---------- scheduled job: extraction, then stats on Thursdays ----------
function dailyJob() {
  if (!USE_API) return;  // nothing to do: the fields are filled during the weekly collection
  const r = extractNewPostings();
  if (r.errors.length) {
    sendTelegram_('⚠️ Извлечение: ' + r.errors.length + ' ошибок. Первая: ' + esc_(r.errors[0]).slice(0, 300));
  }
}

// ---------- button / menu: send the current summary now ----------
// Menu "🔧 Internship" appears when the sheet opens. A drawing on the Summary
// sheet can also be assigned the script "sendSummaryNow" to act as a button.
function onOpen() {
  SpreadsheetApp.getUi().createMenu('🔧 Internship')
    .addItem('Send summary to Telegram', 'sendSummaryNow')
    .addToUi();
}

function sendSummaryNow() {
  sendTelegram_('🔘 <i>Отправлено по кнопке</i>\n\n' + buildStats_());
  SpreadsheetApp.getActiveSpreadsheet().toast('Сводка отправлена в Telegram', '✅ Готово', 5);
}

// ---------- run these once by hand ----------
function testTelegram() {
  sendTelegram_('✅ Бот подключён к трекеру. Привет, Катя!');
}

function testClaude() {
  const out = callClaude_('Stage Data Analyst, Milano, ibrido. 6 mesi, tirocinio curriculare. ' +
    'Rimborso spese 800 euro. Richiesti SQL ed Excel; Python è un plus. Inglese fluente.');
  console.log(JSON.stringify(out.json, null, 2));
  console.log('Tokens in/out: ' + out.usage.input_tokens + '/' + out.usage.output_tokens);
}

function previewStats() {
  console.log(buildStats_());
}

function setupTriggers() {
  ScriptApp.getProjectTriggers().forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('dailyJob').timeBased().everyDays(1).atHour(7).create();
  ScriptApp.newTrigger('sendWeeklyStats').timeBased()
    .onWeekDay(ScriptApp.WeekDay.THURSDAY).atHour(19).create();
  console.log('Triggers set: dailyJob every day ~7:00, sendWeeklyStats Thursday ~19:00');
}
