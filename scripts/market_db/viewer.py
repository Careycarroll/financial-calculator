#!/Users/careycarroll/roth-quant/.venv/bin/python3
"""Lightweight, zero-dependency local web viewer for market_data.db.

Usage:
  ./viewer.py
  ./viewer.py --port 8765 --no-open
"""
from __future__ import annotations

import argparse
import json
import sqlite3
import subprocess
import sys
import threading
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

BASE_DIR = Path(__file__).resolve().parent
DEFAULT_DB = BASE_DIR / "market_data.db"
UPDATER = BASE_DIR / "update_market_db.py"

REFRESH_LOCK = threading.Lock()
REFRESH_STATE = {
    "running": False,
    "last_exit": None,
    "last_output": "",
}

FRED_GUIDE = {
    "DFII10": {
        "meaning": "10-year inflation-adjusted (real) Treasury yield.",
        "impact": "Higher real yields pressure equity valuations (especially long-duration growth/tech) and strengthen USD. Falling real yields are a tailwind for stocks and gold (GLDM).",
    },
    "DGS2": {
        "meaning": "2-year Treasury yield, closely tracking market expectations for Fed policy over the next 24 months.",
        "impact": "Rapid spikes (+25 bps/21D) signal tighter policy and hurt risk assets. Falling DGS2 eases financial conditions and often precedes rate cuts.",
    },
    "DGS10": {
        "meaning": "Nominal 10-year Treasury benchmark yield (real yield + expected inflation).",
        "impact": "Drives mortgage rates, corporate borrowing costs, and equity-bond correlation. Sudden surges hurt both bonds and high-multiple equities.",
    },
    "T10Y2Y": {
        "meaning": "10-year minus 2-year Treasury yield spread (yield curve slope).",
        "impact": "Inversion (< 0) warns of tight policy and future slowdown. Bull-steepening from negative toward positive often signals Fed easing—watch alongside labor data.",
    },
    "FEDFUNDS": {
        "meaning": "Effective Federal Funds Rate — the overnight interest rate set by Fed policy.",
        "impact": "Sets the baseline yield for cash/T-bill sleeves like SGOV and BIL, and anchors borrowing costs across the entire economy.",
    },
    "RRPONTSYD": {
        "meaning": "Overnight Reverse Repo facility balance (excess cash parked at the Fed by money funds).",
        "impact": "Draining ON RRP adds liquidity to markets (bullish cushion). Once near zero, further QT pulls directly from bank reserves.",
    },
    "WTREGEN": {
        "meaning": "Treasury General Account (the U.S. government's checking account at the Fed).",
        "impact": "Rising TGA drains market liquidity (headwind); falling TGA injects liquidity into markets (tailwind). Combined with WALCL and RRPONTSYD for Net Liquidity.",
    },
    "T10YIE": {
        "meaning": "10-year market-implied breakeven inflation rate (DGS10 minus DFII10).",
        "impact": "Rising breakevens favor real assets, energy (XLE), copper (COPX), and managed futures (DBMF). Falling breakevens favor disinflationary growth/quality.",
    },
    "T5YIFR": {
        "meaning": "5-year, 5-year forward inflation expectation (market view of long-run inflation).",
        "impact": "Shows whether inflation expectations remain anchored (~2.0%–2.5%). Unanchored spikes raise odds of hawkish Fed surprises.",
    },
    "CPIAUCSL": {
        "meaning": "Headline Consumer Price Index (monthly level of consumer prices including food & energy).",
        "impact": "Hotter-than-expected trends keep yields elevated and limit Fed cuts; cooling trends support equity multiple expansion.",
    },
    "PCEPILFE": {
        "meaning": "Core PCE Price Index (ex-food & energy) — the Federal Reserve's preferred inflation gauge.",
        "impact": "Directly shapes Fed policy direction. Sustained deceleration gives the Fed room to ease; sticky readings keep rates higher for longer.",
    },
    "ICSA": {
        "meaning": "Weekly Initial Jobless Claims — real-time measure of new layoffs.",
        "impact": "Low/falling claims support cyclical risk-on exposure. Sustained spikes (+12% YoY on 4W MA) signal labor weakening and favor defensive sleeves (SGOV, DBMF).",
    },
    "UNRATE": {
        "meaning": "U.S. headline unemployment rate (monthly).",
        "impact": "Low and stable supports expansion. Rapid upward moves historically align with recessionary drawdowns and credit widening.",
    },
    "SAHMREALTIME": {
        "meaning": "Real-time Sahm Rule Recession Indicator (tracks rapid rises in unemployment vs. its 12M low).",
        "impact": "Readings >= 0.50 historically mark recession onset (>= 0.30 is an early warning in v5.1). Favors raising Tier 2 SGOV and crisis alpha (DBMF).",
    },
    "MANEMP": {
        "meaning": "All Employees in Manufacturing (monthly payroll count; replaces CES3000000001).",
        "impact": "Cyclical barometer for industrial demand and capex. Rising trends support XLI, COPX, and risk-on tilts; sustained declines warn of slowdown.",
    },
    "INDPRO": {
        "meaning": "Industrial Production Index (monthly real output of manufacturing, mining, and utilities).",
        "impact": "Broad growth gauge. Expanding production supports cyclicals, energy (XLE), and equities; contractions favor defensive positioning.",
    },
    "BAMLH0A0HYM2": {
        "meaning": "ICE BofA U.S. High Yield Option-Adjusted Spread (extra yield demanded over Treasuries).",
        "impact": "Below 300 bps = calm credit/risk-on. Rapid widening (+60 bps/21D or > 400 bps) is a major stress trigger — rotate toward SGOV and DBMF.",
    },
    "DTWEXBGS": {
        "meaning": "Nominal Broad U.S. Dollar Index (trade-weighted USD against major & EM currencies).",
        "impact": "A surging dollar tightens global liquidity and pressures commodities, gold (GLDM), and unhedged international ETFs (EFA). A weaker USD is a broad tailwind.",
    },
    "M2SL": {
        "meaning": "M2 Money Supply (cash, checking, savings, and retail money market funds).",
        "impact": "Expanding M2 liquidity generally supports long-term asset appreciation and inflation hedges; contracting M2 creates a liquidity drag.",
    },
    "WALCL": {
        "meaning": "Federal Reserve Total Assets (balance sheet size).",
        "impact": "Expanding (QE) injects liquidity and boosts risk assets; shrinking (QT) gradually removes liquidity unless offset by falling RRP or TGA.",
    },
    "NFCI": {
        "meaning": "Chicago Fed National Financial Conditions Index (credit, leverage, and market risk).",
        "impact": "Below 0 = looser-than-average financial conditions (bullish). Above 0 and rising = tightening stress (defensive).",
    },
}

