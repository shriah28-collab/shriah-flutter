import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/profit.dart';

void main() {
  // What the database answers for each day (wholesale_profit_days).
  final days = [
    {'day': '2026-12-04', 'revenue': 20, 'cost': 12},
    {'day': '2026-12-01', 'revenue': '15.5', 'cost': 12.25},
    {'day': '2026-11-30', 'revenue': 9, 'cost': 30}, // sold below cost
    {'day': '2026-12-05', 'revenue': 10, 'cost': 6}, // after the working date
  ];
  final expenses = [
    {'amount': 5, 'expense_date': '2026-12-04'},
    {'amount': 7, 'expense_date': '2026-12-01'},
    {'amount': 11, 'expense_date': '2026-11-15'},
    {'amount': 3, 'expense_date': '2026-12-05'},
  ];

  test('daily, monthly (1st … working date) and all time', () {
    final b = profitBuckets(days, expenses, '2026-12-04');
    expect(b['daily'], (revenue: 20.0, cost: 12.0, gross: 8.0, expense: 5.0, net: 3.0));
    expect(b['monthly'], (revenue: 35.5, cost: 24.25, gross: 11.25, expense: 12.0, net: -.75));
    expect(b['all'], (revenue: 54.5, cost: 60.25, gross: -5.75, expense: 26.0, net: -31.75));
  });

  test('MON-14: without the right to see expenses there is no net profit, not a too high one', () {
    final d = profitBuckets(days, null, '2026-12-04')['daily']!;
    expect((d.gross, d.expense, d.net), (8.0, null, null));
  });

  test('a period with both ends included', () {
    final s = sumProfit(days, expenses, from: '2026-11-30', to: '2026-12-01');
    expect((s.revenue, s.cost, s.expense), (24.5, 42.25, 7.0));
  });

  test('nothing sold', () => expect(sumProfit(const [], const []), (revenue: 0.0, cost: 0.0, gross: 0.0, expense: 0.0, net: 0.0)));
}
