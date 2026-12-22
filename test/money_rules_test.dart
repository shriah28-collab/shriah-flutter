import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/core/format.dart';
import 'package:shriah_erp/logic/money.dart';
import 'package:shriah_erp/screens/employees/wallet.dart';

void main() {
  test('halala rounding is exact', () {
    expect(round2(1.005), 1.01);
    expect(round2(-1.005), -1.01);
    expect(sumSar([0.1, 0.2, '0.3', null]), 0.6);
    expect(diffSar(0.3, 0.1), 0.2);
  });

  test('stock value ignores negative stock and price', () {
    expect(stockValue(-5, 10), 0);
    expect(stockValue(5, -10), 0);
    expect(stockValue(3, '2.5'), 7.5);
  });

  test('paid above the total is refused, equal is fine', () {
    expect(paidTooMuch(100, 100), isFalse);
    expect(paidTooMuch(100.02, 100), isTrue);
  });

  test('editing a sale keeps the due removed by earlier returns', () {
    final ret = returnedDue([
      {'return_value': 30, 'refund_amount': 0},
      {'return_value': 50, 'refund_amount': 40},
    ]);
    expect(ret, 40);
    expect(editedDue(200, 50, ret), 110);
    expect(editedDue(100, 90, ret), 0);
  });

  test('returned free units are worth nothing', () {
    double v(num qty, {num already = 0}) => returnLineValue(sold: 12, already: already, free: 2, price: 5, qty: qty);
    expect(v(10), 50);
    expect(v(12), 50);
    expect(v(3, already: 9), 5);
    expect(v(2, already: 11), 0);
  });

  test('a return lowers the invoice due first, only the rest is cash', () {
    final cash = returnPreview(oldBalance: 100, value: 80, saleDue: 60, cash: true);
    expect(cash.cashOut, 20);
    expect(cash.newBalance, 40);
    final credit = returnPreview(oldBalance: 100, value: 80, saleDue: 60, cash: false);
    expect(credit.cashOut, 0);
    expect(credit.newBalance, 20);
  });

  test('rejected wallet expense does not reduce the balance', () {
    final today = riyadhToday();
    Map<String, dynamic> r(String kind, String status, num a) => {'kind': kind, 'status': status, 'amount': a, 'txn_date': today};
    final t = computeWalletTotals([r('deposit', 'verified', 500), r('expense', 'verified', 100), r('expense', 'rejected', 70), r('deposit', 'pending', 40)]);
    expect(t.expense, 100);
    expect(t.expenseMonth, 100);
    expect(t.balance, 400);
  });
}
