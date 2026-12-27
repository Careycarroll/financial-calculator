import 'package:material_ui/material_ui.dart';

import '../../data/sec_statements_service.dart';
import '../../../../theme/app_theme.dart';

class FinancialStatementsView extends StatefulWidget {
  final String cik10;
  final String statementType; // 'income' | 'balance' | 'cashflow'

  const FinancialStatementsView({
    super.key,
    required this.cik10,
    required this.statementType,
  });

  @override
  State<FinancialStatementsView> createState() => _FinancialStatementsViewState();
}

class _FinancialStatementsViewState extends State<FinancialStatementsView> {
  FinancialStatements? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant FinancialStatementsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cik10 != widget.cik10) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await SecStatementsService.fetch(widget.cik10);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _fmt(double? v) {
    if (v == null) return '—';
    final sign = v < 0 ? '-' : '';
    final a = v.abs();
    if (a >= 1e12) return '$sign\$${(a / 1e12).toStringAsFixed(2)}T';
    if (a >= 1e9) return '$sign\$${(a / 1e9).toStringAsFixed(2)}B';
    if (a >= 1e6) return '$sign\$${(a / 1e6).toStringAsFixed(1)}M';
    if (a >= 1e3) return '$sign\$${(a / 1e3).toStringAsFixed(0)}K';
    return '$sign\$${a.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: LinearProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }
    final data = _data!;
    final rows = widget.statementType == 'balance'
        ? data.balance
        : widget.statementType == 'cashflow'
            ? data.cashFlow
            : data.income;
    if (rows.isEmpty || data.years.isEmpty) {
      return Center(
        child: Text('No annual XBRL data available for this statement.', style: TextStyle(color: AppColors.textSecondary)),
      );
    }

    const labelW = 165.0;
    const colW = 88.0;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: labelW + (data.years.length * colW) + 32,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFF21262D))),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: labelW,
                    child: Text(
                      'LINE ITEM (10-K)',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                    ),
                  ),
                  for (final yr in data.years)
                    SizedBox(
                      width: colW,
                      child: Text(
                        'FY$yr',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF58A6FF)),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final r = rows[i];
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: r.isBold ? const Color(0xFF161B22).withValues(alpha: 0.6) : null,
                      border: const Border(bottom: BorderSide(color: Color(0xFF1A1F26))),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: labelW,
                          child: Text(
                            r.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: r.isBold ? FontWeight.w700 : FontWeight.w400,
                              color: r.isBold ? AppColors.textPrimary : AppColors.ink(0.72),
                            ),
                          ),
                        ),
                        for (final yr in data.years)
                          SizedBox(
                            width: colW,
                            child: Text(
                              _fmt(r.valuesByYear[yr]),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: r.isBold ? FontWeight.w700 : FontWeight.w500,
                                color: (r.valuesByYear[yr] ?? 0) < 0
                                    ? const Color(0xFFF85149)
                                    : (r.isBold ? AppColors.textPrimary : AppColors.ink(0.72)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
