part of 'monte_carlo_screen.dart';

extension _MonteCarloResultsPart on _MonteCarloScreenState {
  Widget _buildScorecards(MonteCarloResult res) {
    final succColor = res.successRatePct >= 85
        ? AppColors.positive
        : (res.successRatePct >= 65 ? AppColors.warning : AppColors.negative);
    return ScorecardGrid(
      metrics: [
        ScorecardMetric(
          title: 'Probability of Success',
          value: '${res.successRatePct.toStringAsFixed(1)}%',
          subtitle: res.medianDepletionYear != null
              ? 'Failed paths median depletion: Yr ${res.medianDepletionYear!.toInt()}'
              : '${res.numSimulations} paths ending > \$0',
          valueColor: succColor,
          infoText: 'Percentage of simulated futures that fund all cashflow goals without running out of money.',
        ),
        ScorecardMetric(
          title: 'Median Ending Wealth',
          value: formatCompactDollar(res.medianFinalReal),
          subtitle:
              'Nominal: ${formatCompactDollar(res.medianFinalNominal)} · Purchasing power haircut: ${formatCompactDollar((res.medianFinalNominal - res.medianFinalReal).clamp(0.0, double.infinity))}',
          valueColor: AppColors.accent,
          traceBuilder: () => FormulaTrace(
            metric: 'medianFinalReal',
            label: 'Median Ending Wealth (Real)',
            value: formatCompactDollar(res.medianFinalReal),
            formula: 'median(V_T_nominal / (1 + inflation)^T)',
            terms: {
              'V_0': formatCompactDollar(_initialBalance),
              'horizon': '$_horizonYears yrs',
              'V_T_nom_p50': formatCompactDollar(res.medianFinalNominal),
              'p10_real': formatCompactDollar(res.p10FinalReal),
              'p90_real': formatCompactDollar(res.p90FinalReal),
            },
          ),
        ),
        ScorecardMetric(
          title: 'Max Sustainable Draw',
          value: '${(res.maxSwr95Pct * 100).toStringAsFixed(2)}% / yr',
          subtitle:
              '95% success (${formatCompactDollar(_initialBalance * res.maxSwr95Pct)}/yr) · 90%: ${(res.maxSwr90Pct * 100).toStringAsFixed(2)}%',
          valueColor: AppColors.positive,
          infoText:
              'Solved maximum initial inflation-adjusted withdrawal rate achieving 95% and 90% survival over $_horizonYears years.',
        ),
        ScorecardMetric(
          title: _liabilities.isNotEmpty
              ? 'ALM Funded Ratio'
              : '10th–90th Percentile',
          value: _liabilities.isNotEmpty
              ? '${res.finalFundedRatioP50.toStringAsFixed(0)}%'
              : '${formatCompactDollar(res.p10FinalReal)} – ${formatCompactDollar(res.p90FinalReal)}',
          subtitle:
              'Real CAGR: ${(res.medianCagr * 100).toStringAsFixed(2)}% · Max DD: ${(res.medianMaxDrawdown * 100).toStringAsFixed(1)}%',
          valueColor: AppColors.warning,
        ),
      ],
    );
  }

