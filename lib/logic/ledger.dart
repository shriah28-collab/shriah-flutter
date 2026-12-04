// Ledger math shared by Home, WholeSale, Shop and Employees. Moved unchanged from core/calc.dart
// so it can be unit-tested. Pure: no database, no UI.
import '../core/format.dart';

// ---------- wholesale value ----------
double unallocatedPaymentAmount(Map p) =>
    ((toNum(p['amount']) * 100).round() - (toNum(p['allocated_amount']) * 100).round()) / 100;

class WholesaleFinancials {
  final double currentStock, receivable, warehouseValue, convertedToCash, openingBalance, openingDue, salesDue, paidIn, wholesaleExpenses;
  WholesaleFinancials(this.currentStock, this.receivable, this.warehouseValue, this.convertedToCash, this.openingBalance,
      this.openingDue, this.salesDue, this.paidIn, this.wholesaleExpenses);
  double get netAfterExpenses => convertedToCash - wholesaleExpenses;
}

/// Stock value (negative stock / cost count as 0) + receivable (opening due + sales due − unallocated
/// payments in, never below 0). Converted to cash = company opening − (stock + receivable).
WholesaleFinancials computeWholesaleFinancials(double opening, List<Map<String, dynamic>> products, List<Map<String, dynamic>> customers,
    List<Map<String, dynamic>> sales, List<Map<String, dynamic>> payments, List<Map<String, dynamic>> expensesRows) {
  double currentStock = 0;
  for (final p in products) {
    final qty = toNum(p['stock']).toDouble();
    final cost = toNum(p['purchase_price']).toDouble();
    currentStock += (qty < 0 ? 0 : qty) * (cost < 0 ? 0 : cost);
  }
  final openingDue = customers.fold<double>(0, (s, x) => s + toNum(x['opening_due']));
  final dueSum = sales.fold<double>(0, (s, x) => s + toNum(x['due_amount']));
  final paidIn = payments.where((p) => p['kind'] == 'payment_in').fold<double>(0, (s, x) => s + unallocatedPaymentAmount(x));
  final rec = openingDue + dueSum - paidIn;
  final receivable = rec < 0 ? 0.0 : rec;
  final value = currentStock + receivable;
  final expenses = expensesRows.fold<double>(0, (s, x) => s + toNum(x['amount']));
  return WholesaleFinancials(currentStock, receivable, value, opening - value, opening, openingDue, dueSum, paidIn, expenses);
}

// ---------- shop cash position ----------
class ShopTotals {
  double cashSale = 0, bankWithdraw = 0, purchase = 0, expense = 0, bankSale = 0, cashIn = 0, simpleExpense = 0, position = 0;
}

class ShopPositions {
  final Map<String, double> byId;
  final Map<String, ShopTotals> totalsById;
  final double total;
  ShopPositions(this.byId, this.totalsById, this.total);
}

/// full_erp: (Cash Sale + Bank Withdraw) − (Purchase + Expense); simple_cash: Cash In − Expense.
ShopPositions computeShopPositions(List<Map<String, dynamic>> shops, List<Map<String, dynamic>> entries, {String? from, String? to}) {
  final byId = <String, double>{};
  final totals = <String, ShopTotals>{};
  double total = 0;
  for (final s in shops) {
    final seen = <String>{};
    final t = ShopTotals();
    for (final e in entries) {
      if (e['shop_id'] != s['id']) continue;
      final d = '${e['txn_date']}';
      if (from != null && d.compareTo(from) < 0) continue;
      if (to != null && d.compareTo(to) > 0) continue;
      final key = '${e['id'] ?? 'no-id'}|shop_entries|${e['entry_type'] ?? 'unknown'}|$d';
      if (!seen.add(key)) continue;
      if (s['shop_type'] == 'simple_cash') {
        if (e['entry_type'] == 'sale') {
          t.cashIn += toNum(e['cash_sale']);
        } else if (e['entry_type'] == 'expense') {
          t.simpleExpense += toNum(e['expense_amount']);
        }
      } else {
        t.cashSale += toNum(e['cash_sale']);
        t.bankWithdraw += toNum(e['withdraw_amount']);
        t.purchase += toNum(e['purchase_amount']);
        t.expense += toNum(e['expense_amount']);
        t.bankSale += toNum(e['bank_sale']);
      }
    }
    t.position = s['shop_type'] == 'simple_cash' ? t.cashIn - t.simpleExpense : (t.cashSale + t.bankWithdraw) - (t.purchase + t.expense);
    byId['${s['id']}'] = t.position;
    totals['${s['id']}'] = t;
    total += t.position;
  }
  return ShopPositions(byId, totals, total);
}

// ---------- employee outstanding ----------
/// Adds total_given / total_received / balance (given − received) / last_activity to each employee.
List<Map<String, dynamic>> withEmployeeBalances(List<Map<String, dynamic>> emps, List<Map<String, dynamic>> entries) {
  final m = <String, List<dynamic>>{};
  for (final e in entries) {
    final x = m.putIfAbsent('${e['employee_id']}', () => [0.0, 0.0, null]);
    if (e['entry_type'] == 'given') {
      x[0] = (x[0] as double) + toNum(e['amount']);
    } else {
      x[1] = (x[1] as double) + toNum(e['amount']);
    }
    final d = e['txn_date']?.toString();
    if (d != null && (x[2] == null || d.compareTo(x[2] as String) > 0)) x[2] = d;
  }
  return [
    for (final e in emps)
      () {
        final x = m['${e['id']}'] ?? [0.0, 0.0, null];
        return {...e, 'total_given': x[0], 'total_received': x[1], 'balance': (x[0] as double) - (x[1] as double), 'last_activity': x[2]};
      }(),
  ];
}

double sumEmployeeOutstanding(List<Map<String, dynamic>> rows) =>
    rows.fold<double>(0, (s, e) => s + (toNum(e['balance']) > 0 ? toNum(e['balance']).toDouble() : 0));
