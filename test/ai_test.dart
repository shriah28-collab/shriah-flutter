import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/core/ai.dart';
import 'package:shriah_erp/logic/ai_text.dart';
import 'package:shriah_erp/logic/ai_usage.dart';
import 'package:shriah_erp/logic/find_image.dart';
import 'package:shriah_erp/logic/price_import.dart';

void main() {
  test('only photos go to AI', () {
    expect(aiPhoto(Uint8List.fromList([0xff, 0xd8, ...List.filled(20, 0)])), startsWith('data:image/jpeg;base64,/9g'));
    expect(() => aiPhoto(Uint8List.fromList('%PDF-1.7 something'.codeUnits)), throwsException);
  });

  test('invoice line: the printed line amount corrects a wrong unit price', () {
    final ok = ImportLine.fromAi({'name': 'Pepsi 245ml*30', 'qty': 3, 'unit_price': 27.49, 'line_total': 82.48, 'unit': 'ctn'}, 'a');
    expect((ok.price, ok.note, ok.pack, ok.aiName), ('27.49', null, 30, 'Pepsi 245ml*30'));
    final bad = ImportLine.fromAi({'name': 'Milk', 'qty': 3, 'unit_price': 82.48, 'line_total': 82.48, 'unit': 'pc', 'packing': 12}, 'b');
    expect((bad.price, bad.unit, bad.pack), ('27.49', 'pc', 12));
    expect(bad.note, contains('82.48'));
    final none = ImportLine.fromAi({'name': 'Tea', 'qty': null, 'unit_price': null, 'line_total': 10}, 'c');
    expect((none.price, none.unit), ('10', 'ctn'));
    expect(ImportLine.fromAi({'name': 'Tea'}, 'd').price, '');
  });

  test('corrections: only what the person changed on a line AI read', () {
    final l = ImportLine.fromAi({'name': 'PEPSI', 'unit_price': 10}, 'a');
    expect(l.corrections(), isEmpty);
    l
      ..price = '12'
      ..name = 'Pepsi Can';
    expect([for (final c in l.corrections()) '${c['field']}:${c['ai_value']}>${c['final_value']}'], ['price:10>12', 'name:PEPSI>Pepsi Can']);
    expect((ImportLine('x', name: 'typed')..price = '5').corrections(), isEmpty);
  });

  test('usage follows the Saudi day and month', () {
    final u = sumAiUsage([
      {'created_at': '2026-12-23T21:30:00Z', 'cost_usd': 1, 'feature': 'A', 'ok': true}, // 24 Dec 00:30 in Riyadh
      {'created_at': '2026-12-23T20:30:00Z', 'cost_usd': 2, 'feature': 'B', 'ok': true},
      {'created_at': '2026-11-30T20:59:00Z', 'cost_usd': 4, 'feature': 'A', 'ok': true},
      {'created_at': '2026-12-24T01:00:00Z', 'cost_usd': 0, 'feature': 'A', 'ok': false},
    ], today: '2026-12-24', since: DateTime.utc(2026, 12, 23, 21));
    expect((u.today, u.month, u.sinceLoad, u.calls), (1, 3, 1, 2));
    expect(u.byFeature.keys, ['B', 'A']);
  });

  test('bold parts and recent questions', () {
    expect(boldParts('Sale **1,250 SAR** today'), [('Sale ', false), ('1,250 SAR', true), (' today', false)]);
    expect(boldParts('2 ** 3'), [('2 ** 3', false)]);
    expect(withRecent(['b', 'A'], 'a'), ['a', 'b']);
  });

  test('big square pictures come first', () {
    final r = rankImages([const FoundImage('t', 'wide', width: 1200, height: 300), const FoundImage('t', 'square', width: 800, height: 800), const FoundImage('t', 'unknown')]);
    expect([for (final x in r) x.image], ['square', 'unknown', 'wide']);
  });
}
