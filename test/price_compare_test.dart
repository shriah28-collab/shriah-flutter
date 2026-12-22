import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/price_compare.dart';

PriceRow r(String id, String co, num price, String date, {String unit = 'ctn'}) =>
    {'id': id, 'supplier_name': co, 'purchase_price': price, 'record_date': date, 'price_unit': unit, 'created_at': '${date}T10:00:00Z'};

void main() {
  test('piece price is compared per carton', () {
    final v = perCarton([r('1', 'A', 24, '2026-12-01'), r('2', 'B', 1.5, '2026-12-02', unit: 'pc')], 12);
    expect(v[1]['purchase_price'], 18);
    expect(v[1]['entered_price'], 1.5);
    expect(companyView(v, historical: false).first['supplier_name'], 'B');
  });

  test('piece price without pieces per carton is left out of the lowest price', () {
    final rows = [r('1', 'A', 24, '2026-12-01'), r('2', 'B', 1.5, '2026-12-02', unit: 'pc')];
    expect(perCarton(rows, null)[1]['unit_off'], isTrue);
    expect(lowestOf(rows, null)!.lowest, 24);
    expect(lowestOf([rows[1]], null)!.unit, 'pc');
    expect(lowestOf([], 12), isNull);
  });

  test('latest price and all-time low per company', () {
    final rows = perCarton([r('1', 'A', 20, '2026-12-01'), r('2', 'A', 30, '2026-12-05'), r('3', 'B', 25, '2026-12-03')], 12);
    expect(companyView(rows, historical: false).map((x) => x['id']), ['3', '2']);
    expect(companyView(rows, historical: true).map((x) => x['id']), ['1', '3']);
  });

  test('pack size from names', () {
    expect(packFromName('Water 18*500ML'), 18);
    expect(packFromName('CREAM 500*18'), 18);
    expect(packFromName('JUICE 185*30'), 30);
    expect(packFromName('Tide 3KG'), isNull);
    expect(packName('Almarai Milk 1L', 12), 'Almarai Milk 1L ×12 pcs');
    expect(packName('Pepsi 320*24', 24), 'Pepsi 320*24');
    expect(packMismatch('Pepsi 320*24', 12), isTrue);
    expect(packMismatch('Almarai Milk 1L', 12), isFalse);
  });
}
