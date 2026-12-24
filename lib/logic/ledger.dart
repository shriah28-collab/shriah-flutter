// Ledger math shared by Home, WholeSale, Shop and Employees. Moved unchanged from core/calc.dart
// so it can be unit-tested. Pure: no database, no UI. Sums over whole tables come from the database
// (supabase/sql/stabilization/04_totals.sql); here they are only combined.
import '../core/format.dart';
import 'money.dart';

// ---------- wholesale value ----------
double unallocatedPaymentAmount(Map p) => diffSar(p['amount'], p['allocated_amount']);

/// Numbers of the database function wholesale_totals, plus the company opening.
/// What customers owe ([receivable]) and what we owe customers ([customerAdvance]) are two different numbers:
/// one customer's advance never hides another customer's debt.
class WholesaleFinancials {
  final double currentStock, receivable, customerAdvance, openingBalance, openingDue, salesDue, paidIn, wholesaleExpenses;
  const WholesaleFinancials(
      {this.currentStock = 0,
      this.receivable = 0,
      this.customerAdvance = 0,
      this.openingBalance = 0,
      this.openingDue = 0,
      this.salesDue = 0,
      this.paidIn = 0,
      this.wholesaleExpenses = 0});

  factory WholesaleFinancials.fromServer(double opening, Map j) {
    double n(String k) => toNum(j[k]).toDouble();
    return WholesaleFinancials(
        currentStock: n('stock'),
        receivable: n('receivable'),
        customerAdvance: n('customer_advance'),
        openingBalance: opening,
        openingDue: n('opening_due'),
        salesDue: n('sales_due'),
        paidIn: n('paid_in'),
        wholesaleExpenses: n('expenses'));
  }

  /// Stock + what customers owe − advances that belong to customers.
  double get warehouseValue => diffSar(sumSar([currentStock, receivable]), customerAdvance);
  double get convertedToCash => diffSar(openingBalance, warehouseValue);
  double get netAfterExpenses => diffSar(convertedToCash, wholesaleExpenses);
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

/// The same positions from the database's sums per shop (shop_entry_sums): no entry is left out, however many there are.
ShopPositions shopPositionsFromSums(List<Map<String, dynamic>> shops, List<Map<String, dynamic>> sums) {
  final bySum = {for (final x in sums) '${x['shop_id']}': x};
  final byId = <String, double>{}, totals = <String, ShopTotals>{};
  for (final s in shops) {
    final id = '${s['id']}', x = bySum[id] ?? const {};
    double n(String k) => toNum(x[k]).toDouble();
    final t = ShopTotals();
    if (s['shop_type'] == 'simple_cash') {
      t.cashIn = n('simple_in');
      t.simpleExpense = n('simple_out');
      t.position = diffSar(t.cashIn, t.simpleExpense);
    } else {
      t.cashSale = n('cash_sale');
      t.bankWithdraw = n('withdraw_amount');
      t.purchase = n('purchase_amount');
      t.expense = n('expense_amount');
      t.bankSale = n('bank_sale');
      t.position = diffSar(sumSar([t.cashSale, t.bankWithdraw]), sumSar([t.purchase, t.expense]));
    }
    byId[id] = t.position;
    totals[id] = t;
  }
  return ShopPositions(byId, totals, sumSar(byId.values));
}

// ---------- employee outstanding ----------
/// Adds total_given / total_received / balance (given − received) / last_activity to each employee,
/// from the database's sums per employee (employee_entry_sums).
List<Map<String, dynamic>> withEmployeeBalances(List<Map<String, dynamic>> emps, List<Map<String, dynamic>> sums) {
  final m = {for (final x in sums) '${x['employee_id']}': x};
  return [
    for (final e in emps)
      {
        ...e,
        'total_given': toNum(m['${e['id']}']?['given']).toDouble(),
        'total_received': toNum(m['${e['id']}']?['received']).toDouble(),
        'balance': diffSar(m['${e['id']}']?['given'], m['${e['id']}']?['received']),
        'last_activity': m['${e['id']}']?['last_activity']?.toString(),
      },
  ];
}

double sumEmployeeOutstanding(List<Map<String, dynamic>> rows) => sumSar(rows.map((e) => toNum(e['balance'])).where((b) => b > 0));
