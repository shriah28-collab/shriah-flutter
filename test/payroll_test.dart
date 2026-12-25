import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/payroll.dart';

void main() {
  test('pending slip subtracts its deduction', () => expect(advanceDueAfter(500, 'pending', 200), 300));
  test('paid slip: deduction is already in the balance', () => expect(advanceDueAfter(500, 'paid', 200), 500));
  test('never below zero', () => expect(advanceDueAfter(100, 'pending', 150), 0));
  test('MON-09: a minus of one employee does not lower what the others get', () {
    expect(
        cashToPay([
          {'net': 1800},
          {'net': 1500},
          {'net': -1500}
        ]),
        3300);
    expect(
        cashToPay([
          {'net': '0.1'},
          {'net': 0.2},
          {'net': null}
        ]),
        0.3);
  });
  test('rounded to halalas', () => expect(advanceDueAfter(1 / 3, 'paid', 0), 0.33));
}
