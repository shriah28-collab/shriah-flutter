import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shriah_erp/core/format.dart';
import 'package:shriah_erp/core/i18n.dart';

void main() {
  test('UI-05 a date stays in order in an Arabic line, and paper gets it without marks', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    expect(fmtDate('2026-12-25'), '25 Dec 2026');
    await I18n.instance.setLang('ar');
    expect(fmtDate('2026-12-25'), '\u206625 Dec 2026\u2069');
    expect(plain(fmtRange('2026-12-01', '2026-12-31')), '01 Dec 2026 → 31 Dec 2026');
    await I18n.instance.setLang('en');
  });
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
