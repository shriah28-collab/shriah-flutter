// Shared "single source of truth" calculations, ported 1:1 from the web app:
//   use-company-opening.ts, use-working-date.tsx, use-wholesale-financials.ts,
//   use-shop-positions.tsx, employee-outstanding.ts, shop-order.ts
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestFilterBuilder;

import 'format.dart';
import 'num_input.dart';
import 'offline.dart';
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
/// A delete or an edit of one record. When no row changed (already gone, or not allowed) that is an error,
/// never "Deleted".
Future<void> mustChange(PostgrestFilterBuilder<dynamic> change) async {
  if ((await change.select('id')).isEmpty) throw const InputError('Nothing was changed. The record may be gone already, or your account may not change it.');
}

/// Every row of a query. [complete]: the rows are added up, so without internet a copy of only the last
/// 90 days is refused (the page then says "Not loaded" instead of showing a wrong total).
Future<List<Map<String, dynamic>>> fetchAllRows(dynamic Function() build, {bool complete = false}) =>
    complete ? runZoned(() => _allRows(build), zoneValues: {needAllRows: true}) : _allRows(build);

Future<List<Map<String, dynamic>>> _allRows(dynamic Function() build) async {
  final out = <Map<String, dynamic>>[];
  for (var offset = 0;; offset += 1000) {
    final l = rows(await build().range(offset, offset + 999));
    out.addAll(l);
    // A page is only the last one when it is really short. Deletes that still wait on this phone are taken
    // out of a full page, so up to that many missing rows do not mean the end.
    if (l.isEmpty || l.length < 1000 - OfflineQueue.instance.waitingRemovals) return out;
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
/// The company's opening money. A failed read is an error, never an assumed amount.
Future<double> fetchCompanyOpening() async => toNum(await db.rpc('get_company_opening')).toDouble();

// ---------- totals (added up in the database, see supabase/sql/stabilization/04_totals.sql) ----------
Future<WholesaleFinancials> fetchWholesaleFinancials() async {
  final r = await Future.wait<dynamic>([fetchCompanyOpening(), db.rpc('wholesale_totals')]);
  return WholesaleFinancials.fromServer(r[0] as double, r[1] as Map);
}

/// Sums of the shop entries per shop; no dates = everything.
Future<List<Map<String, dynamic>>> fetchShopSums({String? from, String? to}) async => rows(await db.rpc('shop_entry_sums', params: {'_from': from, '_to': to}));

/// Given and received per employee; no dates = everything.
Future<List<Map<String, dynamic>>> fetchEmployeeSums({String? from, String? to}) async =>
    rows(await db.rpc('employee_entry_sums', params: {'_from': from, '_to': to}));

Future<List<Map<String, dynamic>>> fetchEmployeeBalances() async {
  final r = await Future.wait<dynamic>([
    fetchAllRows(
        () => db.from('employees').select('id, name, shop_id, shop_name, mobile, iqama, status, user_id').eq('is_deleted', false).order('name').order('id')),
    fetchEmployeeSums(),
  ]);
  return withEmployeeBalances(rows(r[0]), rows(r[1]));
}

/// Revenue and cost per day plus the expenses, for the profit card and the profit report.
/// Expenses are null for people who may not see all of them: their profit is shown as gross profit.
Future<({List<Map<String, dynamic>> days, List<Map<String, dynamic>>? expenses})> fetchProfit(String from, String to) async {
  final a = AppSession.instance.access;
  final all = a != null && (a.isAdmin || a.isManager);
  final r = await Future.wait<dynamic>([
    db.rpc('wholesale_profit_days', params: {'_from': from, '_to': to}),
    if (all)
      fetchAllRows(() =>
          db.from('wholesale_expenses').select('id,amount,expense_date').eq('is_deleted', false).gte('expense_date', from).lte('expense_date', to).order('id')),
  ]);
  return (days: rows(r[0]), expenses: all ? rows(r[1]) : null);
}
