import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/sale_math.dart';
import 'package:shriah_erp/logic/vat.dart';

void main() {
  test('toHalalas rounds SAR to whole halalas', () {
    expect((toHalalas(19.99), toHalalas(0.1 + 0.2), toHalalas(0)), (1999, 30, 0));
  });
  test('exclOfIncl removes 15% VAT', () {
    expect((exclOfIncl(11500), exclOfIncl(23000), exclOfIncl(1000)), (10000, 20000, 870));
  });

  group('invoice totals', () {
    test('plain sale', () {
      expect(saleVatTotals([(price: 115, qty: 2, freeQty: 0)], 230), (subtotal: 23000, discount: 0, taxable: 20000, vat: 3000, grand: 23000));
    });
    test('free pieces are not charged, never more than sold', () {
      expect(saleVatTotals([(price: 10, qty: 5, freeQty: 1)], 40).subtotal, 4000);
      expect(saleVatTotals([(price: 10, qty: 2, freeQty: 5)], 0), (subtotal: 0, discount: 0, taxable: 0, vat: 0, grand: 0));
    });
    test('MON-23: the discount has its own line and lowers the VAT', () {
      expect(saleVatTotals([(price: 1150, qty: 1, freeQty: 0)], 1050), (subtotal: 115000, discount: 10000, taxable: 91304, vat: 13696, grand: 105000));
    });
    test('MON-22: net + VAT is always exactly what was charged', () {
      for (var h = 1; h <= 100000; h++) {
        final t = saleVatTotals([(price: h / 100, qty: 1, freeQty: 0)], h / 100);
        if (t.grand != h || t.taxable + t.vat != h || (t.vat - h * 15 / 115).abs() > .5) fail('$h: $t');
      }
    });
  });

  group('sale form totals', () {
    test('discount before VAT', () {
      expect(saleTotals([(qty: 1, free: 0, price: 1150)], 100), (subtotal: 1150.0, discount: 100.0, total: 1050.0, vat: 136.96));
    });
    test('no float dust, free pieces, a discount never above the bill', () {
      expect(saleTotals([(qty: 3, free: 0, price: .1), (qty: 2, free: 1, price: 19.99)], 0).total, 20.29);
      expect(saleTotals([(qty: 1, free: 0, price: 5)], 9), (subtotal: 5.0, discount: 5.0, total: 0.0, vat: 0.0));
      expect(saleTotals([(qty: 1, free: 3, price: 5)], 0).total, 0);
    });
    test('the form and the invoice show the same VAT', () {
      for (var h = 1; h <= 20000; h++) {
        final a = saleTotals([(qty: 1, free: 0, price: h / 100)], 0).vat, b = saleVatTotals([(price: h / 100, qty: 1, freeQty: 0)], h / 100).vat;
        if ((a * 100).round() != b) fail('$h: $a $b');
      }
    });
  });
}
