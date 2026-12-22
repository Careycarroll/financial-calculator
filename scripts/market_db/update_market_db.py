#!/Users/careycarroll/roth-quant/.venv/bin/python3
"""Local SQLite market database updater for daily ticker prices and FRED macro data.

Designed for 1,000+ tickers:
- Initial full historical backfill (default: `max` for Yahoo, full history for FRED).
- Incremental daily updates with a configurable overlap window.
- Automatic single-ticker re-pull if a dividend/split shifts historical `adj_close`.
- Batched, resumable commits to SQLite with retry/backoff.
"""
from __future__ import annotations

import argparse
import csv
import json
import os
import sqlite3
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Iterable

import pandas as pd
import requests
import yfinance as yf
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

BASE_DIR = Path(__file__).resolve().parent
DEFAULT_DB = BASE_DIR / "market_data.db"
DEFAULT_ENV = BASE_DIR / ".env"

SEED_TICKERS = [
    # Tier 1 core ETFs
    ("SMH", "etf", "tier1_core"),
    ("SHLD", "etf", "tier1_core"),
    ("DBMF", "etf", "tier1_core"),
    ("DXJ", "etf", "tier1_core"),
    ("GLDM", "etf", "tier1_core"),
    ("XLE", "etf", "tier1_core"),
    ("SGOV", "etf", "tier1_core"),
    ("BIL", "etf", "tier1_core"),
    ("COPX", "etf", "tier1_core"),
    ("XLU", "etf", "tier1_core"),
    ("XLI", "etf", "tier1_core"),
    ("QUAL", "etf", "tier1_core"),
    ("IGV", "etf", "tier1_core"),
    ("SPY", "etf", "tier1_core"),
    ("EFA", "etf", "tier1_core"),
    # Tier 2 tactical / leveraged / vol ETFs
    ("VXX", "etf", "tier2_tactical"),
    ("SVXY", "etf", "tier2_tactical"),
    ("SSO", "etf", "tier2_tactical"),
    ("TQQQ", "etf", "tier2_tactical"),
    # Benchmark / macro / futures / vol indices
    ("HG=F", "futures", "benchmark_only"),
    ("GC=F", "futures", "benchmark_only"),
    ("PL=F", "futures", "benchmark_only"),
    ("CPER", "etf", "benchmark_only"),
    ("GLD", "etf", "benchmark_only"),
    ("^VIX", "index_vol", "benchmark_only"),
    ("^VIX3M", "index_vol", "benchmark_only"),
    ("^SKEW", "index_vol", "benchmark_only"),
]
SEED_FRED_SERIES = [
    ("DFII10", "10-Year Treasury Inflation-Indexed Security, Constant Maturity"),
    ("DGS2", "Market Yield on U.S. Treasury Securities at 2-Year Constant Maturity"),
    ("DGS10", "Market Yield on U.S. Treasury Securities at 10-Year Constant Maturity"),
    ("T10Y2Y", "10-Year Treasury Constant Maturity Minus 2-Year Treasury Constant Maturity"),
    ("FEDFUNDS", "Effective Federal Funds Rate"),
    ("RRPONTSYD", "Overnight Reverse Repurchase Agreements: Treasury Securities Sold by the Federal Reserve"),
    ("WTREGEN", "Liabilities and Capital: Liabilities: Deposits with F.R. Banks, Other Than Reserve Balances: U.S. Treasury, General Account"),
    ("T10YIE", "10-Year Breakeven Inflation Rate"),
    ("T5YIFR", "5-Year, 5-Year Forward Inflation Expectation Rate"),
    ("CPIAUCSL", "Consumer Price Index for All Urban Consumers: All Items"),
    ("PCEPILFE", "Personal Consumption Expenditures Excluding Food and Energy"),
    ("ICSA", "Initial Claims"),
    ("UNRATE", "Unemployment Rate"),
    ("SAHMREALTIME", "Real-time Sahm Rule Recession Indicator"),
    ("MANEMP", "All Employees, Manufacturing"),
    ("INDPRO", "Industrial Production Index"),
    ("BAMLH0A0HYM2", "ICE BofA US High Yield Index Option-Adjusted Spread"),
    ("DTWEXBGS", "Nominal Broad U.S. Dollar Index"),
    ("M2SL", "M2 Money Supply"),
    ("WALCL", "Assets: Total Assets: Total Assets (Less Eliminations from Consolidation)"),
    ("NFCI", "Chicago Fed National Financial Conditions Index"),
]

