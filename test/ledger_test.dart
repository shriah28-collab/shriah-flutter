import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/logic/ledger.dart';

void main() {
  group('unallocatedPaymentAmount', () {
    test('subtracts in halalas (no float drift)', () {
      expect(unallocatedPaymentAmount({'amount': 0.3, 'allocated_amount': 0.1}), 0.2);
      expect(unallocatedPaymentAmount({'amount': '100.10', 'allocated_amount': null}), 100.1);
    });
  });

  group('WholesaleFinancials', () {
    // The database sends sums (04_totals.sql); the app only combines them.
    final f = WholesaleFinancials.fromServer(
        10000, {'stock': 50, 'receivable': '320.5', 'customer_advance': 20.5, 'opening_due': 150, 'sales_due': 230.5, 'paid_in': 60, 'expenses': 20});
    test('value = stock + receivable − advances', () {
      expect((f.currentStock, f.receivable, f.customerAdvance), (50.0, 320.5, 20.5));
      expect(f.warehouseValue, 350);
      expect(f.convertedToCash, 9650);
      expect(f.netAfterExpenses, 9630);
    });
    test("MON-02: one customer's advance does not hide another customer's due", () {
      // A owes 5,000, B paid 3,000 in advance: we have 5,000 to collect and 3,000 to give back.
      final x = WholesaleFinancials.fromServer(0, {'receivable': 5000, 'customer_advance': 3000});
      expect((x.receivable, x.customerAdvance, x.warehouseValue), (5000.0, 3000.0, 2000.0));
    });
    test('no float dust', () => expect(WholesaleFinancials.fromServer(0, {'stock': .1, 'receivable': .2}).warehouseValue, .3));
  });

  test("shopPositionsFromSums gives the same answer as adding every entry", () {
    final shops = [
      {'id': 'a', 'shop_type': 'full_erp'},
      {'id': 'b', 'shop_type': 'simple_cash'},
      {'id': 'c', 'shop_type': 'full_erp'}
    ];
    final p = shopPositionsFromSums(shops, [
      {'shop_id': 'a', 'cash_sale': 100, 'bank_sale': 50, 'withdraw_amount': 30, 'purchase_amount': 40, 'expense_amount': 10},
      {'shop_id': 'b', 'simple_in': 70, 'simple_out': '20', 'purchase_amount': 99},
    ]);
    expect((p.byId['a'], p.byId['b'], p.byId['c'], p.total), (80.0, 50.0, 0.0, 130.0));
    expect(p.totalsById['a']!.bankSale, 50);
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
        {'employee_id': 'e1', 'given': 500, 'received': 200, 'last_activity': '2026-12-01'},
        {'employee_id': 'e2', 'given': 0, 'received': 100, 'last_activity': '2026-10-01'},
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
