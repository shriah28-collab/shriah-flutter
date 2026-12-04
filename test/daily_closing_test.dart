import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/daily_closing.dart';

void main() {
  final shop = [
    {'entry_type': 'sale', 'cash_sale': 1000},
    {'entry_type': 'withdraw', 'withdraw_amount': 200},
    {'entry_type': 'purchase', 'purchase_amount': 300},
    {'entry_type': 'expense', 'expense_amount': 50},
  ];
  final wh = [
    {'entry_type': 'warehouse_purchase', 'payment_status': 'cash', 'amount': 400},
    {'entry_type': 'warehouse_purchase', 'payment_status': 'partial', 'amount': 500, 'paid_amount': 120},
    {'entry_type': 'warehouse_purchase', 'payment_status': 'due', 'amount': 999}, // not paid in cash
  ];
  final emp = [
    {'entry_type': 'received', 'amount': 80},
    {'entry_type': 'given', 'amount': 60},
  ];
  final txns = [
    {'type': 'cash_in', 'payment_method': 'cash', 'amount': 25},
    {'type': 'cash_in', 'payment_method': 'bank', 'amount': 999}, // bank, not cash
    {'type': 'cash_in', 'payment_method': 'cash', 'source': 'pos', 'amount': 999}, // has a source -> counted elsewhere
    {'type': 'cash_out', 'amount': 15},
    {'type': 'cash_out', 'source': 'x', 'amount': 999},
  ];
  DailyClosingTotals run(double counted) =>
      computeDailyClosing(shopEntries: shop, whEntries: wh, empEntries: emp, txns: txns, openingCash: 500, distTotal: 100, counted: counted);

  test('received / given / expected', () {
    final c = run(580);
    expect((c.cashSale, c.withdraw, c.otherCashIn, c.employeeReceived), (1000.0, 200.0, 25.0, 80.0));
    expect((c.purchase, c.employeePaid, c.expense), (820.0, 60.0, 65.0));
    expect((c.totalReceived, c.totalGiven, c.totalAvailable), (1305.0, 945.0, 1805.0));
    expect(c.expected, 580); // (500 + 200 + 25 + 80) - (100 + 65 + 60)
    expect(c.tone, 'matched');
  });
  test('shortage and extra beyond 1 halala', () {
    expect(run(579.98).tone, 'shortage');
    expect(run(580.02).tone, 'extra');
    expect(run(580.005).tone, 'matched');
  });
}
