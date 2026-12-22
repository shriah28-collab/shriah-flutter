import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/ahsan_account.dart';

void main() {
  final rows = <Map<String, dynamic>>[
    {'txn_type': 'income', 'amount': 100.10, 'category': 'Rebate', 'shop_id': 's1'},
    {'txn_type': 'income', 'amount': '0.20', 'category': null, 'employee_id': 'e1'},
    {'txn_type': 'expense', 'amount': 40, 'category': 'Salary', 'employee_id': 'e1'},
  ];
  test('totals', () {
    final t = ahsanTotals(rows);
    expect(t.income, 100.3);
    expect(t.expense, 40);
  });
  test('filters', () {
    expect(filterAhsan(rows), rows);
    expect(filterAhsan(rows, category: noCategory), [rows[1]]);
    expect(filterAhsan(rows, shopId: 's1'), [rows[0]]);
    expect(filterAhsan(rows, employeeId: 'e1', category: 'Salary'), [rows[2]]);
  });
  test('day label', () => expect(ahsanDayLabel('2026-12-05'), '05 Dec'));
}
