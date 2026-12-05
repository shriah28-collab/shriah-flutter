import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/vat.dart';

void main() {
  group('halala helpers', () {
    test('toHalalas rounds SAR to whole halalas', () {
      expect(toHalalas(19.99), 1999);
      expect(toHalalas(0.1 + 0.2), 30);
      expect(toHalalas(0), 0);
    });
    test('exclOfIncl removes 15% VAT', () {
      expect(exclOfIncl(115), 100);
      expect(exclOfIncl(23000), 20000);
      expect(exclOfIncl(1000), 870); // 869.57
    });
    test('vatOfNet is 15%, rounded', () {
      expect(vatOfNet(100), 15);
      expect(vatOfNet(5), 1); // 0.75
      expect(vatOfNet(3), 0); // 0.45
      expect(vatOfNet(870), 131); // 130.5 rounds up
    });
  });

  group('saleVatTotals', () {
    test('plain sale', () {
      final t = saleVatTotals([(price: 115, qty: 2, freeQty: 0)], 230);
      expect((t.lineNet, t.taxable, t.vat, t.grand), (20000, 20000, 3000, 23000));
    });
    test('free qty is not charged', () {
      final t = saleVatTotals([(price: 10, qty: 5, freeQty: 1)], 40);
      expect((t.lineNet, t.taxable, t.vat, t.grand), (3478, 3478, 522, 4000));
    });
    test('free qty above qty is capped at qty', () {
      final t = saleVatTotals([(price: 10, qty: 2, freeQty: 5)], 0);
      expect((t.lineNet, t.taxable, t.vat, t.grand), (0, 0, 0, 0));
    });
    test('discounted total: taxable comes from the sale total', () {
      final t = saleVatTotals([(price: 100, qty: 1, freeQty: 0)], 90);
      expect((t.lineNet, t.taxable, t.vat, t.grand), (8696, 7826, 1174, 9000));
    });
    test('taxable never exceeds the lines', () {
      final t = saleVatTotals([(price: 10, qty: 1, freeQty: 0)], 20);
      expect((t.lineNet, t.taxable, t.vat, t.grand), (870, 870, 131, 1001));
    });
    test('no items', () {
      final t = saleVatTotals([], 50);
      expect((t.lineNet, t.taxable, t.vat, t.grand), (0, 0, 0, 0));
    });
    test('fractional qty: price is rounded to halalas first (same as web)', () {
      // web: excl(125 × 0.333 = 41.625) = 36; rounding price × qty first would give 37
      final t = saleVatTotals([(price: 1.25, qty: 0.333, freeQty: 0)], 0.42);
      expect(t.lineNet, 36);
    });
    test('several lines are rounded per line', () {
      final t = saleVatTotals([(price: 1, qty: 1, freeQty: 0), (price: 1, qty: 1, freeQty: 0)], 2);
      // each line: excl(100) = 87 -> lines 174; taxable excl(200) = 174
      expect((t.lineNet, t.taxable, t.vat, t.grand), (174, 174, 26, 200));
    });
  });
}
