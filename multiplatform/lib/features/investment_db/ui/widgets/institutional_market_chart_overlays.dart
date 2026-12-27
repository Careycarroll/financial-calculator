part of 'institutional_market_chart.dart';

extension _InstitutionalMarketChartOverlaysPart on _InstitutionalMarketChartState {
  Widget _buildRulerBanner(RulerMeasurement m) {
    final pos = m.returnPct >= 0;
    final color = pos ? AppColors.positive : AppColors.negative;
    final sign = pos ? '+' : '';
    final dSign = m.dollarChange >= 0 ? '+' : '';
    final cagrStr = m.annualizedCagrPct == null
        ? '—'
        : '${m.annualizedCagrPct! >= 0 ? '+' : ''}${m.annualizedCagrPct!.toStringAsFixed(1)}%/yr';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF0D1117),
        border: Border(bottom: BorderSide(color: Color(0xFF21262D))),
        borderRadius: BorderRadius.vertical(top: Radius.circular(9)),
      ),
      child: Row(
        children: [
          Icon(Icons.straighten, size: 14, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${m.startDate} → ${m.endDate}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  '$sign${m.returnPct.toStringAsFixed(2)}% ($dSign\$${m.dollarChange.toStringAsFixed(2)})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                Text(
                  '${m.tradingDays} trading d · ${m.calendarDays} cal d',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                Text(
                  'CAGR: $cagrStr',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                Text(
                  'Max DD: ${m.maxDrawdownPct.toStringAsFixed(2)}%',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.negative,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _clearRuler,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('Clear', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  String _chartSemanticsLabel() {
    if (widget.fullPoints.isEmpty) {
      return '${widget.ticker} price chart: no data';
    }
    final startIdx = _viewport.viewStart.round().clamp(0, widget.fullPoints.length - 1);
    final endIdx = (_viewport.viewEnd.round() - 1).clamp(startIdx, widget.fullPoints.length - 1);
    final slice = widget.fullPoints.sublist(startIdx, endIdx + 1);
    final firstDate = slice.first.date;
    final lastPt = slice.last;
    double low = slice.first.low;
    double high = slice.first.high;
    for (final pt in slice) {
      if (pt.low < low) low = pt.low;
      if (pt.high > high) high = pt.high;
    }
    return '${widget.ticker} ${widget.prefs.priceMode.label} chart, '
        '$firstDate to ${lastPt.date} (${slice.length} bars), '
        'latest close ${lastPt.close.toStringAsFixed(2)}, '
        'low ${low.toStringAsFixed(2)}, high ${high.toStringAsFixed(2)}'
        '${widget.benchmarkTicker != null ? ', benchmark ${widget.benchmarkTicker}' : ''}';
  }

  Widget _buildTooltip({
    required Size size,
    required Offset anchor,
    required int idx,
  }) {
    final pts = widget.fullPoints;
    final p = pts[idx];
    final baseIdx = _viewport.viewStart.round().clamp(0, pts.length - 1);
    final basePrice = pts[baseIdx].value;
    final pctFromStart =
        basePrice > 0 ? ((p.value / basePrice) - 1.0) * 100.0 : 0.0;
    const tooltipW = 224.0;
    final placeLeft = anchor.dx > (_lastWidgetWidth - tooltipW - 24);
    final left = placeLeft
        ? math.max(8.0, anchor.dx - tooltipW - 14)
        : math.min(size.width - tooltipW - 8, anchor.dx + 14);
    final top = anchor.dy.clamp(8.0, math.max(8.0, size.height - 170.0));

    Widget row(String k, String v, {Color color = Colors.white}) {
      return Padding(
        padding: const EdgeInsets.only(top: 1.5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                v,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      );
    }

    String fmtVol(double vol) {
      if (vol >= 1e9) return '${(vol / 1e9).toStringAsFixed(2)}B';
      if (vol >= 1e6) return '${(vol / 1e6).toStringAsFixed(2)}M';
      if (vol >= 1e3) return '${(vol / 1e3).toStringAsFixed(1)}K';
      return vol.toStringAsFixed(0);
    }

    final ab = _alignedBench;
    double? tReb;
    double? bReb;
    if (ab != null) {
      final bBase = ab.rawValues[baseIdx];
      final bVal = ab.rawValues[idx];
      if (basePrice > 0 && bBase != null && bBase > 0) {
        tReb = widget.prefs.rebaseAsPercent
            ? ((p.value / basePrice) - 1.0) * 100.0
            : (p.value / basePrice) * 100.0;
        if (bVal != null && bVal > 0) {
          bReb = widget.prefs.rebaseAsPercent
              ? ((bVal / bBase) - 1.0) * 100.0
              : (bVal / bBase) * 100.0;
        }
      }
    }
    final markers = _fullMarkers[idx];

    return Positioned(
      left: left,
      top: top.toDouble(),
      width: tooltipW,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.date,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              if (tReb != null) ...[
                row(
                  widget.ticker,
                  widget.prefs.rebaseAsPercent
                      ? '${tReb >= 0 ? '+' : ''}${tReb.toStringAsFixed(2)}%'
                      : tReb.toStringAsFixed(2),
                  color: AppColors.accent,
                ),
                if (bReb != null) ...[
                  row(
                    widget.benchmarkTicker ?? 'Bench',
                    widget.prefs.rebaseAsPercent
                        ? '${bReb >= 0 ? '+' : ''}${bReb.toStringAsFixed(2)}%'
                        : bReb.toStringAsFixed(2),
                    color: AppColors.warning,
                  ),
                  row(
                    'Spread',
                    '${(tReb - bReb) >= 0 ? '+' : ''}${(tReb - bReb).toStringAsFixed(2)}${widget.prefs.rebaseAsPercent ? '%' : ''}',
                    color: (tReb - bReb) >= 0
                        ? AppColors.positive
                        : AppColors.negative,
                  ),
                ],
                row('Raw Close', '\$${p.value.toStringAsFixed(2)}'),
              ] else ...[
                row('O / H', '\$${p.open.toStringAsFixed(2)} / \$${p.high.toStringAsFixed(2)}'),
                row('L / C', '\$${p.low.toStringAsFixed(2)} / \$${p.close.toStringAsFixed(2)}'),
                row(
                  'Range %',
                  '${pctFromStart >= 0 ? '+' : ''}${pctFromStart.toStringAsFixed(2)}%',
                  color: pctFromStart >= 0
                      ? AppColors.positive
                      : AppColors.negative,
                ),
                if (p.volume > 0) row('Volume', fmtVol(p.volume)),
                if (widget.prefs.showSma50 &&
                    _fullSma50 != null &&
                    _fullSma50![idx] != null)
                  row('SMA 50', '\$${_fullSma50![idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFF38BDF8)),
                if (widget.prefs.showSma200 &&
                    _fullSma200 != null &&
                    _fullSma200![idx] != null)
                  row('SMA 200', '\$${_fullSma200![idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFFFBBF24)),
                if (widget.prefs.showEma20 &&
                    _fullEma20 != null &&
                    _fullEma20![idx] != null)
                  row('EMA 20', '\$${_fullEma20![idx]!.toStringAsFixed(2)}',
                      color: const Color(0xFFA855F7)),
                if (widget.prefs.showBollinger &&
                    _fullBb != null &&
                    _fullBb!.upper[idx] != null &&
                    _fullBb!.lower[idx] != null)
                  row(
                    'BB (20,2)',
                    '${_fullBb!.lower[idx]!.toStringAsFixed(1)} – ${_fullBb!.upper[idx]!.toStringAsFixed(1)}',
                    color: Colors.white70,
                  ),
              ],
              if (markers != null && markers.isNotEmpty) ...[
                const Divider(height: 8, color: Color(0xFF30363D)),
                for (final m in markers.take(2))
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Text(
                      '◆ ${m.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: m.color,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
