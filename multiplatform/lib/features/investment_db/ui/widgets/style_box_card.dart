import 'package:material_ui/material_ui.dart';

import '../../data/yahoo_info_service.dart';
import 'concept_help_button.dart';
import '../../../../theme/app_theme.dart';

class StyleBoxCard extends StatelessWidget {
  final YahooTickerInfo info;
  final double? currentPrice;

  const StyleBoxCard({
    super.key,
    required this.info,
    this.currentPrice,
  });

  int _sizeIndex() {
    final fmt = (info.marketCapFmt ?? '').toUpperCase().trim();
    if (fmt.endsWith('T')) return 0; // Large
    if (fmt.endsWith('B')) {
      final v = double.tryParse(fmt.substring(0, fmt.length - 1).replaceAll('\$', '').trim());
      if (v != null && v < 10.0) return 1; // Mid ($2B-$10B)
      return 0; // Large
    }
    if (fmt.endsWith('M')) return 2; // Small
    return 0;
  }

  int _styleIndex() {
    final pe = info.trailingPe ?? info.forwardPe;
    if (pe == null) return 1; // Blend if unknown
    if (pe < 15) return 0; // Value
    if (pe <= 25) return 1; // Blend
    return 2; // Growth
  }

  @override
  Widget build(BuildContext context) {
    final sRow = _sizeIndex();
    final sCol = _styleIndex();
    const rowLabels = ['Large', 'Mid', 'Small'];
    const colLabels = ['Value', 'Blend', 'Growth'];

    final lo = info.fiftyTwoLow;
    final hi = info.fiftyTwoHigh;
    double? pos52;
    if (lo != null && hi != null && hi > lo && currentPrice != null) {
      pos52 = ((currentPrice! - lo) / (hi - lo)).clamp(0.0, 1.0);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        border: Border.all(color: const Color(0xFF21262D)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  info.longName ?? 'Style Box & Snapshot',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${rowLabels[sRow]} • ${colLabels[sCol]}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF58A6FF),
                ),
              ),
              const SizedBox(width: 6),
              const ConceptHelpButton(conceptKey: 'style_box'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  for (int r = 0; r < 3; r++)
                    Row(
                      children: [
                        SizedBox(
                          width: 38,
                          child: Text(
                            rowLabels[r],
                            style: TextStyle(fontSize: 9.5, color: AppColors.textSecondary),
                          ),
                        ),
                        for (int c = 0; c < 3; c++)
                          Container(
                            width: 24,
                            height: 20,
                            margin: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: (r == sRow && c == sCol)
                                  ? const Color(0xFF58A6FF)
                                  : const Color(0xFF21262D),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(
                                color: (r == sRow && c == sCol)
                                    ? const Color(0xFF79C0FF)
                                    : const Color(0xFF30363D),
                              ),
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      SizedBox(width: 38),
                      SizedBox(width: 27, child: Text('Val', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, color: AppColors.textSecondary))),
                      SizedBox(width: 27, child: Text('Bld', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, color: AppColors.textSecondary))),
                      SizedBox(width: 27, child: Text('Gro', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, color: AppColors.textSecondary))),
                    ],
                  ),
                ],
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    if (info.marketCapFmt != null) _metric('Cap/AUM', info.marketCapFmt!),
                    if (info.trailingPe != null) _metric('P/E', info.trailingPe!.toStringAsFixed(1)),
                    if (info.forwardPe != null) _metric('Fwd P/E', info.forwardPe!.toStringAsFixed(1)),
                    if (info.divYieldPct != null) _metric('Yield', '${info.divYieldPct!.toStringAsFixed(2)}%'),
                    if (info.beta != null) _metric('Beta', info.beta!.toStringAsFixed(2)),
                    if (info.sector != null && info.sector!.isNotEmpty) _metric('Sector', info.sector!),
                  ],
                ),
              ),
            ],
          ),
          if (lo != null && hi != null && hi > lo) ...[
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('52W Low: \$${lo.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                Text('52W High: \$${hi.toStringAsFixed(2)}', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ],
            ),
            const SizedBox(height: 4),
            Stack(
              children: [
                Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: const Color(0xFF21262D),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                if (pos52 != null)
                  FractionallySizedBox(
                    widthFactor: pos52,
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: const Color(0xFF58A6FF),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
        Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
