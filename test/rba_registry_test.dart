import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/core/rba_registry.dart';

void main() {
  // Expected values printed by the web's registry.ts.
  test('standard roles get the same level per page as on the web', () {
    String lv(String role) => rbaPages.map((p) => pageLevel(p, roleTemplates.firstWhere((t) => t.name == role).keys.toSet())).join(',');
    expect(allKeys.length, 205);
    expect(lv('Basic'), 'none,none,none,none,none,full,full,none,none,none,none,none,none,none,none');
    expect(lv('Cashier'), 'entry,none,none,none,none,none,none,none,none,none,none,none,none,none,none');
    expect(lv('Purchaser'), 'none,none,none,custom,none,none,none,none,none,none,none,none,none,none,none');
    expect(lv('Wholesaler'), 'none,full,none,none,none,none,none,none,none,none,none,none,none,none,none');
    expect(lv('Auditor'), 'custom,none,none,none,full,none,none,none,none,none,none,none,none,none,none');
  });
  test('page and part levels change only their own keys', () {
    final shop = rbaPages.first, other = {'wholesale.view'};
    final entry = setPageLevel(shop, other, 'entry');
    expect(pageLevel(shop, entry), 'entry');
    expect(entry.any((k) => k.contains('delete')), false);
    final off = setFeatureLevel(shop, shop.features.first, entry, 'none');
    expect(featureLevel(shop, shop.features.first, off), 'none');
    expect(pageLevel(shop, off), 'custom');
    expect(setPageLevel(shop, off, 'none'), other);
  });
}
