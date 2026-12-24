import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/purchase_tax_math.dart';

void main() {
  group('computeVat', () {
    test('inclusive 15%', () {
      final v = computeVat(11500, 'inclusive', 1500);
      expect((v.net, v.vat, v.gross), (10000, 1500, 11500));
    });
    test('exclusive 15%', () {
      final v = computeVat(10000, 'exclusive', 1500);
      expect((v.net, v.vat, v.gross), (10000, 1500, 11500));
    });
    test('exclusive rounds VAT half up', () {
      final v = computeVat(333, 'exclusive', 1500); // 49.95
      expect((v.net, v.vat, v.gross), (333, 50, 383));
    });
    test('one halala inclusive keeps the halala as net', () {
      final v = computeVat(1, 'inclusive', 1500);
      expect((v.net, v.vat, v.gross), (1, 0, 1));
    });
    test('zero rate', () {
      final v = computeVat(10000, 'inclusive', 0);
      expect((v.net, v.vat, v.gross), (10000, 0, 10000));
    });
  });

  group('parseSAR (purchase amount: must be > 0)', () {
    test('valid inputs', () {
      expect(parseSAR('1,234.5'), 123450);
      expect(parseSAR('SAR 10'), 1000);
      expect(parseSAR('sar5.05'), 505);
      expect(parseSAR('7'), 700);
    });
    test('invalid inputs', () {
      expect(parseSAR('0'), isNull);
      expect(parseSAR('1.234'), isNull);
      expect(parseSAR('abc'), isNull);
      expect(parseSAR('-5'), isNull);
      expect(parseSAR('.5'), isNull);
    });
  });

  group('parsePayment (zero allowed)', () {
    test('values', () {
      expect(parsePayment(''), 0);
      expect(parsePayment('0'), 0);
      expect(parsePayment(' 12.3 '), 1230);
      expect(parsePayment('1,000'), 100000);
      expect(parsePayment('-5'), isNull);
      expect(parsePayment('1.999'), isNull);
      expect(parsePayment('1,234.5'), 123450);
      expect(parsePayment('1,23'), isNull);
      expect(parsePayment('12,3456'), isNull);
    });
  });

  group('paymentBreakdown', () {
    test('cash', () {
      final p = paymentBreakdown(10000, 10000, 0);
      expect((p.due, p.valid, p.status, p.type), (0, true, 'Fully Paid', 'cash'));
    });
    test('bank', () {
      final p = paymentBreakdown(10000, 0, 10000);
      expect((p.due, p.valid, p.status, p.type), (0, true, 'Fully Paid', 'bank'));
    });
    test('due', () {
      final p = paymentBreakdown(10000, 0, 0);
      expect((p.due, p.valid, p.status, p.type), (10000, true, 'Fully Due', 'due'));
    });
    test('partial', () {
      final p = paymentBreakdown(10000, 3000, 2000);
      expect((p.due, p.valid, p.status, p.type), (5000, true, 'Partially Paid', 'partial'));
    });
    test('overpaid is invalid', () {
      final p = paymentBreakdown(10000, 8000, 5000);
      expect((p.due, p.valid), (-3000, false));
    });
  });

  group('paymentsForEntry (old and new rows)', () {
    test('old partial row uses paid_halalas as cash', () {
      final p = paymentsForEntry({'gross_halalas': 10000, 'payment_type': 'partial', 'paid_halalas': 4000});
      expect((p.cash, p.bank, p.due, p.outstanding, p.status), (4000, 0, 6000, 6000, 'Partially Paid'));
    });
    test('old bank row', () {
      final p = paymentsForEntry({'gross_halalas': 5000, 'payment_type': 'bank'});
      expect((p.cash, p.bank, p.due), (0, 5000, 0));
    });
    test('new row with split payment and settled outstanding', () {
      final p = paymentsForEntry(
          {'gross_halalas': 10000, 'payment_type': 'partial', 'cash_paid_halalas': 3000, 'bank_paid_halalas': 2000, 'outstanding_due_halalas': 1000});
      expect((p.cash, p.bank, p.due, p.outstanding), (3000, 2000, 5000, 1000));
    });
  });

  group('display', () {
    test('fsar', () {
      expect(fsar(123456), 'SAR 1,234.56');
      expect(fsar(-50), '−SAR 0.50');
      expect(fsar(null), 'SAR 0.00');
    });
    test('pctBp', () {
      expect(pctBp(1500), '15%');
      expect(pctBp(1250), '12.50%');
    });
  });
}
