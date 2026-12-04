import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/core/format.dart';

void main() {
  test('toNum', () {
    expect(toNum('12.5'), 12.5);
    expect(toNum(null), 0);
    expect(toNum('abc'), 0);
    expect(toNum(7), 7);
  });
  test('sar', () {
    expect(sar(1234.5), 'SAR 1,234.50');
    expect(sar(1234.4, decimals: false), 'SAR 1,234');
    expect(sar(null), 'SAR 0.00');
  });
  test('Saudi time stamps', () {
    // 21:30 UTC is 00:30 next day in Riyadh
    expect(fmtDate('2026-12-04T21:30:00Z'), '05 Dec 2026');
    expect(fmtDate('2026-12-04'), '04 Dec 2026');
    expect(ymd(DateTime(2026, 1, 5)), '2026-01-05');
  });
  test('or() like JS ||', () {
    expect(or(null, 'x'), 'x');
    expect(or('', 'x'), 'x');
    expect(or(false, 'x'), 'x');
    expect(or('a', 'x'), 'a');
  });
}
