import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/payroll.dart';

void main() {
  test('pending slip subtracts its deduction', () => expect(advanceDueAfter(500, 'pending', 200), 300));
  test('paid slip: deduction is already in the balance', () => expect(advanceDueAfter(500, 'paid', 200), 500));
  test('never below zero', () => expect(advanceDueAfter(100, 'pending', 150), 0));
  test('rounded to halalas', () => expect(advanceDueAfter(1 / 3, 'paid', 0), 0.33));
}