  Widget _buildFanChart(MonteCarloResult res) {
    final yrLabels = [for (final b in res.yearBands) 'Yr ${b.year}'];
    final maxVal = res.yearBands.isEmpty
        ? 0.0
        : (_showRealDollars
              ? res.yearBands.last.realP90
              : res.yearBands.last.p90);
    final useMillions = maxVal >= 2e6;
    final div = useMillions ? 1e6 : 1000.0;
    final unit = useMillions ? 'M' : 'k';
    return ChartCard(
      title:
          'Percentile Wealth Fan Chart (${_showRealDollars ? 'Real' : 'Nominal'} \$$unit)',
      infoText: 'P10 is a 1-in-10 bad market outcome, P50 is the median path, and P90 is a 1-in-10 strong market outcome.',
      trailing: Wrap(
        spacing: 6,
        children: [
          ChoiceChip(
            label: const Text('Real (CPI-Adj)'),
            selected: _showRealDollars,
            onSelected: (_) => _rebuild(() => _showRealDollars = true),
          ),
          ChoiceChip(
            label: const Text('Nominal'),
            selected: !_showRealDollars,
            onSelected: (_) => _rebuild(() => _showRealDollars = false),
          ),
        ],
      ),
      child: MultiSeriesLineChart(
        storageId: 'mc_fan_paths',
        unitSuffix: unit,
        sortDates: false,
        series: [
          OverlayLineSeries(
            label: 'P90 (Upside)',
            color: AppColors.positive,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP90 : b.p90) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P75',
            color: const Color(0xFF06B6D4),
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP75 : b.p75) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P50 (Median)',
            color: AppColors.accent,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP50 : b.p50) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P25',
            color: AppColors.warning,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP25 : b.p25) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'P10 (Downside)',
            color: AppColors.negative,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP10 : b.p10) / div,
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCashVsGrowthChart(MonteCarloResult res) {
    final yrLabels = [for (final b in res.yearBands) 'Yr ${b.year}'];
    final lastB = res.yearBands.last;
    final endTotal = _showRealDollars ? lastB.realP50 : lastB.p50;
    final endContrib = _showRealDollars
        ? lastB.contributedReal
        : lastB.contributedNominal;
    final endGrowth = endTotal - endContrib;

    final maxVal = endTotal;
    final useMillions = maxVal >= 2e6;
    final div = useMillions ? 1e6 : 1000.0;
    final unit = useMillions ? 'M' : 'k';

    return ChartCard(
      title:
          'Cash Added vs. Natural Compounded Growth (${_showRealDollars ? 'Real' : 'Nominal'} \$$unit)',
      subtitle:
          'Median Ending Wealth: ${formatCompactDollar(endTotal)} = Net Principal & Cash Added (${formatCompactDollar(endContrib)}) + Natural Growth (${formatCompactDollar(endGrowth)})',
      infoText: 'Separates how much of your ending median wealth came from your initial balance + net cash contributions versus market compounding.',
      child: MultiSeriesLineChart(
        storageId: 'mc_cash_vs_growth',
        unitSuffix: unit,
        sortDates: false,
        series: [
          OverlayLineSeries(
            label: 'Total Median Wealth (P50)',
            color: AppColors.accent,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.realP50 : b.p50) / div,
            ],
          ),
          OverlayLineSeries(
            label: 'Natural Growth (Gains)',
            color: AppColors.positive,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                ((_showRealDollars ? b.realP50 : b.p50) -
                        (_showRealDollars
                            ? b.contributedReal
                            : b.contributedNominal)) /
                    div,
            ],
          ),
          OverlayLineSeries(
            label: 'Net Principal + Cash Added',
            color: AppColors.warning,
            dates: yrLabels,
            values: [
              for (final b in res.yearBands)
                (_showRealDollars ? b.contributedReal : b.contributedNominal) /
                    div,
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPerformanceSummaryTable(MonteCarloResult res) {
    final sums = res.percentileSummaries;
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Performance Summary (10th–90th Percentiles)',
      infoText: 'Compares return, ending wealth, Safe Withdrawal Rate (annuity depletion over horizon), Perpetual Withdrawal Rate (preserving real principal), and Max Drawdown across market outcomes.',
      columns: [
        const DataColumn(label: Text('Metric')),
        for (final s in sums)
          DataColumn(label: Text('${s.percentile}th Pct'), numeric: true),
      ],
      rows: [
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Annualized Return (Nominal)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums) DataCell(Text(pct(s.nominalCagr))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Annualized Return (Real)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums) DataCell(Text(pct(s.realCagr))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'End Balance (Nominal)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(Text(formatCompactDollar(s.endNominal))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'End Balance (Real)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(
                Text(
                  formatCompactDollar(s.endReal),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
              ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Safe Withdrawal Rate (SWR)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(
                Text(
                  pct(s.safeWithdrawalRate),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.positive,
                  ),
                ),
              ),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Perpetual Withdrawal Rate (PWR)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(Text(pct(s.perpetualWithdrawalRate))),
          ],
        ),
        DataRow(
          cells: [
            const DataCell(
              Text(
                'Max Drawdown (Real)',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            for (final s in sums)
              DataCell(
                Text(
                  pct(s.maxDrawdown),
                  style: TextStyle(color: AppColors.negative),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildExpectedReturnHorizonTable(MonteCarloResult res) {
    String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
    return AnalyticsTableCard(
      title: 'Expected Annual Real Return by Horizon',
      infoText: 'Shows how annualized real return dispersion narrows over longer holding periods (1 Yr vs. 10–30 Yrs).',
      columns: const [
        DataColumn(label: Text('Horizon')),
        DataColumn(label: Text('10th Pct'), numeric: true),
        DataColumn(label: Text('25th Pct'), numeric: true),
        DataColumn(label: Text('50th (Median)'), numeric: true),
        DataColumn(label: Text('75th Pct'), numeric: true),
        DataColumn(label: Text('90th Pct'), numeric: true),
      ],
      rows: res.expectedReturnByHorizon.map((r) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                '${r.year} ${r.year == 1 ? 'Year' : 'Years'}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                pct(r.p10),
                style: TextStyle(
                  color: r.p10 >= 0
                      ? AppColors.textPrimary
                      : AppColors.negative,
                ),
              ),
            ),
            DataCell(Text(pct(r.p25))),
            DataCell(
              Text(
                pct(r.p50),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text(pct(r.p75))),
            DataCell(
              Text(
                pct(r.p90),
                style: TextStyle(color: AppColors.positive),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildSurvivalTable(MonteCarloResult res) {
    return AnalyticsTableCard(
      title: 'Portfolio Survival Probabilities',
      infoText: 'Percentage of simulated paths with a positive balance (> \$0) at each milestone year.',
      columns: const [
        DataColumn(label: Text('Milestone')),
        DataColumn(label: Text('Survival Probability'), numeric: true),
      ],
      rows: res.survivalByYear.map((s) {
        final col = s.survivalPct >= 85
            ? AppColors.positive
            : (s.survivalPct >= 65 ? AppColors.warning : AppColors.negative);
        return DataRow(
          cells: [
            DataCell(
              Text(
                'Year ${s.year}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                '${s.survivalPct.toStringAsFixed(1)}%',
                style: TextStyle(fontWeight: FontWeight.w700, color: col),
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildMilestoneTable(MonteCarloResult res) {
    final milestones = res.yearBands
        .where((b) => b.year == 0 || b.year % 5 == 0 || b.year == _horizonYears)
        .toList();
    String fmt(double v) => formatCompactDollar(v);
    return AnalyticsTableCard(
      title:
          'Milestone Percentile Balances (${_showRealDollars ? 'Real' : 'Nominal'})',
      columns: [
        const DataColumn(label: Text('Year')),
        const DataColumn(label: Text('P10'), numeric: true),
        const DataColumn(label: Text('P25'), numeric: true),
        const DataColumn(label: Text('P50 (Median)'), numeric: true),
        const DataColumn(label: Text('P75'), numeric: true),
        const DataColumn(label: Text('P90'), numeric: true),
        if (_liabilities.isNotEmpty)
          const DataColumn(label: Text('Funded %'), numeric: true),
      ],
      rows: milestones.map((b) {
        return DataRow(
          cells: [
            DataCell(
              Text(
                'Year ${b.year}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DataCell(
              Text(
                fmt(_showRealDollars ? b.realP10 : b.p10),
                style: TextStyle(color: AppColors.negative),
              ),
            ),
            DataCell(Text(fmt(_showRealDollars ? b.realP25 : b.p25))),
            DataCell(
              Text(
                fmt(_showRealDollars ? b.realP50 : b.p50),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accent,
                ),
              ),
            ),
            DataCell(Text(fmt(_showRealDollars ? b.realP75 : b.p75))),
            DataCell(
              Text(
                fmt(_showRealDollars ? b.realP90 : b.p90),
                style: TextStyle(color: AppColors.positive),
              ),
            ),
            if (_liabilities.isNotEmpty)
              DataCell(Text('${b.fundedRatioP50.toStringAsFixed(0)}%')),
          ],
        );
      }).toList(),
    );
  }

  Widget _mcDropdown<T>({
    required String label,
    String? infoText,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (infoText != null) ...[
                const SizedBox(width: 5),
                InfoBubbleIcon(title: label, message: infoText, size: 13),
              ],
            ],
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<T>(
            isExpanded: true,
            initialValue: value,
            dropdownColor: AppColors.surfaceElevated,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            items: items,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _McTabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _McTabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.16)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? AppColors.accent : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
