import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/ledger.dart';

void main() {
  group('unallocatedPaymentAmount', () {
    test('subtracts in halalas (no float drift)', () {
      expect(unallocatedPaymentAmount({'amount': 0.3, 'allocated_amount': 0.1}), 0.2);
      expect(unallocatedPaymentAmount({'amount': '100.10', 'allocated_amount': null}), 100.1);
    });
  });

  group('computeWholesaleFinancials', () {
    final products = [
      {'stock': 10, 'purchase_price': 5},
      {'stock': -3, 'purchase_price': 7}, // negative stock counts as 0
      {'stock': 2, 'purchase_price': -1}, // negative cost counts as 0
    ];
    test('stock, receivable, value, converted, expenses', () {
      final f = computeWholesaleFinancials(
        10000,
        products,
        [{'opening_due': 100}, {'opening_due': 50}],
        [{'due_amount': 200}, {'due_amount': '30.5'}],
        [{'kind': 'payment_in', 'amount': 100, 'allocated_amount': 40}, {'kind': 'payment_out', 'amount': 999}],
        [{'amount': 12}, {'amount': 8}],
      );
      expect(f.currentStock, 50);
      expect(f.openingDue, 150);
      expect(f.salesDue, 230.5);
      expect(f.paidIn, 60);
      expect(f.receivable, 320.5);
      expect(f.warehouseValue, 370.5);
      expect(f.convertedToCash, 9629.5);
      expect(f.wholesaleExpenses, 20);
      expect(f.netAfterExpenses, 9609.5);
    });
    test('receivable never goes below zero', () {
      final f = computeWholesaleFinancials(0, [], [{'opening_due': 10}], [], [{'kind': 'payment_in', 'amount': 1000}], []);
      expect(f.receivable, 0);
      expect(f.warehouseValue, 0);
    });
  });

  group('computeShopPositions', () {
    final shops = [
      {'id': 'a', 'shop_type': 'full_erp'},
      {'id': 'b', 'shop_type': 'simple_cash'},
    ];
    final entries = [
      {'id': 1, 'shop_id': 'a', 'entry_type': 'sale', 'txn_date': '2026-12-01', 'cash_sale': 100, 'bank_sale': 50},
      {'id': 1, 'shop_id': 'a', 'entry_type': 'sale', 'txn_date': '2026-12-01', 'cash_sale': 100, 'bank_sale': 50}, // duplicate row
      {'id': 2, 'shop_id': 'a', 'entry_type': 'withdraw', 'txn_date': '2026-12-02', 'withdraw_amount': 30},
      {'id': 3, 'shop_id': 'a', 'entry_type': 'purchase', 'txn_date': '2026-12-02', 'purchase_amount': 40},
      {'id': 4, 'shop_id': 'a', 'entry_type': 'expense', 'txn_date': '2026-12-03', 'expense_amount': 10},
      {'id': 5, 'shop_id': 'b', 'entry_type': 'sale', 'txn_date': '2026-12-01', 'cash_sale': 70},
      {'id': 6, 'shop_id': 'b', 'entry_type': 'expense', 'txn_date': '2026-12-05', 'expense_amount': 20},
      {'id': 7, 'shop_id': 'b', 'entry_type': 'purchase', 'txn_date': '2026-12-01', 'purchase_amount': 99}, // ignored for simple shops
      {'id': 8, 'shop_id': 'zzz', 'entry_type': 'sale', 'txn_date': '2026-12-01', 'cash_sale': 5000}, // unknown shop
    ];
    test('all time', () {
      final p = computeShopPositions(shops, entries);
      expect(p.byId['a'], 80); // (100 + 30) - (40 + 10)
      expect(p.totalsById['a']!.bankSale, 50);
      expect(p.byId['b'], 50); // 70 - 20
      expect(p.total, 130);
    });
    test('date range is inclusive', () {
      final p = computeShopPositions(shops, entries, from: '2026-12-02', to: '2026-12-02');
      expect(p.byId['a'], -10);
      expect(p.byId['b'], 0);
      expect(p.total, -10);
    });
  });

  group('employee balances', () {
    test('given minus received, last activity, outstanding ignores negatives', () {
      final l = withEmployeeBalances([
        {'id': 'e1', 'name': 'A'},
        {'id': 'e2', 'name': 'B'},
        {'id': 'e3', 'name': 'C'},
      ], [
        {'employee_id': 'e1', 'entry_type': 'given', 'amount': 500, 'txn_date': '2026-11-01'},
        {'employee_id': 'e1', 'entry_type': 'received', 'amount': 200, 'txn_date': '2026-12-01'},
        {'employee_id': 'e2', 'entry_type': 'received', 'amount': 100, 'txn_date': '2026-10-01'},
      ]);
      expect(l[0]['balance'], 300);
      expect(l[0]['last_activity'], '2026-12-01');
      expect(l[1]['balance'], -100);
      expect(l[2]['balance'], 0);
      expect(l[2]['last_activity'], isNull);
      expect(sumEmployeeOutstanding(l), 300);
    });
  });
}
