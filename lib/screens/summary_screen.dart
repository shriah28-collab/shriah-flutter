// Port of src/routes/_app/summary.tsx (Home).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'shell.dart';
import '../core/log.dart';
import '../core/num_input.dart';
import '../ui/load_state.dart';
import '../logic/money.dart';
import '../data/books.dart';

part 'summary_view.dart';

/// Null = this part could not be loaded. Every total that needs it is then unknown too.
class _HomeData {
  final double? companyOpening, totalShopCash, wholesaleValue, employeeOutstanding, companyBalance, companyOpeningMonth;
  final WholesaleFinancials? wh;
  final List<({String id, String name, double position})> shops;
  final List<Map<String, dynamic>> snapshots;
  final List<String> failed;
  _HomeData(this.companyOpening, this.totalShopCash, this.wholesaleValue, this.employeeOutstanding, this.companyBalance, this.companyOpeningMonth, this.wh,
      this.shops, this.snapshots, this.failed);
  double? get totalInvest => sumKnown([companyOpening, totalShopCash, companyBalance]);
  double? get cashInApp {
    final i = totalInvest, w = wholesaleValue, e = employeeOutstanding;
    return i == null || w == null || e == null ? null : diffSar(diffSar(i, w), e);
  }
}

Future<_HomeData> _load() async {
  final range = WorkingDate.instance.monthRange;
  final monthKey = '${range.from.substring(0, 7)}-01';
  final p = LoadParts();
  final opening = p.get('Company opening', fetchCompanyOpening);
  final shopRows = p.get('Shops', () async => rows(await db.from('shops').select().eq('is_deleted', false)));
  final sums = p.get('Shop cash', () => fetchShopSums(from: range.from, to: range.to));
  final wholesale = p.get('Wholesale', fetchWholesaleFinancials);
  final employees = p.get('Employees', fetchEmployeeBalances);
  final company = p.get(
      'Company transactions',
      () => fetchAllRows(() => db
          .from('company_transactions')
          .select('txn_type, amount')
          .eq('is_deleted', false)
          .gte('txn_date', range.from)
          .lte('txn_date', range.to)
          .order('id')));
  final month = p.get('Month opening',
      () async => toNum((await db.from('company_opening_balances').select('amount').eq('month', monthKey).maybeSingle())?['amount']).toDouble());
  final saved = p.get(
      'Cash In Hand History',
      () async =>
          rows(await db.from('cash_in_hand_snapshots').select().order('snapshot_date', ascending: false).order('created_at', ascending: false).limit(60)));

  final shops = sortShops(await shopRows ?? const []),
      sumRows = await sums,
      wh = await wholesale,
      emps = await employees,
      tx = await company,
      openMonth = await month;
  final pos = sumRows == null || !p.has('Shops') ? null : shopPositionsFromSums(shops, sumRows);
  double? balance;
  if (tx != null && openMonth != null) {
    balance = sumSar([
      openMonth,
      for (final t in tx)
        t['txn_type'] == 'income'
            ? toNum(t['amount'])
            : t['txn_type'] == 'expense'
                ? -toNum(t['amount'])
                : 0
    ]);
  }
  return _HomeData(await opening, pos?.total, wh?.warehouseValue, emps == null ? null : sumEmployeeOutstanding(emps), balance, openMonth, wh,
      [for (final s in shops) (id: '${s['id']}', name: '${s['name']}', position: pos?.byId['${s['id']}'] ?? 0)], await saved ?? const [], p.failed);
}

class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key});

  @override
  Widget build(BuildContext context) => AsyncBody<_HomeData>(
        load: _load,
        builder: (context, d, reload) => _SummaryView(d, reload),
      );
}

class _Holder {
  String name;
  double amount;
  _Holder(this.name, this.amount);
}
