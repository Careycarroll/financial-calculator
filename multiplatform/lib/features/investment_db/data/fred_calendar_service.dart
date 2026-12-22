import 'dart:convert';
import 'package:http/http.dart' as http;

class FredReleaseEvent {
  final String date;
  final String releaseName;
  final int releaseId;

  const FredReleaseEvent({
    required this.date,
    required this.releaseName,
    required this.releaseId,
  });
}

class FredCalendarService {
  static Future<List<FredReleaseEvent>> fetchUpcoming({
    required String apiKey,
    int daysAhead = 180,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw Exception('Add a FRED API key in Setup & Pipeline (Step 3).');
    }
    final now = DateTime.now().toUtc();
    final end = now.add(Duration(days: daysAhead));
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final uri = Uri.https('api.stlouisfed.org', '/fred/releases/dates', {
      'api_key': key,
      'file_type': 'json',
      'include_release_dates_with_no_data': 'true',
      'sort_order': 'asc',
      'limit': '500',
      'realtime_start': fmt(now),
      'realtime_end': fmt(end),
    });

    final resp = await http.get(uri).timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) {
      throw Exception('FRED Calendar HTTP ${resp.statusCode}');
    }
    final jsonMap = jsonDecode(resp.body) as Map<String, dynamic>;
    final list = (jsonMap['release_dates'] as List<dynamic>?) ?? [];
    final events = <FredReleaseEvent>[];
    for (final item in list) {
      final m = item as Map<String, dynamic>;
      final name = (m['release_name'] as String?) ?? '';
      final date = (m['date'] as String?) ?? '';
      final id = (m['release_id'] as num?)?.toInt() ?? 0;
      if (name.isEmpty || date.isEmpty) continue;
      events.add(FredReleaseEvent(date: date, releaseName: name, releaseId: id));
    }
    return events;
  }
}
