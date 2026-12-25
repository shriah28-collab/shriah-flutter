// Port of src/routes/_app/profit-summary.tsx
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'shell.dart';
import '../data/books.dart';

part 'profit_summary_report_view.dart';

String bucketExpense(dynamic note) {
  final n = '${note ?? ''}'.trim();
  return n.isNotEmpty ? n : 'Other Expense';
}

List<Map<String, dynamic>> _breakdown(Map<String, double> m) =>
    (m.entries.map((e) => {'label': e.key, 'amount': e.value}).toList()..sort((a, b) => (b['amount'] as double).compareTo(a['amount'] as double)));

/// computeReport() — identical formulas; result is JSON so it can be saved as a snapshot payload.
Future<Map<String, dynamic>> computeProfitReport(
    {required String scope, String? shopId, required String from, required String to, required String label}) async {
  final allShops = sortShops(rows(await db.from('shops').select('id,name,shop_type').eq('is_deleted', false)));
  final target = scope == 'company' ? allShops : allShops.where((s) => s['id'] == shopId).toList();
  final periodDays = (DateTime.parse(to).difference(DateTime.parse(from)).inDays + 1).clamp(1, 100000);
  final comp = rows(await fetchAllRows(() => db
      .from('company_transactions')
      .select('txn_date,txn_type,category,amount,notes')
      .eq('is_deleted', false)
      .gte('txn_date', from)
      .lte('txn_date', to)
      .order('txn_date', ascending: false)
      .order('id')));
  final inc = <String, double>{}, exp = <String, double>{};
  final ctx = <Map<String, dynamic>>[];
  double ci = 0, ce = 0;
  for (final r in comp) {
    final amt = toNum(r['amount']).toDouble();
    if (amt <= 0) continue;
    final note = '${r['notes'] ?? ''}'.trim();
    final lbl = note.isNotEmpty ? note : '${r['category'] ?? 'Other'}';
    ctx.add({'date': '${r['txn_date'] ?? ''}', 'type': r['txn_type'], 'category': r['category'] ?? 'Other', 'note': note, 'amount': amt});
    if (r['txn_type'] == 'income') {
      ci += amt;
      inc[lbl] = (inc[lbl] ?? 0) + amt;
    } else if (r['txn_type'] == 'expense') {
      ce += amt;
      exp[lbl] = (exp[lbl] ?? 0) + amt;
    }
  }
  final company = {'income': ci, 'expense': ce, 'net': ci - ce, 'income_breakdown': _breakdown(inc), 'expense_breakdown': _breakdown(exp), 'txns': ctx};
  final totals = <String, double>{
    'cash_position': 0,
    'profit_before_expense': 0,
    'total_expense': 0,
    'net_profit': 0,
    'salary_total': 0,
    'salary_employee_count': 0,
    'salary_worked_days_total': 0
  };
  final shops = <Map<String, dynamic>>[];
  if (target.isNotEmpty) {
    final ids = target.map((s) => s['id']).toList();
    final r = await Future.wait<dynamic>([
      fetchAllRows(() => db
          .from('shop_entries')
          .select('shop_id,entry_type,cash_sale,withdraw_amount,purchase_amount,expense_amount,difference,notes,txn_date')
          .eq('is_deleted', false)
          .inFilter('shop_id', ids)
          .gte('txn_date', from)
          .lte('txn_date', to)
          .order('id')),
      db.from('employees').select('id,name,shop_id,monthly_salary').eq('is_deleted', false).inFilter('shop_id', ids),
    ]);
    final entries = rows(r[0]), emps = rows(r[1]);
    for (final s in target) {
      final simple = s['shop_type'] == 'simple_cash';
      double cash = 0, wd = 0, pur = 0, ex = 0, pm = 0, sIn = 0, sEx = 0;
      final buckets = <String, double>{};
      final expenses = <Map<String, dynamic>>[];
      for (final e in entries.where((e) => e['shop_id'] == s['id'])) {
        cash += toNum(e['cash_sale']);
        wd += toNum(e['withdraw_amount']);
        pur += toNum(e['purchase_amount']);
        ex += toNum(e['expense_amount']);
        pm += toNum(e['difference']);
        if (simple) {
          if (e['entry_type'] == 'sale') sIn += toNum(e['cash_sale']);
          if (e['entry_type'] == 'expense') sEx += toNum(e['expense_amount']);
        }
        if (e['entry_type'] == 'expense' && toNum(e['expense_amount']) > 0) {
          final k = bucketExpense(e['notes']);
          buckets[k] = (buckets[k] ?? 0) + toNum(e['expense_amount']);
          expenses.add({'date': '${e['txn_date'] ?? ''}', 'note': k, 'amount': toNum(e['expense_amount']).toDouble()});
        }
      }
      expenses.sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
      final cp = simple ? sIn - sEx : (cash + wd) - (pur + ex);
      final te = simple ? sEx : ex;
      final salaryRows = [
        for (final e in emps.where((e) => e['shop_id'] == s['id']))
          {
            'name': e['name'],
            'monthly_salary': toNum(e['monthly_salary']).toDouble(),
            'worked_days': periodDays,
            'calculated_salary': toNum(e['monthly_salary']) / 30 * periodDays
          },
      ];
      final st = salaryRows.fold<double>(0, (a, x) => a + (x['calculated_salary'] as num));
      final sp = {
        'shop_id': s['id'],
        'shop_name': s['name'],
        'cash_position': cp,
        'profit_before_expense': cp + te,
        'total_expense': te,
        'net_profit': cp,
        'cash_sale': simple ? sIn : cash,
        'bank_withdraw': simple ? 0 : wd,
        'total_purchase': simple ? 0 : pur,
        'plus_minus': simple ? 0 : pm,
        'expense_breakdown': _breakdown(buckets),
        'expenses': expenses,
        'salary_rows': salaryRows,
        'salary_total': st,
        'salary_employee_count': salaryRows.length,
        'salary_worked_days_total': salaryRows.length * periodDays,
      };
      shops.add(sp);
      for (final k in totals.keys) {
        totals[k] = totals[k]! + toNum(sp[k]).toDouble();
      }
    }
  }
  return {
    'scope': scope,
    'period_from': from,
    'period_to': to,
    'period_label': label,
    'period_days': periodDays,
    'shops': shops,
    'totals': totals,
    'company': company,
    'final_business_profit': totals['net_profit']! + (ci - ce),
  };
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

class ProfitSummaryScreen extends StatefulWidget {
  const ProfitSummaryScreen({super.key});
  @override
  State<ProfitSummaryScreen> createState() => _ProfitSummaryScreenState();
}

class _ProfitSummaryScreenState extends State<ProfitSummaryScreen> {
  String scope = 'company', period = 'month';
  String? shopId;
  late String month = WorkingDate.instance.date.substring(0, 7);
  late String cFrom = WorkingDate.instance.date, cTo = WorkingDate.instance.date;
  List<Map<String, dynamic>> shops = [];
  Map<String, dynamic>? report;
  bool busy = false, saved = false;
  String monthStatus = 'open';

  @override
  void initState() {
    super.initState();
    _loadShops();
    _checkMonth();
  }

  Future<void> _loadShops() async {
    try {
      final r = await db.from('shops').select('id,name,shop_type').eq('is_deleted', false);
      safeSet(() {
        shops = sortShops(rows(r));
        shopId ??= shops.isNotEmpty ? '${shops.first['id']}' : null;
      });
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _checkMonth() async {
    try {
      final r = await db.from('monthly_closings').select('status').eq('month', '$month-01').maybeSingle();
      if (mounted) setState(() => monthStatus = r?['status'] == 'closed' ? 'closed' : 'open');
    } catch (e) {
      toastError(e);
    }
  }

  (String, String, String) get _range {
    if (period == 'month') {
      final y = int.parse(month.substring(0, 4)), m = int.parse(month.substring(5, 7));
      return (ymd(DateTime(y, m, 1)), ymd(DateTime(y, m + 1, 0)), '${_months[m - 1]} $y');
    }
    return (cFrom, cTo, fmtRange(cFrom, cTo));
  }

  Future<void> _generate() async {
    if (period == 'month' && monthStatus == 'closed') return toast('This month is closed. Open Monthly Closing History to view it.', error: true);
    setState(() => busy = true);
    try {
      final (f, t, l) = _range;
      final r = await computeProfitReport(scope: scope, shopId: shopId, from: f, to: t, label: l);
      safeSet(() => report = r);
      toast('Report generated');
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _save() async {
    if (busy) return;
    setState(() => busy = true);
    final r = report!;
    final shopsL = r['shops'] as List;
    try {
      await Books.profits.add({
        'name': r['scope'] == 'company' ? '${r['period_label']} · Company' : '${r['period_label']} · ${shopsL.isEmpty ? 'Shop' : shopsL.first['shop_name']}',
        'period_from': r['period_from'],
        'period_to': r['period_to'],
        'scope': r['scope'],
        'shop_id': r['scope'] == 'shop' && shopsL.isNotEmpty ? shopsL.first['shop_id'] : null,
        'shop_name': r['scope'] == 'shop' ? (shopsL.isEmpty ? null : shopsL.first['shop_name']) : 'All Shops',
        'cash_position': r['totals']['cash_position'],
        'total_expense': r['totals']['total_expense'],
        'net_profit': r['totals']['net_profit'],
        'payload': r,
        'created_by': AppSession.instance.user!.id,
      });
      toast('Snapshot saved');
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  String tab = 'report';

  @override
  Widget build(BuildContext context) {
    Widget lbl(String t) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Text(tr(t).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .4, color: AppColors.muted)));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Pill(monthStatus == 'closed' ? tr('CLOSED') : tr('OPEN'), color: monthStatus == 'closed' ? AppColors.danger : AppColors.success),
          const SizedBox(height: 4),
          Pill(tr('READ-ONLY'), color: AppColors.muted),
          const SizedBox(height: 8),
          SegmentTabs(items: [
            ['report', tr('Report')],
            ['saved', tr('Saved Snapshots')]
          ], value: tab, onChanged: (v) => setState(() => tab = v), keyPrefix: 'ps-tab-'),
        ]),
      ),
      Expanded(
        child: tab == 'saved'
            ? _Saved()
            : ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    lbl('Shop'),
                    DropdownButtonFormField<String>(
                      icon: const Icon(Lucide.chevronDown, size: 16),
                      isExpanded: true,
                      initialValue: scope == 'company' ? 'all' : shopId,
                      items: [
                        DropdownMenuItem(value: 'all', child: Text(tr('All Shops'))),
                        for (final s in shops) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}'))
                      ],
                      onChanged: (v) => setState(() {
                        if (v == null || v == 'all') {
                          scope = 'company';
                        } else {
                          scope = 'shop';
                          shopId = v;
                        }
                      }),
                    ),
                    lbl('Period'),
                    DropdownButtonFormField<String>(
                      icon: const Icon(Lucide.chevronDown, size: 16),
                      initialValue: period,
                      items: [
                        DropdownMenuItem(value: 'month', child: Text(tr('Monthly'))),
                        DropdownMenuItem(value: 'custom', child: Text(tr('Custom Date Range')))
                      ],
                      onChanged: (v) => setState(() => period = v ?? 'month'),
                    ),
                    if (period == 'month') ...[
                      lbl('Month'),
                      Container(
                        height: 46,
                        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                        child: Row(children: [
                          IconButton(tooltip: tr('Previous'), icon: const Icon(Lucide.chevronLeft, size: 18), onPressed: () => _shiftMonth(-1)),
                          Expanded(child: Center(child: Text(_range.$3, style: const TextStyle(fontWeight: FontWeight.w500)))),
                          IconButton(tooltip: tr('Next'), icon: const Icon(Lucide.chevronRight, size: 18), onPressed: () => _shiftMonth(1)),
                        ]),
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(children: [
                          Expanded(child: DateField(label: 'From', value: cFrom, onChanged: (v) => setState(() => cFrom = v))),
                          const SizedBox(width: 6),
                          Expanded(child: DateField(label: 'To', value: cTo, onChanged: (v) => setState(() => cTo = v))),
                        ]),
                      ),
                    const SizedBox(height: 14),
                    if (period == 'month' && monthStatus == 'closed')
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.warning.withValues(alpha: .35))),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('This month is closed.'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.warning)),
                          const SizedBox(height: 2),
                          Text(tr('Closed month data is not auto-loaded. View it from Monthly Closing History.'),
                              style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                              onPressed: () => goRoute(context, 'monthly-closing'),
                              icon: const Icon(Lucide.calendarDays, size: 16),
                              label: Text(tr('Open Monthly Closing History'))),
                        ]),
                      )
                    else ...[
                      GradientButton(tr(busy ? 'Generating…' : 'Generate Report'),
                          key: const Key('ps-generate'), icon: Lucide.sparkles, height: 44, onPressed: busy ? null : _generate),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                            child: OutlinedButton.icon(
                                onPressed: report == null ? null : _save, icon: const Icon(Lucide.plus, size: 16), label: FitText(tr('Save Snapshot')))),
                        if (report != null) ...[
                          const SizedBox(width: 8),
                          Expanded(
                              child: OutlinedButton.icon(
                                  onPressed: () => shareProfitReport(context, report!),
                                  icon: const Icon(Lucide.printer, size: 16),
                                  label: FitText(tr('Print / PDF')))),
                        ],
                      ]),
                    ],
                  ]),
                ),
                const SizedBox(height: 10),
                if (report == null)
                  Panel(
                    padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
                    child: Column(children: [
                      Icon(Lucide.fileText, color: AppColors.muted, size: 22),
                      const SizedBox(height: 8),
                      Text(tr('No report yet'), style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(tr('Choose a shop and period, then click Generate Report.'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  )
                else
                  ProfitReportView(report: report!),
              ]),
      ),
    ]);
  }

  void _shiftMonth(int n) {
    final y = int.parse(month.substring(0, 4)), m = int.parse(month.substring(5, 7));
    final d = DateTime(y, m + n, 1);
    setState(() {
      month = '${d.year}-${'${d.month}'.padLeft(2, '0')}';
      report = null;
    });
    _checkMonth();
  }
}

