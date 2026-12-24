// Adds up ai_usage_log (tested in test/ai_test.dart). Days and months start at midnight Saudi time.
class AiUsage {
  double today = 0, month = 0, sinceLoad = 0;
  int calls = 0;
  Map<String, (int, double)> byFeature = {}; // this month, dearest first
}

/// [today] is YYYY-MM-DD in Saudi time; [since] is when credit was last loaded.
AiUsage sumAiUsage(Iterable<Map> log, {required String today, DateTime? since}) {
  final u = AiUsage(), by = <String, (int, double)>{};
  for (final r in log) {
    final at = DateTime.tryParse('${r['created_at']}')?.toUtc();
    if (at == null) continue;
    final cost = r['cost_usd'] is num ? (r['cost_usd'] as num).toDouble() : double.tryParse('${r['cost_usd']}') ?? 0;
    final day = at.add(const Duration(hours: 3)).toIso8601String().substring(0, 10);
    if (since == null || !at.isBefore(since)) u.sinceLoad += cost;
    if (day == today) u.today += cost;
    if (day.substring(0, 7) != today.substring(0, 7) || r['ok'] == false) continue;
    u.month += cost;
    u.calls++;
    final f = '${r['feature']}', o = by[f] ?? (0, 0.0);
    by[f] = (o.$1 + 1, o.$2 + cost);
  }
  u.byFeature = Map.fromEntries(by.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2)));
  return u;
}