SCHEMA_SQL = """
PRAGMA journal_mode=WAL;
PRAGMA foreign_keys=ON;

CREATE TABLE IF NOT EXISTS tickers (
    symbol          TEXT PRIMARY KEY,
    asset_class     TEXT NOT NULL DEFAULT 'equity',
    sleeve_eligible TEXT NOT NULL DEFAULT 'tier2_tactical',
    source          TEXT NOT NULL DEFAULT 'yfinance',
    active          INTEGER NOT NULL DEFAULT 1,
    added_at        TEXT NOT NULL,
    last_synced_at  TEXT,
    last_error      TEXT
);

CREATE TABLE IF NOT EXISTS daily_prices (
    symbol      TEXT NOT NULL,
    date        TEXT NOT NULL,
    open        REAL,
    high        REAL,
    low         REAL,
    close       REAL,
    adj_close   REAL,
    volume      REAL,
    source      TEXT NOT NULL DEFAULT 'yfinance',
    updated_at  TEXT NOT NULL,
    PRIMARY KEY (symbol, date),
    FOREIGN KEY (symbol) REFERENCES tickers(symbol)
);

CREATE INDEX IF NOT EXISTS idx_daily_prices_date ON daily_prices(date);

CREATE TABLE IF NOT EXISTS fred_series (
    series_id       TEXT PRIMARY KEY,
    description     TEXT,
    active          INTEGER NOT NULL DEFAULT 1,
    added_at        TEXT NOT NULL,
    last_synced_at  TEXT,
    last_error      TEXT
);

CREATE TABLE IF NOT EXISTS fred_observations (
    series_id   TEXT NOT NULL,
    date        TEXT NOT NULL,
    value       REAL NOT NULL,
    updated_at  TEXT NOT NULL,
    PRIMARY KEY (series_id, date),
    FOREIGN KEY (series_id) REFERENCES fred_series(series_id)
);

CREATE INDEX IF NOT EXISTS idx_fred_obs_date ON fred_observations(date);

CREATE TABLE IF NOT EXISTS correlation_snapshots (
    as_of_date   TEXT NOT NULL,
    window_days  INTEGER NOT NULL,
    symbol_a     TEXT NOT NULL,
    symbol_b     TEXT NOT NULL,
    corr         REAL NOT NULL,
    updated_at   TEXT NOT NULL,
    PRIMARY KEY (as_of_date, window_days, symbol_a, symbol_b)
);

CREATE TABLE IF NOT EXISTS fetch_log (
    id                 INTEGER PRIMARY KEY AUTOINCREMENT,
    run_utc            TEXT NOT NULL,
    kind               TEXT NOT NULL,
    symbols_attempted  INTEGER NOT NULL,
    rows_upserted      INTEGER NOT NULL,
    errors             INTEGER NOT NULL,
    notes              TEXT
);
"""


def utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load_dotenv(path: Path) -> None:
    if not path.exists():
        return
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        os.environ[key.strip()] = val.strip().strip('"').strip("'")


def connect_db(db_path: Path) -> sqlite3.Connection:
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    conn.executescript(SCHEMA_SQL)
    cols = {r["name"] for r in conn.execute("PRAGMA table_info(tickers)").fetchall()}
    if "sleeve_eligible" not in cols:
        conn.execute("ALTER TABLE tickers ADD COLUMN sleeve_eligible TEXT NOT NULL DEFAULT 'tier2_tactical'")
        conn.commit()
    return conn


def seed_defaults(conn: sqlite3.Connection) -> None:
    now = utc_now()
    for sym, asset_class, sleeve in SEED_TICKERS:
        conn.execute(
            """
            INSERT INTO tickers(symbol, asset_class, sleeve_eligible, source, active, added_at)
            VALUES (?, ?, ?, 'yfinance', 1, ?)
            ON CONFLICT(symbol) DO UPDATE SET
                asset_class = excluded.asset_class,
                sleeve_eligible = excluded.sleeve_eligible
            """,
            (sym, asset_class, sleeve, now),
        )
    for sid, desc in SEED_FRED_SERIES:
        conn.execute(
            "INSERT OR IGNORE INTO fred_series(series_id, description, active, added_at) VALUES (?, ?, 1, ?)",
            (sid, desc, now),
        )
    conn.commit()


