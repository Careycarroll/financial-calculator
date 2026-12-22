#!/Users/careycarroll/roth-quant/.venv/bin/python3
"""Screen all Nasdaq Trader ETFs by 20-day average daily dollar volume (close * volume).

Reads:
  - symdir/nasdaqlisted.txt
  - symdir/otherlisted.txt

Outputs:
  - etf_liquidity_screen.csv   (all screened ETFs, sorted by avg_dollar_vol_20d desc)
  - etf_liquid_tickers.csv     (filtered to >= --min-dollar-vol, ready for update_market_db.py)
"""
from __future__ import annotations

import argparse
import csv
import re
import sys
import time
from pathlib import Path
from typing import Iterable

import pandas as pd
import yfinance as yf

BASE_DIR = Path(__file__).resolve().parent
SYMDIR = BASE_DIR / "symdir"
DEFAULT_OUT = BASE_DIR / "etf_liquidity_screen.csv"
DEFAULT_FILTERED = BASE_DIR / "etf_liquid_tickers.csv"

FIELDNAMES = [
    "symbol",
    "security_name",
    "exchange",
    "last_date",
    "last_close",
    "avg_volume_20d",
    "avg_dollar_vol_20d",
    "days_traded",
]


def load_etfs() -> dict[str, dict[str, str]]:
    etfs: dict[str, dict[str, str]] = {}
    specs = [
        (SYMDIR / "nasdaqlisted.txt", "Symbol", "Security Name", "NASDAQ"),
        (SYMDIR / "otherlisted.txt", "ACT Symbol", "Security Name", "Exchange"),
    ]
    for path, sym_col, name_col, exch_col in specs:
        if not path.exists():
            raise FileNotFoundError(f"Missing symbol directory file: {path}")
        with path.open(newline="", encoding="utf-8") as fh:
            reader = csv.DictReader(fh, delimiter="|")
            for row in reader:
                sym = (row.get(sym_col) or "").strip()
                if not sym or sym.startswith("File Creation Time"):
                    continue
                if (row.get("Test Issue") or "").strip() == "Y":
                    continue
                if (row.get("ETF") or "").strip() != "Y":
                    continue
                # Skip unusual/preferred/unit suffixes not supported cleanly by Yahoo
                if not re.fullmatch(r"[A-Z0-9\-]{1,10}", sym):
                    continue
                name = (row.get(name_col) or "").strip()
                exch = exch_col if exch_col == "NASDAQ" else (row.get(exch_col) or "").strip()
                etfs[sym] = {"symbol": sym, "security_name": name, "exchange": exch}
    return etfs


def chunked(items: list[str], size: int) -> Iterable[list[str]]:
    for i in range(0, len(items), size):
        yield items[i : i + size]


def extract_symbol_df(raw: pd.DataFrame, symbol: str) -> pd.DataFrame:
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
    return df.dropna(how="all")


def load_existing(out_path: Path) -> set[str]:
    if not out_path.exists():
        return set()
    done: set[str] = set()
    with out_path.open(newline="", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            sym = (row.get("symbol") or "").strip()
            if sym:
                done.add(sym)
    return done


def summarize_and_write_filtered(out_path: Path, filtered_path: Path, min_dollar_vol: float) -> None:
    if not out_path.exists():
        return
    with out_path.open(newline="", encoding="utf-8") as fh:
        rows = list(csv.DictReader(fh))

    def dv(r: dict[str, str]) -> float:
        try:
            return float(r["avg_dollar_vol_20d"])
        except Exception:
            return 0.0

    rows.sort(key=dv, reverse=True)
    with out_path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=FIELDNAMES)
        writer.writeheader()
        writer.writerows(rows)

    print("\n--- Liquidity Summary ---", file=sys.stderr)
    for cutoff in [1_000_000, 5_000_000, 10_000_000, 25_000_000, 50_000_000]:
        cnt = sum(1 for r in rows if dv(r) >= cutoff)
        print(f"  >= ${cutoff / 1_000_000:>4.0f}M/day: {cnt:>5} ETFs", file=sys.stderr)

    keepers = [r for r in rows if dv(r) >= min_dollar_vol]
    with filtered_path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=FIELDNAMES)
        writer.writeheader()
        writer.writerows(keepers)
    print(f"\nWrote {len(keepers)} ETFs (>= ${min_dollar_vol:,.0f}/day) to {filtered_path}", file=sys.stderr)


