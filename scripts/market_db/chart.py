#!/Users/careycarroll/roth-quant/.venv/bin/python3
"""Lightweight, zero-dependency interactive HTML chart viewer for market_data.db.

Usage:
  ./chart.py SMH
  ./chart.py DFII10
  ./chart.py SPY --no-open
"""
from __future__ import annotations

import argparse
import json
import sqlite3
import subprocess
import sys
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
DEFAULT_DB = BASE_DIR / "market_data.db"
CHARTS_DIR = BASE_DIR / "charts"

HTML_TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>__TITLE__</title>
<style>
  :root { color-scheme: dark; }
  body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: #0f1117; color: #e6edf3; }
  header { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 12px; padding: 14px 20px; border-bottom: 1px solid #21262d; }
  .title { font-size: 18px; font-weight: 600; }
  .meta { font-size: 13px; color: #8b949e; margin-left: 10px; }
  .controls { display: flex; gap: 6px; flex-wrap: wrap; align-items: center; }
  button { background: #161b22; color: #c9d1d9; border: 1px solid #30363d; border-radius: 6px; padding: 5px 10px; font-size: 12px; cursor: pointer; }
  button.active, button:hover { background: #1f6feb; border-color: #1f6feb; color: #fff; }
  #readout { padding: 8px 20px; font-size: 13px; color: #8b949e; min-height: 20px; font-variant-numeric: tabular-nums; }
  #wrap { padding: 0 16px 20px; }
  canvas { width: 100%; height: 72vh; display: block; background: #0d1117; border: 1px solid #21262d; border-radius: 8px; }
</style>
</head>
<body>
<header>
  <div><span class="title">__TITLE__</span><span class="meta">__SUBTITLE__</span></div>
  <div class="controls">
    <button data-range="21">1M</button>
    <button data-range="63">3M</button>
    <button data-range="252">1Y</button>
    <button data-range="1260">5Y</button>
    <button data-range="all" class="active">MAX</button>
    <span style="width:8px"></span>
    <button id="toggle-ma20">20D</button>
    <button id="toggle-ma50">50D</button>
    <button id="toggle-ma200">200D</button>
  </div>
</header>
<div id="readout">Hover over the chart to inspect values.</div>
<div id="wrap"><canvas id="chart"></canvas></div>
<script>
const ALL_DATA = __DATA_JSON__;
const IS_TICKER = __IS_TICKER__;
let range = "all";
let showMA = { 20: false, 50: false, 200: false };

function computeSMA(data, n) {
  const out = new Array(data.length).fill(null);
  let sum = 0;
  for (let i = 0; i < data.length; i++) {
    sum += data[i].v;
    if (i >= n) sum -= data[i - n].v;
    if (i >= n - 1) out[i] = sum / n;
  }
  return out;
}

const maAll = {
  20: IS_TICKER ? computeSMA(ALL_DATA, 20) : [],
  50: IS_TICKER ? computeSMA(ALL_DATA, 50) : [],
  200: IS_TICKER ? computeSMA(ALL_DATA, 200) : [],
};

const canvas = document.getElementById("chart");
const ctx = canvas.getContext("2d");
const readout = document.getElementById("readout");
let hoverIdx = -1;

function getSlice() {
  if (range === "all") return { start: 0, end: ALL_DATA.length };
  const n = parseInt(range, 10);
  return { start: Math.max(0, ALL_DATA.length - n), end: ALL_DATA.length };
}

function draw() {
  const dpr = window.devicePixelRatio || 1;
  const rect = canvas.getBoundingClientRect();
  canvas.width = Math.max(1, Math.floor(rect.width * dpr));
  canvas.height = Math.max(1, Math.floor(rect.height * dpr));
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

  const W = rect.width, H = rect.height;
  const pad = { l: 64, r: 18, t: 18, b: 30 };
  const plotW = W - pad.l - pad.r;
  const plotH = H - pad.t - pad.b;

  const { start, end } = getSlice();
  const slice = ALL_DATA.slice(start, end);
  if (slice.length === 0) return;

  let minV = Infinity, maxV = -Infinity;
  for (let i = 0; i < slice.length; i++) {
    const v = slice[i].v;
    if (v < minV) minV = v;
    if (v > maxV) maxV = v;
    for (const m of [20, 50, 200]) {
      if (showMA[m] && maAll[m][start + i] !== null) {
        const mv = maAll[m][start + i];
        if (mv < minV) minV = mv;
        if (mv > maxV) maxV = mv;
      }
    }
  }
  const margin = (maxV - minV) * 0.05 || 1;
  minV -= margin; maxV += margin;

  const xOf = (i) => pad.l + (slice.length === 1 ? plotW / 2 : (i / (slice.length - 1)) * plotW);
  const yOf = (v) => pad.t + plotH - ((v - minV) / (maxV - minV)) * plotH;

  ctx.clearRect(0, 0, W, H);
  ctx.strokeStyle = "#21262d";
  ctx.fillStyle = "#8b949e";
  ctx.font = "11px -apple-system, sans-serif";
  ctx.lineWidth = 1;

  for (let g = 0; g <= 5; g++) {
    const val = minV + (g / 5) * (maxV - minV);
    const y = yOf(val);
    ctx.beginPath(); ctx.moveTo(pad.l, y); ctx.lineTo(W - pad.r, y); ctx.stroke();
    ctx.textAlign = "right";
    ctx.fillText(val.toFixed(Math.abs(val) < 10 ? 2 : 1), pad.l - 8, y + 4);
  }

  ctx.textAlign = "center";
  const xTicks = Math.min(6, slice.length);
  for (let t = 0; t < xTicks; t++) {
    const i = Math.floor((t / Math.max(1, xTicks - 1)) * (slice.length - 1));
    ctx.fillText(slice[i].d, xOf(i), H - 10);
  }

  // Main series
  ctx.strokeStyle = "#58a6ff";
  ctx.lineWidth = 1.6;
  ctx.beginPath();
  for (let i = 0; i < slice.length; i++) {
    const x = xOf(i), y = yOf(slice[i].v);
    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
  }
  ctx.stroke();

  // Moving averages
  const maColors = { 20: "#f0883e", 50: "#a371f7", 200: "#3fb950" };
  for (const m of [20, 50, 200]) {
    if (!showMA[m]) continue;
    ctx.strokeStyle = maColors[m];
    ctx.lineWidth = 1.2;
    ctx.beginPath();
    let started = false;
    for (let i = 0; i < slice.length; i++) {
      const mv = maAll[m][start + i];
      if (mv === null) continue;
      const x = xOf(i), y = yOf(mv);
      if (!started) { ctx.moveTo(x, y); started = true; } else ctx.lineTo(x, y);
    }
    ctx.stroke();
  }

  if (hoverIdx >= 0 && hoverIdx < slice.length) {
    const pt = slice[hoverIdx];
    const x = xOf(hoverIdx), y = yOf(pt.v);
    ctx.strokeStyle = "#484f58";
    ctx.setLineDash([4, 4]);
    ctx.beginPath(); ctx.moveTo(x, pad.t); ctx.lineTo(x, pad.t + plotH); ctx.stroke();
    ctx.setLineDash([]);
    ctx.fillStyle = "#58a6ff";
    ctx.beginPath(); ctx.arc(x, y, 4, 0, Math.PI * 2); ctx.fill();
    readout.textContent = `${pt.d}   |   Value: ${pt.v.toFixed(4)}`;
  } else {
    const first = slice[0], last = slice[slice.length - 1];
    const chg = first.v !== 0 ? ((last.v / first.v - 1) * 100).toFixed(2) : "0.00";
    readout.textContent = `${first.d} → ${last.d}   |   Latest: ${last.v.toFixed(4)}   |   Range Change: ${chg}%`;
  }
}

document.querySelectorAll("button[data-range]").forEach(btn => {
  btn.addEventListener("click", () => {
    document.querySelectorAll("button[data-range]").forEach(b => b.classList.remove("active"));
    btn.classList.add("active");
    range = btn.dataset.range;
    hoverIdx = -1;
    draw();
  });
});

for (const m of [20, 50, 200]) {
  const btn = document.getElementById(`toggle-ma${m}`);
  if (!IS_TICKER) { btn.style.display = "none"; continue; }
  btn.addEventListener("click", () => {
    showMA[m] = !showMA[m];
    btn.classList.toggle("active", showMA[m]);
    draw();
  });
}

canvas.addEventListener("mousemove", (e) => {
  const rect = canvas.getBoundingClientRect();
  const { start, end } = getSlice();
  const len = end - start;
  if (len <= 0) return;
  const rel = (e.clientX - rect.left - 64) / (rect.width - 82);
  hoverIdx = Math.max(0, Math.min(len - 1, Math.round(rel * (len - 1))));
  draw();
});
canvas.addEventListener("mouseleave", () => { hoverIdx = -1; draw(); });
window.addEventListener("resize", draw);
draw();
</script>
</body>
</html>
"""


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate a lightweight HTML chart from market_data.db.")
    parser.add_argument("symbol", help="Ticker symbol (e.g. SMH) or FRED series ID (e.g. DFII10).")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB)
    parser.add_argument("--no-open", action="store_true", help="Do not auto-open in browser.")
    args = parser.parse_args()

    sym = args.symbol.strip()
    conn = sqlite3.connect(args.db)

    rows = conn.execute(
        "SELECT date, adj_close FROM daily_prices WHERE symbol = ? AND adj_close IS NOT NULL ORDER BY date",
        (sym.upper(),),
    ).fetchall()
    is_ticker = True
    subtitle = "Yahoo Finance Adj Close"

    if not rows:
        rows = conn.execute(
            "SELECT date, adj_close FROM daily_prices WHERE symbol = ? AND adj_close IS NOT NULL ORDER BY date",
            (sym,),
        ).fetchall()

    if not rows:
        rows = conn.execute(
            "SELECT date, value FROM fred_observations WHERE series_id = ? ORDER BY date",
            (sym.upper(),),
        ).fetchall()
        is_ticker = False
        subtitle = "FRED Macro Series"

    if not rows:
        print(f"No data found for '{sym}' in {args.db}", file=sys.stderr)
        sys.exit(1)

    data = [{"d": r[0], "v": float(r[1])} for r in rows]
    CHARTS_DIR.mkdir(exist_ok=True)
    safe_name = sym.upper().replace("^", "IDX_").replace("=", "_")
    out_path = CHARTS_DIR / f"{safe_name}.html"

    html = (
        HTML_TEMPLATE
        .replace("__TITLE__", sym.upper())
        .replace("__SUBTITLE__", f"{subtitle} • {len(data):,} points ({data[0]['d']} → {data[-1]['d']})")
        .replace("__DATA_JSON__", json.dumps(data))
        .replace("__IS_TICKER__", "true" if is_ticker else "false")
    )
    out_path.write_text(html, encoding="utf-8")
    print(f"Wrote {out_path} ({len(data):,} points)")
    if not args.no_open:
        subprocess.run(["open", str(out_path)], check=False)


if __name__ == "__main__":
    main()
