"""Build the SQLite database, run data-quality tests and metrics, and render a dashboard.

Usage:
    python python/build_db.py data/postings.csv

Input: a CSV export of the "Postings dataset" tab (File -> Download -> CSV in Google Sheets,
or the export used in this repo). Output: jobs.db, out/<metric>.csv, out/dashboard.html (full) and out/dashboard_public.html
(market view without personal application data), out/weekly_report.txt (weekly to-do report).
The script exits with code 1 if any data-quality test fails.
"""
import base64
import csv
import io
import sqlite3
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / "sql"
OUT = ROOT / "out"
COLUMNS = [
    "job_id", "date_seen", "posted_ago_when_seen", "applicants", "company", "title", "location",
    "work_mode", "contract_type", "uni_route_mentioned", "pay_eur_month", "italian_required",
    "priority", "applied", "date_applied", "response", "tailoring_level",
]
# Columns of the Applications tab export (headers as in the sheet)
APP_COLUMNS = ["job_id", "Company", "Role", "Status", "Date applied"]


def split_blocks(text, marker):
    """Split a .sql file into (name, query) pairs on lines starting with '-- <marker>:'."""
    blocks, name, lines = [], None, []
    for line in text.splitlines():
        if line.startswith(f"-- {marker}:"):
            if name:
                blocks.append((name, "\n".join(lines).strip()))
            name, lines = line.split(":", 1)[1].strip(), []
        elif name:
            lines.append(line)
    if name:
        blocks.append((name, "\n".join(lines).strip()))
    return blocks


def load(con, csv_path):
    con.executescript((SQL / "01_schema.sql").read_text())
    with open(csv_path, newline="", encoding="utf-8") as f:
        rows = [[r.get(c, "") for c in COLUMNS] for r in csv.DictReader(f)]
    con.executemany(f"INSERT INTO postings_raw VALUES ({','.join('?' * len(COLUMNS))})", rows)
    # The Applications tab export sits next to the postings export: data/applications.csv
    app_path = Path(csv_path).with_name("applications.csv")
    if app_path.exists():
        with open(app_path, newline="", encoding="utf-8") as f:
            apps = [[r.get(c, "") for c in APP_COLUMNS] for r in csv.DictReader(f)]
        con.executemany("INSERT INTO applications_raw VALUES (?, ?, ?, ?, ?)", apps)
    con.executescript((SQL / "02_clean.sql").read_text())
    return len(rows)


def run_tests(con):
    failed = 0
    for name, query in split_blocks((SQL / "03_data_quality_tests.sql").read_text(), "test"):
        bad = con.execute(query).fetchall()
        status = "PASS" if not bad else f"FAIL ({len(bad)} rows)"
        print(f"  [{status}] {name}")
        for row in bad[:5]:
            print(f"      {row}")
        failed += bool(bad)
    return failed


def run_metrics(con):
    OUT.mkdir(exist_ok=True)
    results = {}
    for name, query in split_blocks((SQL / "04_metrics.sql").read_text(), "metric"):
        cur = con.execute(query)
        cols = [d[0] for d in cur.description]
        rows = cur.fetchall()
        with open(OUT / f"{name}.csv", "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(cols)
            w.writerows(rows)
        results[name] = (cols, rows)
    return results


def weekly_report(con):
    """Print the weekly report (sql/05_weekly_report.sql) and save it to out/weekly_report.txt."""
    lines = []
    for name, query in split_blocks((SQL / "05_weekly_report.sql").read_text(), "report"):
        cur = con.execute(query)
        cols = [d[0] for d in cur.description]
        rows = [["" if v is None else str(v) for v in r] for r in cur.fetchall()]
        widths = [max(len(c), *(len(r[i]) for r in rows)) if rows else len(c) for i, c in enumerate(cols)]
        lines += ["", f"== {name}"]
        lines.append("  ".join(c.ljust(w) for c, w in zip(cols, widths)))
        lines += ["  ".join(v.ljust(w) for v, w in zip(r, widths)) for r in rows] or ["(nothing)"]
    text = "\n".join(lines)
    print(text)
    (OUT / "weekly_report.txt").write_text(text + "\n", encoding="utf-8")


def bar_png(labels, values, title, color="#3b6ea5"):
    fig, ax = plt.subplots(figsize=(6, 0.45 * len(labels) + 1))
    ax.barh(labels[::-1], values[::-1], color=color)
    for i, v in enumerate(values[::-1]):
        ax.text(v, i, f" {v}", va="center", fontsize=9)
    ax.set_title(title, loc="left", fontsize=11)
    ax.spines[["top", "right"]].set_visible(False)
    ax.tick_params(labelsize=9)
    fig.tight_layout()
    buf = io.BytesIO()
    fig.savefig(buf, format="png", dpi=130)
    plt.close(fig)
    return base64.b64encode(buf.getvalue()).decode()


def dashboard(results, n_tests_failed, public=False):
    kc, kr = results["kpis"]
    k = dict(zip(kc, kr[0]))
    charts = []
    for name, title in [("by_role_family", "Postings by role family"),
                        ("by_city", "Postings by city"),
                        ("by_work_mode", "Work mode"),
                        ("posting_age", "Posting age when first seen")] + ([] if public else [("funnel", "My funnel")]):
        cols, rows = results[name]
        labels = [str(r[0]).split(" ", 1)[1] if name == "posting_age" else str(r[0]) for r in rows]
        values = [r[1] or 0 for r in rows]
        charts.append(f'<img src="data:image/png;base64,{bar_png(labels, values, title)}">')
    tiles = "".join(
        f'<div class="tile"><b>{v}</b><span>{label}</span></div>'
        for label, v in [("postings", k["postings"]), ("companies", k["companies"]),
                         ("% hybrid or remote", k["pct_hybrid_or_remote"])]
        + ([] if public else [("priority A", k["priority_a"]), ("applications", k["applications"]),
                              ("responses", k["responses"])])
    )
    tests = "all data-quality tests passed" if n_tests_failed == 0 else f"{n_tests_failed} data-quality tests failed"
    html = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><title>Internship market dashboard</title>
<style>body{{font-family:Arial,sans-serif;margin:24px;color:#222}}h1{{font-size:20px}}
.tiles{{display:flex;gap:12px;flex-wrap:wrap;margin:16px 0}}.tile{{border:1px solid #ddd;border-radius:6px;padding:10px 14px;min-width:110px}}
.tile b{{display:block;font-size:22px}}.tile span{{font-size:12px;color:#666}}.grid{{display:flex;flex-wrap:wrap;gap:16px}}
.grid img{{max-width:480px;border:1px solid #eee;border-radius:6px}}.note{{font-size:12px;color:#666}}</style></head><body>
<h1>Data internships in Italy: postings I collected</h1>
<p class="note">Built from SQL views over a SQLite database; {tests}.</p>
<div class="tiles">{tiles}</div><div class="grid">{''.join(charts)}</div></body></html>"""
    name = "dashboard_public.html" if public else "dashboard.html"
    (OUT / name).write_text(html, encoding="utf-8")


def main():
    csv_path = sys.argv[1] if len(sys.argv) > 1 else ROOT / "data" / "postings.csv"
    con = sqlite3.connect(ROOT / "jobs.db")
    n = load(con, csv_path)
    print(f"Loaded {n} postings")
    print("Data-quality tests:")
    failed = run_tests(con)
    results = run_metrics(con)
    weekly_report(con)
    dashboard(results, failed)
    dashboard(results, failed, public=True)  # market view only, no personal application data
    con.commit()
    print(f"Metrics written to {OUT}/, dashboard: {OUT / 'dashboard.html'}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