void shareProfitReport(BuildContext context, Map r) {
  final t = r['totals'] as Map, c = r['company'] as Map;
  final b = StringBuffer('*Profit Summary — ${r['period_label']}*\n');
  for (final s in (r['shops'] as List)) {
    b.writeln('${s['shop_name']}: Cash ${num2(s['cash_position'])} · Exp ${num2(s['total_expense'])} · Net ${num2(s['net_profit'])}');
  }
  b
    ..writeln('\nShops net profit: ${sar(t['net_profit'])}')
    ..writeln('Company income: ${sar(c['income'])}')
    ..writeln('Company expense: ${sar(c['expense'])}')
    ..writeln('*Final Business Profit: ${sar(r['final_business_profit'])}*');
  final shops = (r['shops'] as List).cast<Map>();
  final file = 'profit-summary-${'${r['period_label']}'.replaceAll(RegExp(r'[^\w-]+'), '-')}';
  pickOne(context, const [('pdf', Lucide.fileText, 'PDF'), ('excel', Lucide.fileSpreadsheet, 'Excel'), ('text', Lucide.share2, 'Text')], title: 'Print / PDF')
      .then((v) {
    if (v == 'text') Share.share(b.toString());
    if (v == 'pdf') {
      sharePdf(
              '$file.pdf',
              [
                pdfHeader('Profit Summary', subtitle: '${r['period_label']}'),
                pdfTable([
                  'Shop',
                  'Cash position',
                  'Expense',
                  'Net profit'
                ], [
                  for (final s in shops) ['${s['shop_name']}', xMoney(s['cash_position']), xMoney(s['total_expense']), xMoney(s['net_profit'])],
                ], right: {
                  1,
                  2,
                  3
                }),
                pdfSummary([
                  ['Shops net profit', xMoney(t['net_profit'])],
                  ['Company income', xMoney(c['income'])],
                  ['Company expense', xMoney(c['expense'])],
                  ['Final Business Profit', xMoney(r['final_business_profit'])],
                ]),
              ],
              text: 'Profit Summary')
          .catchError((e) => toastError(e));
    }
    if (v == 'excel') {
      shareExcel('$file.xlsx', {
        'Profit': [
          ['Shop', 'Cash position', 'Expense', 'Net profit'],
          for (final s in shops) [s['shop_name'], toNum(s['cash_position']), toNum(s['total_expense']), toNum(s['net_profit'])],
          [],
          ['Shops net profit', toNum(t['net_profit'])],
          ['Company income', toNum(c['income'])],
          ['Company expense', toNum(c['expense'])],
          ['Final Business Profit', toNum(r['final_business_profit'])],
        ],
      }).catchError((e) => toastError(e));
    }
  });
}

/// Colour of the numbers: income green, cost red, profit in the app colour (red when negative).
Color _profitTone(num v) => v < 0 ? AppColors.danger : AppColors.primary;

Widget _statBlock(String label, num v, Color c) => Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 2),
        Money(v, size: 15.5, color: c),
      ]),
    );

/// Small table: grey head line, rows (date, note, amount) and a total.
Widget _moneyRows(String none, List<(String, String, num)> list, String total, num sum, Color c) => Container(
      margin: const EdgeInsets.only(top: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (list.isEmpty)
          Padding(padding: const EdgeInsets.all(12), child: Text(tr(none), style: TextStyle(fontSize: 13, color: AppColors.muted)))
        else ...[
          for (final x in list)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .5)))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 78, child: Text(x.$1, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                Expanded(child: Text(x.$2, style: const TextStyle(fontSize: 13))),
                const SizedBox(width: 8),
                Text(num2(x.$3), style: TextStyle(fontSize: 13, color: c)),
              ]),
            ),
          Container(
            color: AppColors.soft.withValues(alpha: .4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(children: [
              Expanded(child: Text(tr(total), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              Text(num2(sum), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c))
            ]),
          ),
        ],
      ]),
    );
