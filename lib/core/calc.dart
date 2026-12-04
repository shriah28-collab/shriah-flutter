// Shared "single source of truth" calculations, ported 1:1 from the web app:
//   use-company-opening.ts, use-working-date.tsx, use-wholesale-financials.ts,
//   use-shop-positions.tsx, employee-outstanding.ts, shop-order.ts
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'session.dart';

// ---------- shop order ----------
const shopOrder = ['Azzouz', 'Nujum', 'Aklas', 'Khaled'];

int shopRank(String? name) {
  final i = shopOrder.indexWhere((n) => n.toLowerCase() == (name ?? '').trim().toLowerCase());
  return i < 0 ? 1 << 30 : i;
}

List<Map<String, dynamic>> sortShops(List<Map<String, dynamic>> shops) {
  final l = [...shops];
  l.sort((a, b) {
    final ra = shopRank(a['name']), rb = shopRank(b['name']);
    if (ra != rb) return ra - rb;
    return '${a['name'] ?? ''}'.compareTo('${b['name'] ?? ''}');
  });
  return l;
}

bool isSimpleShop(Map? s) => s?['shop_type'] == 'simple_cash';

List<Map<String, dynamic>> rows(dynamic data) => [for (final r in (data as List? ?? [])) Map<String, dynamic>.from(r as Map)];

/// Shops eligible for new entries exclude archived; history/report views pass includeArchived.
Future<List<Map<String, dynamic>>> fetchShops({bool includeArchived = false}) async {
  var q = db.from('shops').select().eq('is_deleted', false);
  if (!includeArchived) q = q.neq('status', 'archived');
  return sortShops(rows(await q));
}

// ---------- working date ----------
class WorkingDate extends ChangeNotifier {
  WorkingDate._();
  static final WorkingDate instance = WorkingDate._();
  static const _key = 'working_date_v1';
  String date = riyadhToday();

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getString(_key);
    if (v != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v)) date = v;
  }

  Future<void> set(String d) async {
    date = d;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, d);
  }

  bool get isToday => date == riyadhToday();
  Future<void> resetToToday() => set(riyadhToday());

  /// 1st of the working month → working date (Shop Page default range).
  ({String from, String to}) get monthRange => (from: '${date.substring(0, 7)}-01', to: date);
}

// ---------- company opening ----------
const defaultCompanyOpening = 175000.0;

Future<double> fetchCompanyOpening() async {
  try {
    final v = await db.rpc('get_company_opening');
    if (v == null) return defaultCompanyOpening;
    return toNum(v).toDouble();
  } catch (_) {
    return defaultCompanyOpening;
  }
}

// ---------- wholesale value ----------
double unallocatedPaymentAmount(Map p) =>
    ((toNum(p['amount']) * 100).round() - (toNum(p['allocated_amount']) * 100).round()) / 100;

class WholesaleFinancials {
  final double currentStock, receivable, warehouseValue, convertedToCash, openingBalance, openingDue, salesDue, paidIn, wholesaleExpenses;
  WholesaleFinancials(this.currentStock, this.receivable, this.warehouseValue, this.convertedToCash, this.openingBalance,
      this.openingDue, this.salesDue, this.paidIn, this.wholesaleExpenses);
  double get netAfterExpenses => convertedToCash - wholesaleExpenses;
}

Future<WholesaleFinancials> fetchWholesaleFinancials() async {
  final opening = await fetchCompanyOpening();
  final r = await Future.wait<dynamic>([
    db.from('shop_products_safe').select('id,stock,purchase_price,price').eq('is_deleted', false),
    db.from('pos_customers').select('opening_due').eq('is_active', true).eq('is_deleted', false),
    db.from('shop_sales').select('due_amount').eq('is_deleted', false).neq('status', 'cancelled'),
    db.from('pos_payments').select('amount,allocated_amount,kind'),
    db.from('wholesale_expenses').select('amount').eq('is_deleted', false),
  ]);
  double currentStock = 0;
  for (final p in rows(r[0])) {
    final qty = toNum(p['stock']).toDouble();
    final cost = toNum(p['purchase_price']).toDouble();
    currentStock += (qty < 0 ? 0 : qty) * (cost < 0 ? 0 : cost);
  }
  final openingDue = rows(r[1]).fold<double>(0, (s, x) => s + toNum(x['opening_due']));
  final dueSum = rows(r[2]).fold<double>(0, (s, x) => s + toNum(x['due_amount']));
  final paidIn = rows(r[3]).where((p) => p['kind'] == 'payment_in').fold<double>(0, (s, x) => s + unallocatedPaymentAmount(x));
  final rec = openingDue + dueSum - paidIn;
  final receivable = rec < 0 ? 0.0 : rec;
  final value = currentStock + receivable;
  final expenses = rows(r[4]).fold<double>(0, (s, x) => s + toNum(x['amount']));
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

Future<List<Map<String, dynamic>>> fetchAllShopEntries() async =>
    rows(await db.from('shop_entries').select().eq('is_deleted', false));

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
Future<List<Map<String, dynamic>>> fetchEmployeeBalances() async {
  final emps = rows(await db.from('employees').select('id, name, shop_id, shop_name, mobile, iqama, status, user_id').eq('is_deleted', false).order('name'));
  if (emps.isEmpty) return [];
  final ids = emps.map((e) => e['id']).toList();
  final entries = rows(await db.from('employee_entries').select('employee_id, entry_type, amount, txn_date').inFilter('employee_id', ids).eq('is_deleted', false));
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
