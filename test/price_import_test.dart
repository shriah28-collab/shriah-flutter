import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/price_import.dart';

void main() {
  test('names match without spaces, symbols and case', () {
    expect(pcMatchKey('7-UP  245 ml'), pcMatchKey('7up 245ML'));
    expect(pcMatchKey('দুধ ১লি'), isNotEmpty);
    expect(pcMatchKey('حليب'), isNotEmpty);
    expect(pcMatchKey(' -- '), isEmpty);
  });

  test('first product wins when two share a key', () {
    final m = productsByKey([
      {'id': 'a', 'name': 'Milk 1L'},
      {'id': 'b', 'name': 'milk-1l'},
      {'id': 'c', 'name': '--'},
    ]);
    expect(m, {pcMatchKey('Milk 1L'): 'a'});
  });

  test('earlier import is found by company id, or by name on older rows', () {
    final list = [
      {'company_id': 'x', 'company_name': 'Other'},
      {'company_id': null, 'company_name': 'Zain '},
    ];
    expect(findEarlierImport(list, companyId: 'z', companyName: 'zain'), list[1]);
    expect(findEarlierImport(list, companyId: 'x', companyName: 'renamed'), list[0]);
    expect(findEarlierImport(list, companyId: 'q', companyName: 'none'), isNull);
  });
}
