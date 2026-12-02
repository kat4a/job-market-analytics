/**
 * Job-market analytics — pipeline inside the "Internship tracker 2027" Google Sheet.
 *
 * What it does
 *   1. extractNewPostings(): sends the full text of each posting in "Postings dataset"
 *      to the Claude API and writes structured fields to the "LLM extraction" tab.
 *   2. sendWeeklyStats(): computes weekly statistics from the tracker and sends them
 *      to Katy's Telegram bot.
 *
 * Secrets live in Project Settings → Script Properties (never in this code):
 *   TELEGRAM_TOKEN, TELEGRAM_CHAT_ID, ANTHROPIC_API_KEY
 */

// ---------- settings ----------
const DATASET_SHEET = 'Postings dataset';
const APPS_SHEET = 'Applications';
const LLM_SHEET = 'LLM extraction';
const MODEL = 'claude-haiku-5-5';
const PRICE_IN = 0.10 / 1e6;   // USD per input token (Haiku 5.5, prompts <= 100K tokens)
const PRICE_OUT = 0.50 / 1e6;  // USD per output token
const MAX_PER_RUN = 20;        // Apps Script runs are limited to ~6 minutes
const BUDGET_USD = 5;          // balance topped up in Claude Console

const FIELDS = [
  'work_mode', 'contract_type', 'uni_route_mentioned', 'duration_months', 'start',
  'pay_eur_month', 'meal_eur_day', 'italian_required', 'english_required',
  'degree_required', 'required_skills', 'nice_to_have_skills', 'domain', 'role_family'
];
const LLM_HEADER = ['job_id', 'model', 'extracted_at'].concat(FIELDS)
  .concat(['input_tokens', 'output_tokens', 'cost_usd', 'raw_json']);