def main() -> None:
    parser = argparse.ArgumentParser(description="Screen Nasdaq Trader ETFs by 20D avg dollar volume.")
    parser.add_argument("--batch-size", type=int, default=100, help="Tickers per Yahoo batch (default: 100).")
    parser.add_argument("--threads", type=int, default=4, help="Parallel download threads per batch (default: 4; use 1 to disable).")
    parser.add_argument("--pause", type=float, default=1.0, help="Seconds to sleep between batches (default: 1.0).")
    parser.add_argument("--min-dollar-vol", type=float, default=5_000_000.0, help="Cutoff for filtered CSV (default: 5000000).")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Full screen output CSV.")
    parser.add_argument("--filtered-out", type=Path, default=DEFAULT_FILTERED, help="Filtered tickers CSV.")
    parser.add_argument("--fresh", action="store_true", help="Ignore existing output CSV and start from scratch.")
    args = parser.parse_args()

    etfs = load_etfs()
    all_symbols = sorted(etfs.keys())
    print(f"Loaded {len(all_symbols)} unique ETFs from symdir/.", file=sys.stderr)

    if args.fresh and args.out.exists():
        args.out.unlink()

    done = load_existing(args.out)
    pending = [s for s in all_symbols if s not in done]
    print(f"Already screened: {len(done)} | Remaining: {len(pending)}", file=sys.stderr)

    write_header = not args.out.exists()
    with args.out.open("a", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=FIELDNAMES)
        if write_header:
            writer.writeheader()
            fh.flush()

        batches = list(chunked(pending, args.batch_size))
        for idx, batch in enumerate(batches, start=1):
            print(f"[batch {idx}/{len(batches)}] {len(batch)} ETFs ({batch[0]}..{batch[-1]})...", file=sys.stderr, flush=True)
            try:
                raw = yf.download(
                    tickers=batch if len(batch) > 1 else batch[0],
                    period="1mo",
                    auto_adjust=False,
                    progress=False,
                    threads=args.threads if args.threads > 1 else False,
                    group_by="ticker",
                    timeout=30,
                )
            except Exception as exc:
                print(f"  [error] batch failed: {exc}", file=sys.stderr, flush=True)
                time.sleep(max(args.pause, 3.0))
                continue

            for sym in batch:
                meta = etfs[sym]
                df = extract_symbol_df(raw, sym)
                if df.empty or "Close" not in df.columns or "Volume" not in df.columns:
                    writer.writerow({**meta, "last_date": "", "last_close": "", "avg_volume_20d": 0, "avg_dollar_vol_20d": 0, "days_traded": 0})
                    continue
                valid = df[["Close", "Volume"]].dropna().tail(20)
                if valid.empty:
                    writer.writerow({**meta, "last_date": "", "last_close": "", "avg_volume_20d": 0, "avg_dollar_vol_20d": 0, "days_traded": 0})
                    continue
                last_idx = valid.index[-1]
                last_date = last_idx.strftime("%Y-%m-%d") if hasattr(last_idx, "strftime") else str(last_idx)[:10]
                last_close = float(valid["Close"].iloc[-1])
                avg_vol = float(valid["Volume"].mean())
                avg_dv = float((valid["Close"] * valid["Volume"]).mean())
                writer.writerow({
                    **meta,
                    "last_date": last_date,
                    "last_close": f"{last_close:.4f}",
                    "avg_volume_20d": f"{avg_vol:.0f}",
                    "avg_dollar_vol_20d": f"{avg_dv:.0f}",
                    "days_traded": len(valid),
                })
            fh.flush()
            if args.pause > 0 and idx < len(batches):
                time.sleep(args.pause)

    summarize_and_write_filtered(args.out, args.filtered_out, args.min_dollar_vol)


if __name__ == "__main__":
    main()