HTML_PAGE = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Investment Database Viewer</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: #0f1117; color: #e6edf3; height: 100vh; display: flex; flex-direction: column; }
  header { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 10px; padding: 10px 16px; border-bottom: 1px solid #21262d; background: #161b22; }
  .brand { font-size: 15px; font-weight: 600; }
  .sub { font-size: 12px; color: #8b949e; margin-left: 8px; }
  .hdr-right { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  button, select, input { background: #0d1117; color: #e6edf3; border: 1px solid #30363d; border-radius: 6px; padding: 5px 10px; font-size: 12px; }
  button { cursor: pointer; }
  button:hover, button.active { background: #1f6feb; border-color: #1f6feb; color: #fff; }
  button:disabled { opacity: 0.55; cursor: not-allowed; }
  .layout { flex: 1; display: flex; min-height: 0; }
  aside { width: 270px; border-right: 1px solid #21262d; display: flex; flex-direction: column; background: #0d1117; min-height: 0; }
  .filters { padding: 10px; display: flex; flex-direction: column; gap: 8px; border-bottom: 1px solid #21262d; }
  .filters input, .filters select { width: 100%; }
  #list { flex: 1; overflow-y: auto; padding: 4px 0; }
  .item { padding: 7px 12px; cursor: pointer; display: flex; justify-content: space-between; align-items: center; font-size: 13px; border-left: 3px solid transparent; }
  .item:hover { background: #161b22; }
  .item.selected { background: #161b22; border-left-color: #58a6ff; }
  .item .tag { font-size: 10px; color: #8b949e; }
  main { flex: 1; display: flex; flex-direction: column; min-width: 0; min-height: 0; padding: 12px 16px; gap: 8px; overflow-y: auto; }
  .toolbar { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 8px; }
  .title-block { display: flex; align-items: baseline; gap: 10px; flex-wrap: wrap; }
  #symTitle { font-size: 20px; font-weight: 600; }
  #symMeta { font-size: 12px; color: #8b949e; }
  .controls { display: flex; gap: 5px; flex-wrap: wrap; align-items: center; }
  #readout { font-size: 13px; color: #8b949e; min-height: 18px; font-variant-numeric: tabular-nums; }
  #overlayChips { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
  .chip { display: inline-flex; align-items: center; gap: 6px; font-size: 11px; padding: 3px 8px; border-radius: 999px; background: #161b22; border: 1px solid #30363d; }
  .chip .dot { width: 8px; height: 8px; border-radius: 50%; display: inline-block; }
  .chip .x { cursor: pointer; color: #8b949e; font-weight: bold; }
  .chip .x:hover { color: #fff; }
  #guideBox { display: none; padding: 10px 14px; background: #161b22; border: 1px solid #21262d; border-radius: 8px; font-size: 12.5px; line-height: 1.45; color: #c9d1d9; }
  #guideBox strong { color: #e6edf3; }
  canvas { width: 100%; height: 62vh; min-height: 280px; display: block; background: #0d1117; border: 1px solid #21262d; border-radius: 8px; }
  table { width: 100%; border-collapse: collapse; font-size: 12px; font-variant-numeric: tabular-nums; }
  th, td { text-align: left; padding: 6px 8px; border-bottom: 1px solid #21262d; }
  th { color: #8b949e; font-weight: 600; position: sticky; top: 0; background: #0f1117; }
  .pos { color: #3fb950; }
  .neg { color: #f85149; }
  #corrPanel { display: none; flex: 1; overflow-y: auto; }
  #chartPanel { display: flex; flex-direction: column; gap: 8px; flex: 1; }
  #refreshStatus { font-size: 12px; color: #8b949e; }
  @media (max-width: 768px) {
    .layout { flex-direction: column; }
    aside { width: 100%; max-height: 36vh; border-right: none; border-bottom: 1px solid #21262d; }
    canvas { height: 48vh; }
  }
</style>
</head>
<body>
<header>
  <div>
    <span class="brand">Investment Database</span>
    <span class="sub" id="dbSummary">Loading...</span>
  </div>
  <div class="hdr-right">
    <button id="tabChart" class="active">Chart</button>
    <button id="tabCorr">Correlations</button>
    <span id="refreshStatus"></span>
    <button id="btnBuild" style="display:none;">Build DB</button>
    <button id="btnRefresh">Refresh DB</button>
  </div>
</header>
<div class="layout">
  <aside>
    <div class="filters">
      <input id="search" type="search" placeholder="Search ticker or FRED series..." autocomplete="off">
      <select id="groupFilter">
        <option value="all">All Symbols</option>
        <option value="tier1_core">tier1_core</option>
        <option value="tier1_challenger">tier1_challenger</option>
        <option value="tier2_tactical">tier2_tactical</option>
        <option value="tier2_watchlist">tier2_watchlist</option>
        <option value="benchmark_only">benchmark_only</option>
        <option value="fred">FRED Macro</option>
      </select>
    </div>
    <div id="list"></div>
  </aside>
  <main>
    <div id="chartPanel">
      <div class="toolbar">
        <div class="title-block">
          <span id="symTitle">SMH</span>
          <span id="symMeta"></span>
        </div>
        <div class="controls">
          <button data-range="21">1M</button>
          <button data-range="63">3M</button>
          <button data-range="252">1Y</button>
          <button data-range="1260">5Y</button>
          <button data-range="all" class="active">MAX</button>
          <span style="width:6px"></span>
          <button id="ma20">20D</button>
          <button id="ma50">50D</button>
          <button id="ma200">200D</button>
        </div>
      </div>
      <div id="overlayChips"></div>
      <div id="readout">Select a symbol to inspect. (Shift-click any symbol to overlay.)</div>
      <canvas id="chart"></canvas>
      <div id="guideBox"></div>
    </div>
    <div id="corrPanel">
      <div class="toolbar" style="margin-bottom:8px;">
        <div class="title-block">
          <span style="font-size:16px;font-weight:600;">Tier 1 Core Correlations</span>
          <span id="corrMeta" style="font-size:12px;color:#8b949e;"></span>
        </div>
        <div class="controls">
          <button data-window="21" class="active">21D</button>
          <button data-window="63">63D</button>
          <input id="corrFilter" placeholder="Filter symbol..." style="width:140px;">
        </div>
      </div>
      <table>
        <thead>
          <tr><th>Symbol A</th><th>Symbol B</th><th>Latest</th><th>1M Ago</th><th>Δ (1M)</th></tr>
        </thead>
        <tbody id="corrBody"></tbody>
      </table>
    </div>
  </main>
</div>
<script>
let catalog = [];
let selected = null;
let seriesList = []; // [{ id, kind, data, meta, guide, color }]
const PALETTE = ["#58a6ff", "#f0883e", "#3fb950", "#a371f7", "#f778ba", "#e3b341", "#56d4dd", "#ff7b72"];
let range = "all";
let showMA = { 20: false, 50: false, 200: false };
let maAll = { 20: [], 50: [], 200: [] };
let hoverIdx = -1;
let measureA = null; // date string
let measureB = null; // date string
let corrRows = [];
let corrWindow = 21;

const canvas = document.getElementById("chart");
const ctx = canvas.getContext("2d");

async function loadStatus() {
  const res = await fetch("/api/status");
  const s = await res.json();
  const buildBtn = document.getElementById("btnBuild");
  const refreshBtn = document.getElementById("btnRefresh");
  if (!s.exists) {
    document.getElementById("dbSummary").textContent = "Database not built yet";
    document.getElementById("readout").textContent = "Click 'Build DB' to initialize market_data.db from local CSVs.";
    buildBtn.style.display = "";
    refreshBtn.style.display = "none";
    return false;
  }
  buildBtn.style.display = "none";
  refreshBtn.style.display = "";
  document.getElementById("dbSummary").textContent =
    `${s.tickers} tickers • ${s.fred} FRED • ${s.latest_date || "—"}`;
  return true;
}

async function loadCatalog() {
  const res = await fetch("/api/catalog");
  catalog = await res.json();
  renderList();
  if (!selected && catalog.length) {
    const def = catalog.find(x => x.id === "SMH") || catalog[0];
    selectSymbol(def.id, def.kind);
  }
}

function renderList() {
  const q = document.getElementById("search").value.trim().toUpperCase();
  const g = document.getElementById("groupFilter").value;
  const listEl = document.getElementById("list");
  listEl.innerHTML = "";
  const filtered = catalog.filter(item => {
    if (g !== "all" && item.group !== g) return false;
    if (q && !item.id.toUpperCase().includes(q) && !(item.label || "").toUpperCase().includes(q)) return false;
    return true;
  }).slice(0, 400);

  for (const item of filtered) {
    const div = document.createElement("div");
    const isActive = seriesList.some(s => s.id === item.id);
    div.className = "item" + (isActive ? " selected" : "");
    div.innerHTML = `<span>${item.id}</span><span class="tag">${item.group}</span>`;
    div.onclick = (e) => selectSymbol(item.id, item.kind, e.shiftKey);
    listEl.appendChild(div);
  }
}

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

function renderChips() {
  const el = document.getElementById("overlayChips");
  el.innerHTML = "";
  if (seriesList.length < 2) return;
  for (const s of seriesList) {
    const chip = document.createElement("span");
    chip.className = "chip";
    chip.innerHTML = `<span class="dot" style="background:${s.color}"></span><span>${s.id}</span><span class="x" title="Remove">×</span>`;
    chip.querySelector(".x").onclick = () => {
      seriesList = seriesList.filter(x => x.id !== s.id);
      if (seriesList.length) {
        selected = seriesList[0].id;
        updateSingleMeta();
      }
      renderList();
      renderChips();
      draw();
    };
    el.appendChild(chip);
  }
}

function updateSingleMeta() {
  const primary = seriesList[0];
  const isSingleTicker = seriesList.length === 1 && primary && primary.kind === "ticker";
  if (seriesList.length === 1 && primary) {
    document.getElementById("symTitle").textContent = primary.id;
    document.getElementById("symMeta").textContent = primary.meta || "";
    maAll = {
      20: isSingleTicker ? computeSMA(primary.data, 20) : [],
      50: isSingleTicker ? computeSMA(primary.data, 50) : [],
      200: isSingleTicker ? computeSMA(primary.data, 200) : [],
    };
  } else {
    document.getElementById("symTitle").textContent = seriesList.map(s => s.id).join(" vs ");
    document.getElementById("symMeta").textContent = "Normalized % return from window start • Shift-click to add";
    maAll = { 20: [], 50: [], 200: [] };
  }
  const guideBox = document.getElementById("guideBox");
  if (seriesList.length === 1 && primary && primary.guide) {
    guideBox.innerHTML = `<div><strong>What it measures:</strong> ${primary.guide.meaning}</div><div style="margin-top:4px;"><strong>Portfolio impact:</strong> ${primary.guide.impact}</div>`;
    guideBox.style.display = "block";
  } else {
    guideBox.style.display = "none";
  }
  for (const m of [20, 50, 200]) {
    document.getElementById(`ma${m}`).style.display = isSingleTicker ? "" : "none";
  }
}

async function selectSymbol(id, kind, append = false) {
  if (append && seriesList.some(s => s.id === id)) return;
  const res = await fetch(`/api/series?id=${encodeURIComponent(id)}&kind=${encodeURIComponent(kind)}`);
  const payload = await res.json();
  const entry = {
    id,
    kind,
    data: payload.data || [],
    meta: payload.meta || "",
    guide: payload.guide || null,
    color: PALETTE[append ? (seriesList.length % PALETTE.length) : 0],
  };
  if (append) {
    seriesList.push(entry);
  } else {
    selected = id;
    seriesList = [entry];
  }
  renderList();
  renderChips();
  updateSingleMeta();
  hoverIdx = -1;
  switchTab("chart");
  draw();
}

function getAlignedDates() {
  if (!seriesList.length) return [];
  const maps = seriesList.map(s => {
    const m = new Map();
    for (const pt of s.data) m.set(pt.d, pt.v);
    return m;
  });
  let dates = seriesList[0].data.map(p => p.d);
  if (seriesList.length > 1) {
    dates = dates.filter(d => maps.every(m => m.has(d)));
  }
  const n = range === "all" ? dates.length : parseInt(range, 10);
  const sliced = dates.slice(Math.max(0, dates.length - n));
  return { dates: sliced, maps, fullLen: dates.length };
}

function draw() {
  const dpr = window.devicePixelRatio || 1;
  const rect = canvas.getBoundingClientRect();
  if (rect.width < 10 || rect.height < 10) return;
  canvas.width = Math.floor(rect.width * dpr);
  canvas.height = Math.floor(rect.height * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

  const W = rect.width, H = rect.height;
  const pad = { l: 64, r: 16, t: 16, b: 28 };
  const plotW = W - pad.l - pad.r, plotH = H - pad.t - pad.b;

  ctx.clearRect(0, 0, W, H);
  if (!seriesList.length) return;

  const isMulti = seriesList.length > 1;
  const { dates, maps, fullLen } = getAlignedDates();
  if (!dates.length) return;
  const startOffset = fullLen - dates.length;
  const isSingleTicker = !isMulti && seriesList[0].kind === "ticker";

  const plotted = seriesList.map((s, si) => {
    const base = maps[si].get(dates[0]);
    const vals = dates.map(d => {
      const v = maps[si].get(d);
      return isMulti ? (base !== 0 ? (v / base - 1) * 100 : 0) : v;
    });
    return { ...s, vals, rawBase: base };
  });

  let minV = Infinity, maxV = -Infinity;
  for (const p of plotted) {
    for (const v of p.vals) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
  }
  if (isSingleTicker) {
    for (const m of [20, 50, 200]) {
      if (!showMA[m]) continue;
      for (let i = 0; i < dates.length; i++) {
        const mv = maAll[m][startOffset + i];
        if (mv !== null) {
          if (mv < minV) minV = mv;
          if (mv > maxV) maxV = mv;
        }
      }
    }
  }
  const margin = (maxV - minV) * 0.05 || 1;
  minV -= margin; maxV += margin;
  const xOf = (i) => pad.l + (dates.length === 1 ? plotW / 2 : (i / (dates.length - 1)) * plotW);
  const yOf = (v) => pad.t + plotH - ((v - minV) / (maxV - minV)) * plotH;

  ctx.strokeStyle = "#21262d";
  ctx.fillStyle = "#8b949e";
  ctx.font = "11px -apple-system, sans-serif";
  for (let g = 0; g <= 5; g++) {
    const val = minV + (g / 5) * (maxV - minV);
    const y = yOf(val);
    ctx.beginPath(); ctx.moveTo(pad.l, y); ctx.lineTo(W - pad.r, y); ctx.stroke();
    ctx.textAlign = "right";
    const lbl = isMulti ? `${val >= 0 ? "+" : ""}${val.toFixed(1)}%` : val.toFixed(Math.abs(val) < 10 ? 2 : 1);
    ctx.fillText(lbl, pad.l - 8, y + 4);
  }
  ctx.textAlign = "center";
  const xTicks = Math.min(6, dates.length);
  for (let t = 0; t < xTicks; t++) {
    const i = Math.floor((t / Math.max(1, xTicks - 1)) * (dates.length - 1));
    ctx.fillText(dates[i], xOf(i), H - 8);
  }

  for (const p of plotted) {
    ctx.strokeStyle = p.color;
    ctx.lineWidth = 1.6;
    ctx.beginPath();
    for (let i = 0; i < dates.length; i++) {
      const x = xOf(i), y = yOf(p.vals[i]);
      if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
    }
    ctx.stroke();
  }

  if (isSingleTicker) {
    const maColors = { 20: "#f0883e", 50: "#a371f7", 200: "#3fb950" };
    for (const m of [20, 50, 200]) {
      if (!showMA[m]) continue;
      ctx.strokeStyle = maColors[m];
      ctx.lineWidth = 1.2;
      ctx.beginPath();
      let started = false;
      for (let i = 0; i < dates.length; i++) {
        const mv = maAll[m][startOffset + i];
        if (mv === null) continue;
        const x = xOf(i), y = yOf(mv);
        if (!started) { ctx.moveTo(x, y); started = true; } else ctx.lineTo(x, y);
      }
      ctx.stroke();
    }
  }

  const readout = document.getElementById("readout");
  if (hoverIdx >= 0 && hoverIdx < dates.length) {
    const x = xOf(hoverIdx);
    ctx.strokeStyle = "#484f58";
    ctx.setLineDash([4, 4]);
    ctx.beginPath(); ctx.moveTo(x, pad.t); ctx.lineTo(x, pad.t + plotH); ctx.stroke();
    ctx.setLineDash([]);
    const parts = plotted.map(p => {
      const v = p.vals[hoverIdx];
      ctx.fillStyle = p.color;
      ctx.beginPath(); ctx.arc(x, yOf(v), 3.5, 0, Math.PI * 2); ctx.fill();
      return isMulti ? `${p.id}: ${v >= 0 ? "+" : ""}${v.toFixed(2)}%` : `${p.id}: ${v.toFixed(4)}`;
    });
    readout.textContent = `${dates[hoverIdx]}   |   ${parts.join("   •   ")}`;

    // Floating tooltip box following the crosshair
    const lines = [{ text: dates[hoverIdx], color: "#8b949e", bold: true }];
    for (const p of plotted) {
      const v = p.vals[hoverIdx];
      lines.push({
        text: isMulti ? `${p.id}: ${v >= 0 ? "+" : ""}${v.toFixed(2)}%` : `${p.id}: ${v.toFixed(4)}`,
        color: p.color,
        bold: false,
      });
    }
    ctx.font = "12px -apple-system, sans-serif";
    const lineH = 17;
    const padX = 10, padY = 8;
    let boxW = 0;
    for (const l of lines) {
      boxW = Math.max(boxW, ctx.measureText(l.text).width);
    }
    boxW += padX * 2 + 12;
    const boxH = lines.length * lineH + padY * 2 - 3;
    const gap = 14;
    let bx = x + gap;
    if (bx + boxW > W - pad.r) bx = x - gap - boxW;
    if (bx < pad.l) bx = pad.l;
    const anchorY = yOf(plotted[0].vals[hoverIdx]);
    let by = anchorY - boxH / 2;
    by = Math.max(pad.t + 4, Math.min(pad.t + plotH - boxH - 4, by));

    ctx.fillStyle = "rgba(22, 27, 34, 0.94)";
    ctx.strokeStyle = "#30363d";
    ctx.lineWidth = 1;
    ctx.beginPath();
    if (ctx.roundRect) ctx.roundRect(bx, by, boxW, boxH, 6);
    else ctx.rect(bx, by, boxW, boxH);
    ctx.fill();
    ctx.stroke();

    ctx.textAlign = "left";
    lines.forEach((l, i) => {
      const ty = by + padY + 11 + i * lineH;
      if (i > 0) {
        ctx.fillStyle = l.color;
        ctx.beginPath(); ctx.arc(bx + padX + 3, ty - 4, 3, 0, Math.PI * 2); ctx.fill();
        ctx.fillStyle = "#e6edf3";
        ctx.fillText(l.text, bx + padX + 12, ty);
      } else {
        ctx.fillStyle = l.color;
        ctx.fillText(l.text, bx + padX, ty);
      }
    });
  } else if (isMulti) {
    const parts = plotted.map(p => {
      const last = p.vals[p.vals.length - 1];
      return `${p.id}: ${last >= 0 ? "+" : ""}${last.toFixed(2)}%`;
    });
    readout.textContent = `${dates[0]} → ${dates[dates.length - 1]}   |   ${parts.join("   •   ")}`;
  } else {
    const v0 = plotted[0].vals[0], v1 = plotted[0].vals[plotted[0].vals.length - 1];
    const chg = v0 !== 0 ? ((v1 / v0 - 1) * 100).toFixed(2) : "0.00";
    readout.textContent = `${dates[0]} → ${dates[dates.length - 1]}   |   Latest: ${v1.toFixed(4)}   |   Range Change: ${chg}%`;
  }

  // Click-to-measure overlay (two points)
  if (measureA) {
    const ia = dates.indexOf(measureA);
    const ib = measureB ? dates.indexOf(measureB) : hoverIdx;
    if (ia >= 0) {
      const xa = xOf(ia);
      ctx.strokeStyle = "#e3b341";
      ctx.lineWidth = 1.2;
      ctx.setLineDash([4, 3]);
      ctx.beginPath(); ctx.moveTo(xa, pad.t); ctx.lineTo(xa, pad.t + plotH); ctx.stroke();
      ctx.setLineDash([]);
      if (ib >= 0 && ib !== ia) {
        const i1 = Math.min(ia, ib), i2 = Math.max(ia, ib);
        const x1 = xOf(i1), x2 = xOf(i2);
        ctx.fillStyle = "rgba(227, 179, 65, 0.12)";
        ctx.fillRect(x1, pad.t, x2 - x1, plotH);
        ctx.strokeStyle = "#e3b341";
        ctx.setLineDash([4, 3]);
        ctx.beginPath(); ctx.moveTo(x2, pad.t); ctx.lineTo(x2, pad.t + plotH); ctx.stroke();
        ctx.setLineDash([]);
        const bars = i2 - i1;
        if (!isMulti) {
          const v1 = plotted[0].vals[i1], v2 = plotted[0].vals[i2];
          const diff = v2 - v1;
          const pct = v1 !== 0 ? (v2 / v1 - 1) * 100 : 0;
          readout.textContent = `MEASURE: ${dates[i1]} → ${dates[i2]} (${bars} bars)   |   ${v1.toFixed(4)} → ${v2.toFixed(4)}   |   Δ ${diff >= 0 ? "+" : ""}${diff.toFixed(4)} (${pct >= 0 ? "+" : ""}${pct.toFixed(2)}%)   [click again or Esc to clear]`;
        } else {
          const parts = plotted.map((p, si) => {
            const rv1 = maps[si].get(dates[i1]), rv2 = maps[si].get(dates[i2]);
            const pct = rv1 !== 0 ? (rv2 / rv1 - 1) * 100 : 0;
            return `${p.id}: ${pct >= 0 ? "+" : ""}${pct.toFixed(2)}%`;
          });
          readout.textContent = `MEASURE: ${dates[i1]} → ${dates[i2]} (${bars} bars)   |   ${parts.join("   •   ")}   [click again or Esc to clear]`;
        }
      } else {
        readout.textContent = `MEASURE: Start ${measureA} — click a second point (Esc to cancel)`;
      }
    }
  }
}

async function loadCorr() {
  const res = await fetch(`/api/correlations?window=${corrWindow}`);
  const payload = await res.json();
  corrRows = payload.rows || [];
  document.getElementById("corrMeta").textContent = payload.meta || "";
  renderCorr();
}

function renderCorr() {
  const q = document.getElementById("corrFilter").value.trim().toUpperCase();
  const tbody = document.getElementById("corrBody");
  tbody.innerHTML = "";
  for (const r of corrRows) {
    if (q && !r.a.includes(q) && !r.b.includes(q)) continue;
    const dCls = r.delta > 0.05 ? "pos" : (r.delta < -0.05 ? "neg" : "");
    const tr = document.createElement("tr");
    tr.innerHTML = `<td>${r.a}</td><td>${r.b}</td><td>${r.latest.toFixed(3)}</td><td>${r.prev !== null ? r.prev.toFixed(3) : "—"}</td><td class="${dCls}">${r.delta !== null ? (r.delta >= 0 ? "+" : "") + r.delta.toFixed(3) : "—"}</td>`;
    tbody.appendChild(tr);
  }
}

function switchTab(tab) {
  const isChart = (tab === "chart");
  document.getElementById("chartPanel").style.display = isChart ? "flex" : "none";
  document.getElementById("corrPanel").style.display = isChart ? "none" : "block";
  document.getElementById("tabChart").classList.toggle("active", isChart);
  document.getElementById("tabCorr").classList.toggle("active", !isChart);
  if (!isChart) loadCorr();
  else draw();
}

async function pollRefresh() {
  const res = await fetch("/api/refresh/status");
  const s = await res.json();
  const btn = document.getElementById("btnRefresh");
  const buildBtn = document.getElementById("btnBuild");
  const st = document.getElementById("refreshStatus");
  btn.disabled = s.running;
  buildBtn.disabled = s.running;
  if (s.running) {
    st.textContent = "Working...";
    setTimeout(pollRefresh, 2000);
  } else if (s.last_exit === 0) {
    st.textContent = "Done";
    await loadStatus();
    await loadCatalog();
  } else if (s.last_exit !== null) {
    st.textContent = `Failed (exit ${s.last_exit})`;
  }
}

document.getElementById("btnRefresh").onclick = async () => {
  await fetch("/api/refresh", { method: "POST" });
  pollRefresh();
};
document.getElementById("btnBuild").onclick = async () => {
  await fetch("/api/build", { method: "POST" });
  pollRefresh();
};
document.getElementById("tabChart").onclick = () => switchTab("chart");
document.getElementById("tabCorr").onclick = () => switchTab("corr");
document.getElementById("search").oninput = renderList;
document.getElementById("groupFilter").onchange = renderList;
document.getElementById("corrFilter").oninput = renderCorr;

document.querySelectorAll("button[data-range]").forEach(btn => {
  btn.onclick = () => {
    document.querySelectorAll("button[data-range]").forEach(b => b.classList.remove("active"));
    btn.classList.add("active");
    range = btn.dataset.range;
    hoverIdx = -1;
    draw();
  };
});
document.querySelectorAll("button[data-window]").forEach(btn => {
  btn.onclick = () => {
    document.querySelectorAll("button[data-window]").forEach(b => b.classList.remove("active"));
    btn.classList.add("active");
    corrWindow = parseInt(btn.dataset.window, 10);
    loadCorr();
  };
});
for (const m of [20, 50, 200]) {
  document.getElementById(`ma${m}`).onclick = () => {
    showMA[m] = !showMA[m];
    document.getElementById(`ma${m}`).classList.toggle("active", showMA[m]);
    draw();
  };
}
canvas.addEventListener("mousemove", (e) => {
  const rect = canvas.getBoundingClientRect();
  const aligned = getAlignedDates();
  const len = aligned.dates ? aligned.dates.length : 0;
  if (!len) return;
  const rel = (e.clientX - rect.left - 64) / (rect.width - 80);
  hoverIdx = Math.max(0, Math.min(len - 1, Math.round(rel * (len - 1))));
  draw();
});
canvas.addEventListener("click", (e) => {
  const rect = canvas.getBoundingClientRect();
  const aligned = getAlignedDates();
  const dates = aligned.dates || [];
  if (!dates.length) return;
  const rel = (e.clientX - rect.left - 64) / (rect.width - 80);
  const idx = Math.max(0, Math.min(dates.length - 1, Math.round(rel * (dates.length - 1))));
  const dt = dates[idx];
  if (!measureA || (measureA && measureB)) {
    measureA = dt;
    measureB = null;
  } else {
    measureB = dt;
  }
  draw();
});
window.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && (measureA || measureB)) {
    measureA = null;
    measureB = null;
    draw();
  }
});
canvas.addEventListener("mouseleave", () => { hoverIdx = -1; draw(); });
window.addEventListener("resize", draw);

loadStatus();
loadCatalog();
</script>
</body>
</html>
"""


def make_handler(db_path: Path):
    def get_conn() -> sqlite3.Connection:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
        conn.row_factory = sqlite3.Row
        return conn

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            pass

        def send_json(self, payload, status=200):
            body = json.dumps(payload).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            parsed = urlparse(self.path)
            qs = parse_qs(parsed.query)

            if parsed.path == "/":
                body = HTML_PAGE.encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return

            if parsed.path == "/api/status":
                if not db_path.exists():
                    self.send_json({"exists": False, "tickers": 0, "fred": 0, "latest_date": None})
                    return
                conn = get_conn()
                tickers = conn.execute("SELECT COUNT(*) FROM tickers WHERE active = 1").fetchone()[0]
                fred = conn.execute("SELECT COUNT(*) FROM fred_series WHERE active = 1").fetchone()[0]
                latest = conn.execute("SELECT MAX(date) FROM daily_prices").fetchone()[0]
                conn.close()
                self.send_json({"exists": True, "tickers": tickers, "fred": fred, "latest_date": latest})
                return

            if parsed.path == "/api/catalog":
                if not db_path.exists():
                    self.send_json([])
                    return
                conn = get_conn()
                items = [
                    {"id": r["symbol"], "group": r["sleeve_eligible"], "kind": "ticker", "label": r["asset_class"]}
                    for r in conn.execute(
                        "SELECT symbol, asset_class, sleeve_eligible FROM tickers WHERE active = 1 ORDER BY "
                        "CASE sleeve_eligible WHEN 'tier1_core' THEN 1 WHEN 'tier2_tactical' THEN 2 "
                        "WHEN 'benchmark_only' THEN 3 WHEN 'tier1_challenger' THEN 4 ELSE 5 END, symbol"
                    ).fetchall()
                ]
                items.extend(
                    {"id": r["series_id"], "group": "fred", "kind": "fred", "label": r["description"] or ""}
                    for r in conn.execute("SELECT series_id, description FROM fred_series WHERE active = 1 ORDER BY series_id").fetchall()
                )
                conn.close()
                self.send_json(items)
                return

            if parsed.path == "/api/series":
                sym = (qs.get("id", [""])[0]).strip()
                kind = (qs.get("kind", ["ticker"])[0]).strip()
                conn = get_conn()
                if kind == "fred":
                    rows = conn.execute(
                        "SELECT date, value FROM fred_observations WHERE series_id = ? ORDER BY date",
                        (sym,),
                    ).fetchall()
                    meta_row = conn.execute("SELECT description FROM fred_series WHERE series_id = ?", (sym,)).fetchone()
                    desc = meta_row["description"] if meta_row and meta_row["description"] else "FRED Macro Series"
                    data = [{"d": r["date"], "v": float(r["value"])} for r in rows]
                    meta = f"{desc} • {len(data):,} pts"
                    guide = FRED_GUIDE.get(sym)
                else:
                    rows = conn.execute(
                        "SELECT date, adj_close FROM daily_prices WHERE symbol = ? AND adj_close IS NOT NULL ORDER BY date",
                        (sym,),
                    ).fetchall()
                    data = [{"d": r["date"], "v": float(r["adj_close"])} for r in rows]
                    meta = f"Adj Close • {len(data):,} pts"
                    guide = None
                conn.close()
                self.send_json({"data": data, "meta": meta, "guide": guide})
                return

            if parsed.path == "/api/correlations":
                win = int(qs.get("window", ["21"])[0])
                conn = get_conn()
                dates = [
                    r[0]
                    for r in conn.execute(
                        "SELECT DISTINCT as_of_date FROM correlation_snapshots WHERE window_days = ? ORDER BY as_of_date DESC LIMIT 2",
                        (win,),
                    ).fetchall()
                ]
                out = []
                meta = ""
                if dates:
                    latest_dt = dates[0]
                    prev_dt = dates[1] if len(dates) > 1 else None
                    meta = f"{latest_dt} vs {prev_dt or '—'}"
                    prev_map = {}
                    if prev_dt:
                        for r in conn.execute(
                            "SELECT symbol_a, symbol_b, corr FROM correlation_snapshots WHERE window_days = ? AND as_of_date = ?",
                            (win, prev_dt),
                        ).fetchall():
                            prev_map[(r["symbol_a"], r["symbol_b"])] = float(r["corr"])
                    for r in conn.execute(
                        "SELECT symbol_a, symbol_b, corr FROM correlation_snapshots "
                        "WHERE window_days = ? AND as_of_date = ? AND symbol_a != symbol_b ORDER BY corr DESC",
                        (win, latest_dt),
                    ).fetchall():
                        key = (r["symbol_a"], r["symbol_b"])
                        pv = prev_map.get(key)
                        lv = float(r["corr"])
                        out.append({
                            "a": key[0],
                            "b": key[1],
                            "latest": lv,
                            "prev": pv,
                            "delta": (lv - pv) if pv is not None else None,
                        })
                conn.close()
                self.send_json({"meta": meta, "rows": out})
                return

            if parsed.path == "/api/refresh/status":
                self.send_json(REFRESH_STATE)
                return

            self.send_json({"error": "Not found"}, status=404)

        def do_POST(self):
            if self.path == "/api/build":
                if not REFRESH_LOCK.acquire(blocking=False):
                    self.send_json({"started": False, "running": True})
                    return
                REFRESH_STATE["running"] = True
                REFRESH_STATE["last_exit"] = None

                def build_job():
                    try:
                        cmd = [sys.executable, str(UPDATER), "--db", str(db_path), "--init"]
                        t1 = BASE_DIR / "etf_tier1_10m.csv"
                        t2 = BASE_DIR / "etf_tier2_5m_to_10m.csv"
                        out_parts = []
                        code = 0
                        # 1) Initialize schema & seed core/macro/FRED (no download yet if CSVs exist)
                        if t1.exists() or t2.exists():
                            p0 = subprocess.run(cmd, capture_output=True, text=True)
                            out_parts.append((p0.stderr or p0.stdout)[-400:])
                            code = p0.returncode
                            for csv_path in (t1, t2):
                                if code == 0 and csv_path.exists():
                                    pi = subprocess.run(
                                        [sys.executable, str(UPDATER), "--db", str(db_path), "--import-tickers", str(csv_path), "--asset-class", "etf", "--status"],
                                        capture_output=True,
                                        text=True,
                                    )
                                    out_parts.append((pi.stderr or pi.stdout)[-400:])
                                    code = pi.returncode
                            if code == 0:
                                ps = subprocess.run(
                                    [sys.executable, str(UPDATER), "--db", str(db_path), "--batch-size", "50", "--threads", "4", "--pause", "1.0"],
                                    capture_output=True,
                                    text=True,
                                )
                                out_parts.append((ps.stderr or ps.stdout)[-600:])
                                code = ps.returncode
                        else:
                            proc_init = subprocess.run(
                                cmd + ["--batch-size", "50", "--threads", "4", "--pause", "1.0"],
                                capture_output=True,
                                text=True,
                            )
                            code = proc_init.returncode
                            out_parts.append((proc_init.stderr or proc_init.stdout)[-1000:])
                        REFRESH_STATE["last_exit"] = code
                        REFRESH_STATE["last_output"] = "\n".join(out_parts)[-1000:]
                    except Exception as exc:
                        REFRESH_STATE["last_exit"] = -1
                        REFRESH_STATE["last_output"] = str(exc)
                    finally:
                        REFRESH_STATE["running"] = False
                        REFRESH_LOCK.release()

                threading.Thread(target=build_job, daemon=True).start()
                self.send_json({"started": True, "running": True})
                return

            if self.path == "/api/refresh":
                if not REFRESH_LOCK.acquire(blocking=False):
                    self.send_json({"started": False, "running": True})
                    return
                REFRESH_STATE["running"] = True
                REFRESH_STATE["last_exit"] = None

                def run_job():
                    try:
                        proc = subprocess.run(
                            [str(UPDATER), "--batch-size", "50", "--threads", "4", "--pause", "1.0"],
                            capture_output=True,
                            text=True,
                        )
                        REFRESH_STATE["last_exit"] = proc.returncode
                        REFRESH_STATE["last_output"] = (proc.stderr or proc.stdout)[-1000:]
                    except Exception as exc:
                        REFRESH_STATE["last_exit"] = -1
                        REFRESH_STATE["last_output"] = str(exc)
                    finally:
                        REFRESH_STATE["running"] = False
                        REFRESH_LOCK.release()

                threading.Thread(target=run_job, daemon=True).start()
                self.send_json({"started": True, "running": True})
                return

            self.send_json({"error": "Not found"}, status=404)

    return Handler


def main() -> None:
    parser = argparse.ArgumentParser(description="Local web viewer for market_data.db.")
    parser.add_argument("--db", type=Path, default=DEFAULT_DB)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--no-open", action="store_true")
    args = parser.parse_args()

    url = f"http://{args.host}:{args.port}"
    server = ThreadingHTTPServer((args.host, args.port), make_handler(args.db))
    print(f"Serving {args.db} at {url} (Ctrl+C to stop)", file=sys.stderr)
    if not args.no_open:
        webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped.", file=sys.stderr)


if __name__ == "__main__":
    main()