const SYSTEM_PROMPT = [
  'You extract structured data from internship job postings (Italian or English).',
  'Return ONLY one JSON object, no prose, with exactly these keys:',
  '- work_mode: "on-site" | "hybrid" | "remote" | "not stated"',
  '- contract_type: "curricular" | "extracurricular" | "either" | "not stated"',
  '- uni_route_mentioned: true if the posting says the internship can be done through the university',
  '  (tirocinio curricolare, convenzione, learning agreement, credits), else false',
  '- duration_months: number or null',
  '- start: short text as written (e.g. "June 2027", "ASAP") or "not stated"',
  '- pay_eur_month: monthly gross pay in EUR as a number, or null',
  '- meal_eur_day: meal vouchers in EUR per day as a number, or null',
  '- italian_required: "no" | "not listed" | "basic" | "fluent" | "native"',
  '- english_required: "no" | "not listed" | "basic" | "fluent" | "native"',
  '- degree_required: short text (level and fields)',
  '- required_skills: array of short skill names that are REQUIRED (e.g. "Python", "SQL", "Excel", "statistics")',
  '- nice_to_have_skills: array of short skill names listed as a plus',
  '- domain: short industry label (e.g. "medtech", "banking", "consulting")',
  '- role_family: "data science" | "data analysis" | "business intelligence" | "risk/quant" |',
  '  "data engineering" | "consulting" | "other"',
  'Use only what the text says. Do not guess: use "not stated", null or [] when the text is silent.'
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
      max_tokens: 1500,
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

// ---------- 1. LLM extraction ----------
function extractNewPostings() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  let llm = ss.getSheetByName(LLM_SHEET);
  if (!llm) {
    llm = ss.insertSheet(LLM_SHEET);
    llm.appendRow(LLM_HEADER);
    llm.setFrozenRows(1);
    llm.getRange(1, 1, 1, LLM_HEADER.length).setFontWeight('bold');
  }
  const done = new Set(llm.getRange(1, 1, llm.getLastRow(), 1).getValues().slice(1).map(r => String(r[0])));

  const ds = readTable_(DATASET_SHEET);
  const iId = col_(ds.header, 'job_id'), iText = col_(ds.header, 'full_text');
  const todo = ds.rows.filter(r => String(r[iText]).trim() && !done.has(String(r[iId])));

  let n = 0, cost = 0, errors = [];
  for (const r of todo.slice(0, MAX_PER_RUN)) {
    try {
      const out = callClaude_(String(r[iText]));
      const f = out.json;
      const usd = out.usage.input_tokens * PRICE_IN + out.usage.output_tokens * PRICE_OUT;
      const row = [String(r[iId]), MODEL, new Date()].concat(FIELDS.map(k => {
        const v = f[k];
        if (Array.isArray(v)) return v.join('; ');
        return v === null || v === undefined ? '' : v;
      })).concat([out.usage.input_tokens, out.usage.output_tokens, Math.round(usd * 1e5) / 1e5, out.raw]);
      llm.appendRow(row);
      n++; cost += usd;
    } catch (e) {
      errors.push(String(r[iId]) + ': ' + e.message);
    }
  }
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
  const iSeen = col_(ds.header, 'date_seen'), iText = col_(ds.header, 'full_text'),
        iPri = col_(ds.header, 'priority');
  const total = ds.rows.length;
  const newWeek = ds.rows.filter(r => { const d = toDate_(r[iSeen]); return d && d >= weekAgo; }).length;
  const withText = ds.rows.filter(r => String(r[iText]).trim()).length;
  const priA = ds.rows.filter(r => String(r[iPri]).indexOf('A') === 0).length;

  const ap = readTable_(APPS_SHEET);
  const iStatus = col_(ap.header, 'Status'), iDate = col_(ap.header, 'Date applied');
  const status = {};
  ap.rows.forEach(r => { const s = String(r[iStatus]) || '—'; status[s] = (status[s] || 0) + 1; });
  const appliedWeek = ap.rows.filter(r => { const d = toDate_(r[iDate]); return d && d >= weekAgo; }).length;
  const sent = ap.rows.length - (status['To apply'] || 0);
  const answered = ['Screening', 'Technical interview', 'Final interview', 'Offer', 'Rejected']
    .reduce((s, k) => s + (status[k] || 0), 0);

  const llm = readTable_(LLM_SHEET);
  let spend = '';
  if (llm.rows.length) {
    const iAt = col_(llm.header, 'extracted_at'), iCost = col_(llm.header, 'cost_usd');
    const week = llm.rows.filter(r => { const d = toDate_(r[iAt]); return d && d >= weekAgo; });
    const sum = rs => rs.reduce((s, r) => s + (Number(r[iCost]) || 0), 0);
    const total = sum(llm.rows);
    spend =
      '\n<b>Claude API</b>\n' +
      'За неделю: $' + sum(week).toFixed(4) + ' (обработано вакансий: ' + week.length + ')\n' +
      'Всего: $' + total.toFixed(4) + ' · остаток ≈ $' + (BUDGET_USD - total).toFixed(2) + ' из $' + BUDGET_USD + '\n';
  }
  let market = '';
  if (llm.rows.length) {
    const h = llm.header, rows = llm.rows;
    const share = (name, test) => Math.round(100 * rows.filter(r => test(String(r[col_(h, name)]))).length / rows.length);
    const pays = rows.map(r => Number(r[col_(h, 'pay_eur_month')])).filter(x => x > 0).sort((a, b) => a - b);
    const median = pays.length ? pays[Math.floor(pays.length / 2)] : null;
    market =
      '\n<b>Рынок (по ' + rows.length + ' вакансиям, извлечено Claude API)</b>\n' +
      'Топ обязательных навыков: ' + esc_(topCounts_(rows.map(r => r[col_(h, 'required_skills')]), 6).join(', ')) + '\n' +
      'Итальянский требуют: ' + share('italian_required', v => ['basic', 'fluent', 'native'].indexOf(v) >= 0) + '%\n' +
      'Можно через университет (упомянуто): ' + share('uni_route_mentioned', v => v === 'true' || v === 'TRUE') + '%\n' +
      'Удалёнка или гибрид: ' + share('work_mode', v => v === 'remote' || v === 'hybrid') + '%\n' +
      'Медианная оплата: ' + (median ? '€' + median + ' (указана в ' + pays.length + ')' : 'нет данных') + '\n';
  }

  return '<b>📊 Поиск стажировки — неделя до ' +
    Utilities.formatDate(now, Session.getScriptTimeZone(), 'dd.MM.yyyy') + '</b>\n\n' +
    '<b>Вакансии</b>\n' +
    'В датасете: ' + total + ' (+' + newWeek + ' за неделю)\n' +
    'С полным текстом: ' + withText + ' из ' + total + '\n' +
    'Приоритет A: ' + priA + '\n\n' +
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
  // first extract fields from this week's new texts, so the market block is up to date
  let r = { left: 0 };
  try { r = extractNewPostings(); } catch (e) { console.log('Extraction before stats failed: ' + e.message); }
  sendTelegram_(buildStats_() + (r.left ? '\n(ещё ' + r.left + ' вакансий ждут извлечения, обработаются утром)' : ''));
}

// ---------- scheduled job: extraction, then stats on Thursdays ----------
function dailyJob() {
  const r = extractNewPostings();
  if (r.errors.length) {
    sendTelegram_('⚠️ Извлечение: ' + r.errors.length + ' ошибок. Первая: ' + esc_(r.errors[0]).slice(0, 300));
  }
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
