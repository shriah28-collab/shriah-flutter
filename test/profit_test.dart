import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/profit.dart';

void main() {
  final products = [
    {'id': 'p1', 'purchase_price': 6, 'price': 10},
    {'id': 'p2', 'purchase_price': 0, 'price': 4}, // no cost -> sale price is used
  ];
  final sales = [
    // 04 Dec 01:30 Saudi time -> today
    {'created_at': '2026-12-03T22:30:00Z', 'items': [{'product_id': 'p1', 'qty': 2, 'price': 10}]},
    // 03 Dec 23:00 Saudi time -> this month, not today
    {'created_at': '2026-12-03T20:00:00Z', 'items': [{'product_id': 'p2', 'qty': 3, 'price': 5}]},
    // November -> all time only; zero qty and lines without product are skipped
    {'created_at': '2026-11-30T12:00:00Z', 'items': [{'product_id': 'p1', 'qty': 1, 'price': 9}, {'product_id': 'p1', 'qty': 0, 'price': 100}, {'name': 'x', 'qty': 1, 'price': 5}]},
    {'created_at': null, 'items': [{'product_id': 'p1', 'qty': 50, 'price': 10}]},
    // 05 Dec 00:30 Saudi time -> after the working date
    {'created_at': '2026-12-04T21:30:00Z', 'items': [{'product_id': 'p1', 'qty': 1, 'price': 10}]},
  ];
  final expenses = [
    {'amount': 5, 'expense_date': '2026-12-04'},
    {'amount': 7, 'expense_date': '2026-12-01'},
    {'amount': 11, 'expense_date': '2026-11-15'},
    {'amount': 3, 'expense_date': '2026-12-05'},
  ];
  final b = computeProfitBuckets(products, sales, expenses, '2026-12-04');

  test('daily (Saudi day)', () {
    final d = b['daily']!;
    expect((d.revenue, d.cost, d.profit, d.qty, d.expense), (20.0, 12.0, 8.0, 2.0, 5.0));
  });
  test('monthly (1st .. working date)', () {
    final m = b['monthly']!;
    expect((m.revenue, m.cost, m.profit, m.qty, m.expense), (35.0, 24.0, 11.0, 5.0, 12.0));
  });
  test('all time', () {
    final a = b['all']!;
    expect((a.revenue, a.cost, a.profit, a.qty, a.expense), (54.0, 36.0, 18.0, 7.0, 26.0));
  });
}
