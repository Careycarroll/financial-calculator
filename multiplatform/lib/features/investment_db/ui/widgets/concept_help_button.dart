import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/concept_guide.dart';
import '../../../../theme/app_theme.dart';

class ConceptHelpButton extends StatelessWidget {
  final String conceptKey;
  final double size;

  const ConceptHelpButton({
    super.key,
    required this.conceptKey,
    this.size = 16,
  });

  @override
  Widget build(BuildContext context) {
    final entry = conceptGuide[conceptKey];
    if (entry == null) return const SizedBox.shrink();

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(entry.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Text(entry.domain, style: const TextStyle(fontSize: 11, color: Color(0xFF58A6FF))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (entry.formula != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F1117),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF30363D)),
                  ),
                  child: Text(
                    entry.formula!,
                    style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: Color(0xFF56D4DD)),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(entry.summary, style: TextStyle(fontSize: 12.5, color: AppColors.ink(0.72))),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://careycarroll.github.io/Executive-Finance/'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 15),
              label: const Text('Executive-Finance'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Icon(Icons.help_outline, size: size, color: AppColors.textMuted),
      ),
    );
  }
}
