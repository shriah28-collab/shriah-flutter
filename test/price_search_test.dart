import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/price_import.dart';
import 'package:shriah_erp/logic/price_search.dart';

Map<String, dynamic> p(String id, String name, [Map<String, dynamic> more = const {}]) => {'id': id, 'name': name, ...more};
final rules = MatchRules([
  {'kind': 'same', 'words': ['THOWEEL', 'TOWEL']},
  {'kind': 'must', 'words': ['ZERO']},
  {'kind': 'ignore', 'words': ['NEW']},
]);

void main() {
  test('Studio regression 85fbc7ea', () {
    expect(tagKey('０１２３４５６７８９'), '0123456789');
    expect(tagKey('１٢۳৪5-ML'), '12345 ml');
    expect(tagKey('２５０ ML ５００ KG'), '250 ml 500 kg');
    expect(tagKey('１٫５'), '1.5');
    expect(tagKey('١٫５ KG ２٫۷۵ L'), '1.5 kg 2.75 l');
    expect(tagKey('৩٫４-ML'), '3.4 ml');
    expect(tagKey('A٫１٫５٫B'), 'a 1.5 b');
    expect(tagKey('０٫９ １٫٫２'), '0.9 1 2');
    expect(tagKey('１２.５０-PCS'), '12.50 pcs');
    expect(tagKey('  １２５ مِل  '), '125 مل');
  });
  test('Studio regression c1eb0cdc', () {
    expect(tagKey('١٫٥'), '1.5');
    expect(tagKey('۱٫۵'), '1.5');
    expect(tagKey('١٫۵ KG'), '1.5 kg');
    expect(tagKey('১٫৫ ML'), '1.5 ml');
    expect(tagKey('1٫5'), '1.5');
    expect(tagKey('١٢٫۳۴-ML'), '12.34 ml');
    expect(tagKey('١٫٥ ۲٫۷۵'), '1.5 2.75');
    expect(tagKey('A٫١٫٥٫B'), 'a 1.5 b');
    expect(tagKey('٫١٫٥٫'), '1.5');
    expect(tagKey('١٫٥-۲٬۵ 3.5'), '1.5 2 5 3.5');
    expect(tagKey('١٫٢٫٣'), '1.2.3');
    expect(tagKey('١٫٥ ٢٫٫٣'), '1.5 2 3');
  });
  test('Studio regression 58909464', () {
    expect(tagKey('۰۱۲۳۴۵۶۷۸۹'), '0123456789');
    expect(tagKey('١٢ ML ৩৪ KG ۵۶ L 78 PCS'), '12 ml 34 kg 56 l 78 pcs');
    expect(tagKey('١২۳4-ML'), '1234 ml');
  });
  final index = SearchIndex(
    [
      p('7up', '7UP THOWEEL 245ml', {'barcode': '6281100001234', 'pcs_per_ctn': 30}),
      p('red', 'CODE RED 250ML', {'ar_reading': 'কোড রেড'}),
      p('choc', 'BETTY CROCKER CHOCOLATE'),
    ],
    rules: rules,
    records: [{'product_id': '7up', 'supplier_name': 'Harafain'}],
    aliases: [{'product_id': 'choc', 'invoice_name': 'b.crock choco', 'item_code': 'BC-77'}],
    voice: [{'product_id': 'red', 'heard': 'kudrat'}],
    tags: [{'product_id': 'choc', 'tag_key': 'cake mix'}],
  );
  List<String> find(String q) => [for (final x in index.search(q)) '${x['id']}'];

  test('search forgives spelling and knows same-meaning words', () {
    expect(find('cocolate'), ['choc']);
    expect(find('towel'), ['7up']);
    expect(find('new 7up'), ['7up']);
    expect(find('zzzzzz'), isEmpty);
  });

  test('search looks at barcode, item code, company, reading, voice name and tag', () {
    expect(find('6281100001234'), ['7up']);
    expect(find('bc-77'), ['choc']);
    expect(find('harafain'), ['7up']);
    expect(find('রেড'), ['red']);
    expect(find('kudrot').first, 'red');
    expect(find('cake mix'), ['choc']);
  });

  test('different size, pack or must-word is never the same product', () {
    expect(nameScore('7UP TOWEL 245ML', '7UP THOWEEL 245 ml', rules), 1);
    expect(nameScore('7UP TOWEL 330ML', '7UP THOWEEL 245ML', rules), 0);
    expect(nameScore('MILK 1L*12', 'MILK 1000ML*12', rules), 1);
    expect(nameScore('PEPSI ZERO 250ML', 'PEPSI 250ML', rules), 0);
    expect(bestLookalike('7-UP TOWEL 245ML', index.products, rules)?.product['id'], '7up');
    expect(bestLookalike('PEPSI 245ML', index.products, rules), isNull);
    expect(bestLookalike('CODE RED NEW 250ML', index.products, rules)?.product['id'], 'red');
  });

  test('learned phrase: exact, close, or nothing', () {
    const mem = [{'heard_key': 'kudrat', 'product_id': 'red', 'hits': 3}, {'heard_key': 'betty cooker', 'product_id': 'choc', 'hits': 1}];
    expect(learnedProduct(['Kudrot!'], mem), 'red');
    expect(learnedProduct(['banana', 'betty cooker'], mem), 'choc');
    expect(learnedProduct(['water'], mem), isNull);
  });

  test('tag key turns Arabic and Bangla digits into 0-9', () {
    expect(tagKey('  ١٢٥ مل '), '125 مل');
    expect(tagKey('১২৫-ML'), '125 ml');
  });

  test('multi scan counts a held barcode once and undoes the last scan', () {
    final s = ScanSession(), t0 = DateTime(2026);
    expect(s.add('1', p('a', 'A'), t0), isTrue);
    expect(s.add('1', p('a', 'A'), t0.add(const Duration(seconds: 1))), isFalse);
    expect(s.add('1', p('a', 'A'), t0.add(const Duration(seconds: 4))), isTrue);
    expect(s.add('2', null, t0), isTrue);
    expect((s.scanned, s.matched, s.notFound), (3, 1, 1));
    s.undo();
    expect((s.scanned, s.notFound), (2, 0));
    s.undo();
    s.undo();
    expect(s.items, isEmpty);
  });

  group('check prices', () {
    bool mine(String c) => c == 'Zain';
    ImportLine line(String price, List<LinePrice> recs, {String unit = 'ctn', int? pcs = 10}) => ImportLine('r', name: 'A')
      ..price = price
      ..unit = unit
      ..match = p('a', 'A', {'pcs_per_ctn': pcs})
      ..recs = recs;

    test('new, same, changed and jumped prices', () {
      expect((ImportLine('r', name: 'B')..price = '5').tone(mine), LineTone.fresh);
      expect(line('20', [(s: 'Zain', p: 20, u: 'ctn')]).tone(mine), LineTone.same);
      expect(line('22', [(s: 'Zain', p: 20, u: 'ctn')]).tone(mine), LineTone.update);
      expect(line('30', [(s: 'Zain', p: 20, u: 'ctn')]).tone(mine), LineTone.odd);
      expect(line('2', [(s: 'Zain', p: 20, u: 'ctn')], unit: 'pc').tone(mine), LineTone.same);
      expect(line('30', [(s: 'Other', p: 20, u: 'ctn')]).tone(mine), LineTone.odd);
    });

    test('a price in another unit cannot be compared without pieces per carton', () {
      final l = line('2', [(s: 'Zain', p: 20, u: 'ctn')], unit: 'pc', pcs: null);
      expect(l.reference(mine), 0);
      expect(l.tone(mine), LineTone.update);
    });

    test('cheaper uses the latest price of every other company', () {
      final l = line('20', [(s: 'Zain', p: 10, u: 'ctn'), (s: 'B', p: 19, u: 'ctn'), (s: 'B', p: 5, u: 'ctn'), (s: 'C', p: 1.8, u: 'pc')]);
      expect(l.cheaper(mine, (c) => c)?.s, 'C');
      expect(l.cheaper(mine, (c) => c)?.p, 18);
    });

    test('a draft comes back the same', () {
      final l = line('12.5', [(s: 'Zain', p: 12, u: 'ctn')])
        ..barcode = '628'
        ..pack = 24
        ..include = false;
      final b = ImportLine.fromDraft(l.toDraft('2026-12-23'), 'new');
      expect((b.requestId, b.name, b.price, b.barcode, b.pack, b.include, b.recs.single.p, b.match?['id']), ('r', 'A', '12.5', '628', 24, false, 12.0, 'a'));
    });
  });
}
