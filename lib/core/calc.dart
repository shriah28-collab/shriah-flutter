// Shared "single source of truth" calculations, ported 1:1 from the web app:
//   use-company-opening.ts, use-working-date.tsx, use-wholesale-financials.ts,
//   use-shop-positions.tsx, employee-outstanding.ts, shop-order.ts
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'session.dart';
import '../logic/ledger.dart';
export '../logic/ledger.dart';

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

/// Reads every row of a query, 1000 at a time (Supabase returns at most 1000 rows per request).
/// [build] must return a fresh query with a stable order (end it with .order('id')).
Future<List<Map<String, dynamic>>> fetchAllRows(dynamic Function() build) async {
  final out = <Map<String, dynamic>>[];
  for (var offset = 0;; offset += 1000) {
    final data = await build().range(offset, offset + 999);
    final l = rows(data);
    out.addAll(l);
    if (l.length < 1000) return out;
  }
}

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

Future<WholesaleFinancials> fetchWholesaleFinancials() async {
  final opening = await fetchCompanyOpening();
  final r = await Future.wait<dynamic>([
    fetchAllRows(() => db.from('shop_products_safe').select('id,stock,purchase_price,price').eq('is_deleted', false).order('id')),
    fetchAllRows(() => db.from('pos_customers').select('opening_due').eq('is_active', true).eq('is_deleted', false).order('id')),
    fetchAllRows(() => db.from('shop_sales').select('due_amount').eq('is_deleted', false).neq('status', 'cancelled').order('id')),
    fetchAllRows(() => db.from('pos_payments').select('amount,allocated_amount,kind').order('id')),
    fetchAllRows(() => db.from('wholesale_expenses').select('amount').eq('is_deleted', false).order('id')),
  ]);
  return computeWholesaleFinancials(opening, rows(r[0]), rows(r[1]), rows(r[2]), rows(r[3]), rows(r[4]));
}

Future<List<Map<String, dynamic>>> fetchAllShopEntries() async =>
    rows(await fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).order('id')));

// ---------- employee outstanding ----------
Future<List<Map<String, dynamic>>> fetchEmployeeBalances() async {
  final emps = rows(await db.from('employees').select('id, name, shop_id, shop_name, mobile, iqama, status, user_id').eq('is_deleted', false).order('name'));
  if (emps.isEmpty) return [];
  final ids = emps.map((e) => e['id']).toList();
  final entries = rows(await fetchAllRows(() => db.from('employee_entries').select('employee_id, entry_type, amount, txn_date').inFilter('employee_id', ids).eq('is_deleted', false).order('id')));
  return withEmployeeBalances(emps, entries);
}