def import_tickers_file(conn: sqlite3.Connection, file_path: Path, asset_class: str = "equity") -> int:
    if not file_path.exists():
        raise FileNotFoundError(f"Ticker file not found: {file_path}")
    symbols: list[str] = []
    if file_path.suffix.lower() == ".csv":
        with file_path.open(newline="", encoding="utf-8") as fh:
            reader = csv.DictReader(fh)
            if reader.fieldnames and any(f.lower() == "symbol" for f in reader.fieldnames):
                key = next(f for f in reader.fieldnames if f.lower() == "symbol")
                for row in reader:
                    sym = (row.get(key) or "").strip()
                    if sym:
                        symbols.append(sym)
            else:
                fh.seek(0)
                for row in csv.reader(fh):
                    if row and row[0].strip() and not row[0].strip().startswith("#"):
                        symbols.append(row[0].strip())
    else:
        for line in file_path.read_text(encoding="utf-8").splitlines():
            sym = line.strip()
            if sym and not sym.startswith("#"):
                symbols.append(sym)

    now = utc_now()
    before = conn.total_changes
    for sym in symbols:
        conn.execute(
            "INSERT OR IGNORE INTO tickers(symbol, asset_class, source, active, added_at) VALUES (?, ?, 'yfinance', 1, ?)",
            (sym, asset_class, now),
        )
    conn.commit()
    return conn.total_changes - before


def get_last_price_dates(conn: sqlite3.Connection, symbols: list[str]) -> dict[str, str]:
    if not symbols:
        return {}
    placeholders = ",".join("?" for _ in symbols)
    rows = conn.execute(
        f"SELECT symbol, MAX(date) AS max_date FROM daily_prices WHERE symbol IN ({placeholders}) GROUP BY symbol",
        symbols,
    ).fetchall()
    return {r["symbol"]: r["max_date"] for r in rows if r["max_date"]}


def get_existing_adj_close(conn: sqlite3.Connection, symbol: str, dates: list[str]) -> dict[str, float]:
    if not dates:
        return {}
    placeholders = ",".join("?" for _ in dates)
    rows = conn.execute(
        f"SELECT date, adj_close FROM daily_prices WHERE symbol = ? AND date IN ({placeholders}) AND adj_close IS NOT NULL",
        [symbol, *dates],
    ).fetchall()
    return {r["date"]: float(r["adj_close"]) for r in rows}


def extract_symbol_df(raw: pd.DataFrame, symbol: str, multi: bool) -> pd.DataFrame:
    if raw is None or raw.empty:
        return pd.DataFrame()
    if isinstance(raw.columns, pd.MultiIndex):
        if symbol in raw.columns.get_level_values(0):
            df = raw[symbol].copy()
        elif symbol in raw.columns.get_level_values(-1):
            df = raw.xs(symbol, axis=1, level=-1).copy()
        else:
            return pd.DataFrame()
    else:
        df = raw.copy()
    df = df.dropna(how="all")
    return df


