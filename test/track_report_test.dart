import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/core/track_report.dart';

/// Real fixes from 13 Dec 2026 (test account): Waly Al Ahd -> area B -> (no signal) -> Kakiah -> area B -> Waly Al Ahd.
List<Pt> _fixture() {
  final raw = jsonDecode(File('test/fixtures/track_2026_12_13.json').readAsStringSync()) as List;
  return [
    for (final r in raw)
      // Parsed from the same text format Supabase returns (e.g. 2026-12-13T10:43:42.775+00:00), like the screen does.
      Pt((r[0] as num).toDouble(), (r[1] as num).toDouble(),
          DateTime.parse(_pg(DateTime.fromMillisecondsSinceEpoch(((r[2] as num) * 1000).round(), isUtc: true))), (r[3] as num?)?.toDouble()),
  ];
}

String _pg(DateTime t) => '${t.toIso8601String().replaceAll('Z', '')}+00:00';

String _ksa(DateTime t) {
  final k = t.toUtc().add(const Duration(hours: 3));
  return '${'${k.hour}'.padLeft(2, '0')}:${'${k.minute}'.padLeft(2, '0')}';
}

void main() {
  test('real day: distance, stops and timeline', () {
    final r = analyze(_fixture());
    expect(r.points, 228);
    expect(r.distanceKm, closeTo(34.5, 1.5));
    expect(r.movingSec, greaterThan(40 * 60));
    expect(r.stops.length, 6);
    expect([for (final s in r.stops) _ksa(s.start)], ['13:43', '16:31', '18:40', '19:14', '20:26', '21:20']);
    expect(r.events.whereType<GapEvent>().length, 1);
    final gap = r.events.whereType<GapEvent>().first;
    expect(_ksa(gap.start), '16:37');
    expect(_ksa(gap.end), '18:40');
    expect(r.events.first, isA<StopEvent>());
    expect(r.events.last, isA<StopEvent>());
    expect(r.events.whereType<DriveEvent>().length, greaterThanOrEqualTo(3));
  });

  test('a single GPS jump does not end a stop', () {
    final t0 = DateTime.utc(2026, 12, 13, 10);
    final pts = [
      for (var i = 0; i < 10; i++) Pt(21.3261 + (i == 5 ? 0.0006 : 0), 39.7024, t0.add(Duration(seconds: 90 * i)), 0),
    ];
    final r = analyze(pts);
    expect(r.stops.length, 1);
    expect(r.events.whereType<DriveEvent>(), isEmpty);
  });

  test('short wait (traffic light) is not a stop', () {
    final t0 = DateTime.utc(2026, 12, 13, 10);
    final pts = [
      Pt(21.30, 39.70, t0, 10),
      Pt(21.31, 39.70, t0.add(const Duration(seconds: 90)), 0),
      Pt(21.31, 39.70, t0.add(const Duration(seconds: 150)), 0),
      Pt(21.32, 39.70, t0.add(const Duration(seconds: 240)), 10),
    ];
    expect(analyze(pts).stops, isEmpty);
  });

  test('inaccurate fixes are ignored', () {
    final t0 = DateTime.utc(2026, 12, 13, 10);
    final pts = [Pt(21.3, 39.7, t0, 0, 10), Pt(21.4, 39.7, t0.add(const Duration(seconds: 60)), 0, 900)];
    expect(analyze(pts).points, 1);
  });
}
