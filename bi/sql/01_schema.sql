-- Raw table: one row per posting, loaded as-is from the tracker export (all text).
DROP TABLE IF EXISTS postings_raw;
CREATE TABLE postings_raw (
    job_id               TEXT,
    date_seen            TEXT,
    posted_ago_when_seen TEXT,
    applicants           TEXT,
    company              TEXT,
    title                TEXT,
    location             TEXT,
    work_mode            TEXT,
    contract_type        TEXT,
    uni_route_mentioned  TEXT,
    pay_eur_month        TEXT,
    italian_required     TEXT,
    priority             TEXT,
    applied              TEXT,
    date_applied         TEXT,
    response             TEXT,
    tailoring_level      TEXT
);