def upsert_price_df(conn: sqlite3.Connection, symbol: str, df: pd.DataFrame, source: str = "yfinance") -> int:
    if df.empty:
        return 0
    now = utc_now()
    rows = []
    for idx, r in df.iterrows():
        dt = idx.strftime("%Y-%m-%d") if hasattr(idx, "strftime") else str(idx)[:10]
        def val(col: str) -> float | None:
            if col not in df.columns:
                return None
            v = r[col]
            if pd.isna(v):
                return None
            return float(v)
        close = val("Close")
        adj_close = val("Adj Close")
        if adj_close is None:
            adj_close = close
        if close is None and adj_close is None:
            continue
        rows.append((
            symbol, dt,
            val("Open"), val("High"), val("Low"),
            close, adj_close, val("Volume"),
            source, now,
        ))
    if not rows:
        return 0
    conn.executemany(
        """
        INSERT OR REPLACE INTO daily_prices
            (symbol, date, open, high, low, close, adj_close, volume, source, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        rows,
    )
    return len(rows)


def needs_full_repull(conn: sqlite3.Connection, symbol: str, df: pd.DataFrame, tol: float = 1e-3) -> bool:
    if df.empty or "Adj Close" not in df.columns:
        return False
    today_utc = datetime.now(timezone.utc).strftime("%Y-%m-%d")
    dates = [idx.strftime("%Y-%m-%d") if hasattr(idx, "strftime") else str(idx)[:10] for idx in df.index]
    past_dates = [d for d in dates if d < today_utc]
    existing = get_existing_adj_close(conn, symbol, past_dates)
    if not existing:
        return False
    for idx, r in df.iterrows():
        dt = idx.strftime("%Y-%m-%d") if hasattr(idx, "strftime") else str(idx)[:10]
        if dt in existing and not pd.isna(r["Adj Close"]):
            old_val = existing[dt]
            new_val = float(r["Adj Close"])
            if old_val > 0 and abs(new_val - old_val) / old_val > tol:
                return True
    return False


def download_with_retry(tickers: list[str], threads: int = 4, **kwargs) -> pd.DataFrame:
    last_exc: Exception | None = None
    for attempt in range(3):
        try:
            return yf.download(
                tickers=tickers if len(tickers) > 1 else tickers[0],
                auto_adjust=False,
                progress=False,
                threads=threads if threads > 1 else False,
                timeout=30,
                **kwargs,
            )
        except Exception as exc:
            last_exc = exc
            wait = 2.0 * (2 ** attempt)
            print(f"[YF retry {attempt + 1}/3] waiting {wait:.1f}s after error: {exc}", file=sys.stderr, flush=True)
            time.sleep(wait)
    if last_exc:
        raise last_exc
    return pd.DataFrame()


def chunked(items: list[str], size: int) -> Iterable[list[str]]:
    for i in range(0, len(items), size):
        yield items[i : i + size]


def sync_tickers(
    conn: sqlite3.Connection,
    batch_size: int = 25,
    pause: float = 1.5,
    backfill_period: str = "max",
    overlap_days: int = 5,
    force_full: bool = False,
    threads: int = 4,
) -> tuple[int, int, int]:
    active = [
        r["symbol"]
        for r in conn.execute("SELECT symbol FROM tickers WHERE active = 1 ORDER BY symbol").fetchall()
    ]
    if not active:
        print("[YF] No active tickers.", file=sys.stderr)
        return 0, 0, 0

    last_dates = {} if force_full else get_last_price_dates(conn, active)
    to_backfill = [s for s in active if s not in last_dates]
    to_incremental = [s for s in active if s in last_dates]

    total_rows = 0
    total_errors = 0
    now = utc_now()

    if to_backfill:
        print(f"[YF] Backfilling {len(to_backfill)} tickers (period={backfill_period})...", file=sys.stderr, flush=True)
        for idx, batch in enumerate(chunked(to_backfill, batch_size), start=1):
            print(f"  [batch {idx}] {len(batch)} tickers: {batch[0]}..{batch[-1]}", file=sys.stderr, flush=True)
            try:
                raw = download_with_retry(batch, threads=threads, period=backfill_period, group_by="ticker")
                multi = len(batch) > 1
                for sym in batch:
                    df = extract_symbol_df(raw, sym, multi=multi)
                    inserted = upsert_price_df(conn, sym, df)
                    if inserted > 0:
                        total_rows += inserted
                        conn.execute(
                            "UPDATE tickers SET last_synced_at = ?, last_error = NULL WHERE symbol = ?",
                            (now, sym),
                        )
                    else:
                        total_errors += 1
                        conn.execute(
                            "UPDATE tickers SET last_error = ? WHERE symbol = ?",
                            ("No price data returned", sym),
                        )
                conn.commit()
            except Exception as exc:
                total_errors += len(batch)
                for sym in batch:
                    conn.execute("UPDATE tickers SET last_error = ? WHERE symbol = ?", (str(exc), sym))
                conn.commit()
            if pause > 0:
                time.sleep(pause)

    if to_incremental:
        earliest_last = min(last_dates[s] for s in to_incremental)
        start_dt = (datetime.strptime(earliest_last, "%Y-%m-%d") - timedelta(days=overlap_days)).strftime("%Y-%m-%d")
        print(f"[YF] Incremental update for {len(to_incremental)} tickers (start={start_dt})...", file=sys.stderr, flush=True)
        repull_needed: list[str] = []
        for idx, batch in enumerate(chunked(to_incremental, batch_size), start=1):
            print(f"  [inc batch {idx}] {len(batch)} tickers: {batch[0]}..{batch[-1]}", file=sys.stderr, flush=True)
            try:
                raw = download_with_retry(batch, threads=threads, start=start_dt, group_by="ticker")
                multi = len(batch) > 1
                for sym in batch:
                    df = extract_symbol_df(raw, sym, multi=multi)
                    if df.empty:
                        continue
                    if needs_full_repull(conn, sym, df):
                        repull_needed.append(sym)
                        continue
                    inserted = upsert_price_df(conn, sym, df)
                    total_rows += inserted
                    conn.execute(
                        "UPDATE tickers SET last_synced_at = ?, last_error = NULL WHERE symbol = ?",
                        (now, sym),
                    )
                conn.commit()
            except Exception as exc:
                total_errors += len(batch)
                for sym in batch:
                    conn.execute("UPDATE tickers SET last_error = ? WHERE symbol = ?", (str(exc), sym))
                conn.commit()
            if pause > 0:
                time.sleep(pause)

        for sym in repull_needed:
            print(f"  [adj_close shift detected] full re-pull for {sym}...", file=sys.stderr, flush=True)
            try:
                raw = download_with_retry([sym], threads=1, period="max", group_by="ticker")
                df = extract_symbol_df(raw, sym, multi=False)
                inserted = upsert_price_df(conn, sym, df)
                total_rows += inserted
                conn.execute(
                    "UPDATE tickers SET last_synced_at = ?, last_error = NULL WHERE symbol = ?",
                    (now, sym),
                )
                conn.commit()
            except Exception as exc:
                total_errors += 1
                conn.execute("UPDATE tickers SET last_error = ? WHERE symbol = ?", (str(exc), sym))
                conn.commit()
            if pause > 0:
                time.sleep(pause)

    conn.execute(
        "INSERT INTO fetch_log(run_utc, kind, symbols_attempted, rows_upserted, errors, notes) VALUES (?, 'yfinance', ?, ?, ?, ?)",
        (now, len(active), total_rows, total_errors, f"backfill={len(to_backfill)},inc={len(to_incremental)}"),
    )
    conn.commit()
    return len(active), total_rows, total_errors


def build_http_session() -> requests.Session:
    retry = Retry(total=3, backoff_factor=0.5, status_forcelist=[429, 500, 502, 503, 504], allowed_methods=["GET"])
    adapter = HTTPAdapter(max_retries=retry)
    session = requests.Session()
    session.mount("https://", adapter)
    return session


def sync_fred(conn: sqlite3.Connection, api_key: str, pause: float = 0.2, force_full: bool = False) -> tuple[int, int, int]:
    active = [
        r["series_id"]
        for r in conn.execute("SELECT series_id FROM fred_series WHERE active = 1 ORDER BY series_id").fetchall()
    ]
    if not active:
        print("[FRED] No active series.", file=sys.stderr)
        return 0, 0, 0
    if not api_key:
        print("[FRED] FRED_API_KEY not set; skipping FRED sync.", file=sys.stderr)
        return 0, 0, 0

    session = build_http_session()
    now = utc_now()
    total_rows = 0
    total_errors = 0

    for sid in active:
        last_row = None if force_full else conn.execute(
            "SELECT MAX(date) AS max_date FROM fred_observations WHERE series_id = ?",
            (sid,),
        ).fetchone()
        max_date = last_row["max_date"] if last_row and last_row["max_date"] else None
        params = {
            "series_id": sid,
            "api_key": api_key,
            "file_type": "json",
            "sort_order": "asc",
        }
        if max_date:
            obs_start = (datetime.strptime(max_date, "%Y-%m-%d") - timedelta(days=14)).strftime("%Y-%m-%d")
            params["observation_start"] = obs_start
            print(f"[FRED] {sid} incremental (from {obs_start})...", file=sys.stderr, flush=True)
        else:
            print(f"[FRED] {sid} full historical backfill...", file=sys.stderr, flush=True)

        try:
            resp = session.get(
                "https://api.stlouisfed.org/fred/series/observations",
                params=params,
                timeout=(5, 20),
            )
            resp.raise_for_status()
            obs = resp.json().get("observations", [])
            rows = [
                (sid, o["date"], float(o["value"]), now)
                for o in obs
                if o.get("value") not in (None, ".", "")
            ]
            if rows:
                conn.executemany(
                    "INSERT OR REPLACE INTO fred_observations(series_id, date, value, updated_at) VALUES (?, ?, ?, ?)",
                    rows,
                )
                total_rows += len(rows)
            conn.execute(
                "UPDATE fred_series SET last_synced_at = ?, last_error = NULL WHERE series_id = ?",
                (now, sid),
            )
            conn.commit()
        except Exception as exc:
            total_errors += 1
            conn.execute("UPDATE fred_series SET last_error = ? WHERE series_id = ?", (str(exc), sid))
            conn.commit()
        if pause > 0:
            time.sleep(pause)

    conn.execute(
        "INSERT INTO fetch_log(run_utc, kind, symbols_attempted, rows_upserted, errors, notes) VALUES (?, 'fred', ?, ?, ?, ?)",
        (now, len(active), total_rows, total_errors, f"force_full={force_full}"),
    )
    conn.commit()
    return len(active), total_rows, total_errors


def compute_correlation_snapshots(
    conn: sqlite3.Connection,
    windows: tuple[int, ...] = (21, 63),
    sleeve: str = "tier1_core",
) -> int:
    symbols = [
        r["symbol"]
        for r in conn.execute(
            "SELECT symbol FROM tickers WHERE active = 1 AND sleeve_eligible = ? ORDER BY symbol",
            (sleeve,),
        ).fetchall()
    ]
    if len(symbols) < 2:
        return 0
    placeholders = ",".join("?" for _ in symbols)
    df = pd.read_sql_query(
        f"""
        SELECT date, symbol, adj_close
        FROM daily_prices
        WHERE symbol IN ({placeholders}) AND adj_close IS NOT NULL
        ORDER BY date
        """,
        conn,
        params=symbols,
    )
    if df.empty:
        return 0
    prices = df.pivot(index="date", columns="symbol", values="adj_close").sort_index()
    rets = prices.pct_change(fill_method=None)
    if len(rets) < max(windows) + 21:
        return 0

    now = utc_now()
    target_indices = [-1, -22]  # latest trading day and ~1 month ago
    rows = []
    for idx in target_indices:
        as_of = str(rets.index[idx])
        sub_rets = rets.iloc[: len(rets) + idx + 1] if idx < -1 else rets
        for w in windows:
            if len(sub_rets) < w:
                continue
            corr = sub_rets.tail(w).corr()
            cols = list(corr.columns)
            for i, a in enumerate(cols):
                for b in cols[i:]:
                    val = corr.loc[a, b]
                    if pd.isna(val):
                        continue
                    rows.append((as_of, w, a, b, round(float(val), 4), now))
    if rows:
        conn.executemany(
            """
            INSERT OR REPLACE INTO correlation_snapshots
                (as_of_date, window_days, symbol_a, symbol_b, corr, updated_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            rows,
        )
        conn.commit()
    return len(rows)


def print_status(conn: sqlite3.Connection, db_path: Path) -> None:
    t_count = conn.execute("SELECT COUNT(*) FROM tickers WHERE active = 1").fetchone()[0]
    p_stats = conn.execute(
        "SELECT COUNT(*) AS rows, COUNT(DISTINCT symbol) AS symbols, MIN(date) AS min_date, MAX(date) AS max_date FROM daily_prices"
    ).fetchone()
    f_count = conn.execute("SELECT COUNT(*) FROM fred_series WHERE active = 1").fetchone()[0]
    f_stats = conn.execute(
        "SELECT COUNT(*) AS rows, COUNT(DISTINCT series_id) AS series, MIN(date) AS min_date, MAX(date) AS max_date FROM fred_observations"
    ).fetchone()
    last_logs = [
        dict(r)
        for r in conn.execute("SELECT * FROM fetch_log ORDER BY id DESC LIMIT 5").fetchall()
    ]
    payload = {
        "db_path": str(db_path),
        "tickers_active": t_count,
        "daily_prices": dict(p_stats),
        "fred_series_active": f_count,
        "fred_observations": dict(f_stats),
        "recent_runs": last_logs,
    }
    print(json.dumps(payload, indent=2))


def main() -> None:
    load_dotenv(DEFAULT_ENV)
    parser = argparse.ArgumentParser(description="Update local SQLite market & FRED database.")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB, help="Path to SQLite database file.")
    parser.add_argument("--init", action="store_true", help="Initialize schema and seed default tickers/FRED series.")
    parser.add_argument("--import-tickers", type=Path, help="Bulk import tickers from a .txt or .csv file.")
    parser.add_argument("--asset-class", default="equity", help="Asset class label when importing/adding tickers.")
    parser.add_argument("--add-ticker", help="Add a single ticker symbol.")
    parser.add_argument("--tickers-only", action="store_true", help="Sync only Yahoo Finance tickers.")
    parser.add_argument("--fred-only", action="store_true", help="Sync only FRED series.")
    parser.add_argument("--batch-size", type=int, default=25, help="Tickers per Yahoo batch (default: 25).")
    parser.add_argument("--threads", type=int, default=4, help="Parallel download threads per batch (default: 4; use 1 to disable).")
    parser.add_argument("--pause", type=float, default=1.5, help="Seconds to pause between batches (default: 1.5).")
    parser.add_argument("--backfill-period", default="max", help="Initial Yahoo backfill period (default: max).")
    parser.add_argument("--overlap-days", type=int, default=5, help="Incremental overlap days (default: 5).")
    parser.add_argument("--force-full", action="store_true", help="Re-pull full history for all active symbols.")
    parser.add_argument("--status", action="store_true", help="Print JSON database status and exit.")
    args = parser.parse_args()

    conn = connect_db(args.db)
    if args.init:
        seed_defaults(conn)
        print(f"Initialized database at {args.db}", file=sys.stderr)

    if args.add_ticker:
        conn.execute(
            "INSERT OR IGNORE INTO tickers(symbol, asset_class, source, active, added_at) VALUES (?, ?, 'yfinance', 1, ?)",
            (args.add_ticker.strip(), args.asset_class, utc_now()),
        )
        conn.commit()
        print(f"Added ticker: {args.add_ticker.strip()}", file=sys.stderr)

    if args.import_tickers:
        added = import_tickers_file(conn, args.import_tickers, asset_class=args.asset_class)
        print(f"Imported {added} new tickers from {args.import_tickers}", file=sys.stderr)

    if args.status:
        print_status(conn, args.db)
        return

    if args.init and not (args.tickers_only or args.fred_only or args.import_tickers or args.add_ticker):
        # Allow --init alone to just initialize without downloading unless asked
        print_status(conn, args.db)
        return

    if not args.fred_only:
        attempted, rows, errs = sync_tickers(
            conn,
            batch_size=args.batch_size,
            pause=args.pause,
            backfill_period=args.backfill_period,
            overlap_days=args.overlap_days,
            force_full=args.force_full,
            threads=args.threads,
        )
        print(f"[YF done] attempted={attempted} rows_upserted={rows} errors={errs}", file=sys.stderr)
        corr_rows = compute_correlation_snapshots(conn)
        print(f"[CORR done] rows_upserted={corr_rows}", file=sys.stderr)

    if not args.tickers_only:
        api_key = os.environ.get("FRED_API_KEY", "").strip()
        attempted, rows, errs = sync_fred(conn, api_key=api_key, force_full=args.force_full)
        print(f"[FRED done] attempted={attempted} rows_upserted={rows} errors={errs}", file=sys.stderr)

    print_status(conn, args.db)


if __name__ == "__main__":
    main()
