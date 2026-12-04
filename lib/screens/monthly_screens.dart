// Ports of src/routes/_app/monthly-snapshot.tsx and monthly-closing.tsx
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import '../core/log.dart';

const _mn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String monthLabelIso(String iso) {
  final y = int.parse(iso.substring(0, 4)), m = int.parse(iso.substring(5, 7));
  return '${_mn[m - 1]} $y';
}

String _first(DateTime d) => ymd(DateTime(d.year, d.month, 1));
String _last(DateTime d) => ymd(DateTime(d.year, d.month + 1, 0));

Widget monthPicker(String iso, void Function(String) onChange) => Row(children: [
      IconButton(icon: const Icon(Icons.chevron_left), onPressed: () {
        final d = DateTime.parse(iso);
        onChange(_first(DateTime(d.year, d.month - 1, 1)));
      }),
      Expanded(child: Center(child: Text(monthLabelIso(iso), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)))),
      IconButton(icon: const Icon(Icons.chevron_right), onPressed: () {
        final d = DateTime.parse(iso);
        onChange(_first(DateTime(d.year, d.month + 1, 1)));
      }),
    ]);

// ---------------- Monthly Snapshot ----------------
Future<Map<String, dynamic>> computeMonthSnapshot(String monthIso) async {
  final opening = await fetchCompanyOpening();
  final d = DateTime.parse(monthIso);
  final from = _first(d), to = _last(d);
  final r = await Future.wait<dynamic>([
    db.from('shops').select().eq('is_deleted', false),
    fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).gte('txn_date', from).lte('txn_date', to).order('id')),
    fetchAllRows(() => db.from('shop_products_safe').select('stock,purchase_price').eq('is_deleted', false).order('id')),
    fetchAllRows(() => db.from('pos_customers').select('opening_due').eq('is_active', true).eq('is_deleted', false).order('id')),
    fetchAllRows(() => db.from('shop_sales').select('due_amount').eq('is_deleted', false).neq('status', 'cancelled').order('id')),
    fetchAllRows(() => db.from('pos_payments').select('amount,allocated_amount,kind').order('id')),
    fetchAllRows(() => db.from('employee_entries').select('entry_type,amount,txn_date').eq('is_deleted', false).lte('txn_date', to).order('id')),
    db.from('parties').select('party_type,opening_payable').eq('is_deleted', false),
  ]);
  final shops = sortShops(rows(r[0])), entries = rows(r[1]);
  final summaries = [
    for (final s in shops)
      () {
        double pos = 0, cash = 0, bank = 0, credit = 0, pur = 0, ex = 0, wd = 0, sIn = 0, sEx = 0;
        final simple = s['shop_type'] == 'simple_cash';
        for (final e in entries.where((e) => e['shop_id'] == s['id'])) {
          pos += toNum(e['pos_sale']);
          cash += toNum(e['cash_sale']);
          bank += toNum(e['bank_sale']);
          credit += toNum(e['credit_sale']);
          pur += toNum(e['purchase_amount']);
          ex += toNum(e['expense_amount']);
          wd += toNum(e['withdraw_amount']);
          if (simple) {
            if (e['entry_type'] == 'sale') sIn += toNum(e['cash_sale']);
            if (e['entry_type'] == 'expense') sEx += toNum(e['expense_amount']);
          }
        }
        return {
          'shop_id': s['id'], 'shop_name': s['name'], 'total_sale': simple ? sIn : pos, 'cash_sale': simple ? sIn : cash, 'bank_sale': simple ? 0 : bank,
          'credit_sale': simple ? 0 : credit, 'purchase': simple ? 0 : pur, 'expense': simple ? sEx : ex, 'withdraw': simple ? 0 : wd,
          'expected_balance': simple ? 0 : bank - wd, 'cash_position': simple ? sIn - sEx : (cash + wd) - (pur + ex),
        };
      }(),
  ];
  final tcp = summaries.fold<double>(0, (a, x) => a + toNum(x['cash_position']));
  final tbb = summaries.fold<double>(0, (a, x) => a + toNum(x['expected_balance']));
  final stock = rows(r[2]).fold<double>(0, (a, p) => a + (toNum(p['stock']) < 0 ? 0 : toNum(p['stock'])) * (toNum(p['purchase_price']) < 0 ? 0 : toNum(p['purchase_price'])));
  final od = rows(r[3]).fold<double>(0, (a, x) => a + toNum(x['opening_due']));
  final ds = rows(r[4]).fold<double>(0, (a, x) => a + toNum(x['due_amount']));
  final pin = rows(r[5]).where((p) => p['kind'] == 'payment_in').fold<double>(0, (a, x) => a + unallocatedPaymentAmount(x));
  final recv = (od + ds - pin).clamp(0, double.infinity).toDouble();
  double given = 0, received = 0;
  for (final e in rows(r[6])) {
    e['entry_type'] == 'given' ? given += toNum(e['amount']) : received += toNum(e['amount']);
  }
  final sup = rows(r[7]).where((p) => p['party_type'] == 'supplier').fold<double>(0, (a, x) => a + toNum(x['opening_payable']));
  return {
    'company': {'total_cash_position': tcp, 'total_bank_balance': tbb, 'total_invest': opening + tcp, 'wholesale_value': stock + recv},
    'shops': summaries,
    'wholesale': {'current_stock': stock, 'receivable': recv, 'value': stock + recv},
    'employees': {'given': given, 'received': received, 'balance': given - received},
    'suppliers': {'total_due': sup},
    'meta': {'company_opening': opening, 'generated_at': DateTime.now().toUtc().toIso8601String()},
  };
}

class MonthlySnapshotScreen extends StatefulWidget {
  const MonthlySnapshotScreen({super.key});
  @override
  State<MonthlySnapshotScreen> createState() => _MonthlySnapshotScreenState();
}

class _MonthlySnapshotScreenState extends State<MonthlySnapshotScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  late String sel = () {
    final n = DateTime.now();
    return _first(DateTime(n.year, n.month - 1, 1));
  }();
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final admin = AppSession.instance.access!.isAdmin;
    return AsyncBody<List<Map<String, dynamic>>>(
      key: _k,
      load: () async => rows(await db.from('monthly_snapshots').select().order('month', ascending: false)),
      builder: (context, list, reload) {
        final exists = list.any((s) => '${s['month']}'.startsWith(sel));
        Future<void> doCreate() async {
          setState(() => busy = true);
          try {
            final p = await computeMonthSnapshot(sel);
            await db.from('monthly_snapshots').insert({'month': sel, 'label': monthLabelIso(sel), 'payload': p, 'created_by': AppSession.instance.user!.id});
            toast('Snapshot saved for ${monthLabelIso(sel)}');
            reload();
          } catch (e) {
            toastError(e);
          }
          if (mounted) setState(() => busy = false);
        }

        return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          Align(alignment: Alignment.centerRight, child: Pill(tr('Read-only archive').toUpperCase(), color: AppColors.muted)),
          const SizedBox(height: 8),
          if (admin)
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(width: 26, height: 26, decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle), child: Icon(Icons.add, size: 16, color: AppColors.primary)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Create Monthly Snapshot'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      Text(tr('Captures month totals + current wholesale / employee / supplier balances.'), style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 10),
                Text(tr('MONTH'), style: TextStyle(fontSize: 10.5, letterSpacing: .4, color: AppColors.muted)),
                const SizedBox(height: 4),
                LayoutBuilder(builder: (context, c) {
                  final monthBox = Container(
                      height: 44,
                      decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                      child: Row(children: [
                        InkWell(onTap: () { final d = DateTime.parse(sel); setState(() => sel = _first(DateTime(d.year, d.month - 1, 1))); }, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.chevron_left, size: 18))),
                        Expanded(child: Center(child: Text(monthLabelIso(sel), maxLines: 1, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)))),
                        InkWell(onTap: () { final d = DateTime.parse(sel); setState(() => sel = _first(DateTime(d.year, d.month + 1, 1))); }, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.chevron_right, size: 18))),
                      ]),
                    );
                  final btn = GradientButton(exists ? tr('Exists') : tr('Create Snapshot'), icon: Icons.add, height: 44, onPressed: busy || exists ? null : doCreate);
                  if (c.maxWidth < 330) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [monthBox, const SizedBox(height: 8), btn]);
                  return Row(children: [Expanded(child: monthBox), const SizedBox(width: 8), SizedBox(width: 150, child: btn)]);
                }),
              ]),
            ),
          const Eyebrow('Saved snapshots'),
          if (list.isEmpty)
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
              child: Column(children: [
                Icon(Icons.description_outlined, color: AppColors.muted, size: 22),
                const SizedBox(height: 8),
                Text(tr('No snapshots yet'), style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(tr('Create your first month-end snapshot above.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          for (final s in list)
            Panel(
              padding: EdgeInsets.zero,
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                title: Text('${s['label'] ?? s['month']}'),
                subtitle: Text(fmtDateTime(s['created_at'])),
                trailing: Text(sar(((s['payload'] as Map?)?['company'] as Map?)?['total_cash_position']), style: const TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text('${s['label']}'), actions: [
                      if (admin)
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await confirm(context, 'Delete snapshot?', danger: true)) return;
                            try {
                              await db.from('monthly_snapshots').delete().eq('id', s['id']);
                              toast('Snapshot deleted');
                              if (context.mounted) Navigator.pop(context);
                              reload();
                            } catch (e) {
                              toastError(e);
                            }
                          },
                        ),
                    ]),
                    body: _SnapshotView(p: (s['payload'] as Map?) ?? {}),
                  ),
                )),
              ),
            ),
        ]);
      },
    );
  }
}

class _SnapshotView extends StatelessWidget {
  final Map p;
  const _SnapshotView({required this.p});
  @override
  Widget build(BuildContext context) {
    final c = (p['company'] as Map?) ?? {}, w = (p['wholesale'] as Map?) ?? {}, e = (p['employees'] as Map?) ?? {};
    final shops = (p['shops'] as List? ?? []).cast<Map>();
    return ListView(padding: const EdgeInsets.all(12), children: [
      Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('PDF'),
          onPressed: () => sharePdf('monthly-snapshot-${p['month'] ?? p['period_label'] ?? riyadhToday()}.pdf', [
            pdfHeader('Monthly Snapshot', subtitle: '${p['month'] ?? p['period_label'] ?? ''}'),
            pdfSummary([['Total Cash Position', xMoney(c['total_cash_position'])], ['Total Bank Balance', xMoney(c['total_bank_balance'])], ['Total Invest', xMoney(c['total_invest'])], ['Wholesale Value', xMoney(c['wholesale_value'])]], title: 'Company'),
            pw.SizedBox(height: 10),
            pdfTable(['Shop', 'Total Sale', 'Cash', 'Bank', 'Credit', 'Purchase', 'Expense', 'Withdraw', 'Expected', 'Cash Position'], [
              for (final s in shops)
                ['${s['shop_name']}', xMoney(s['total_sale']), xMoney(s['cash_sale']), xMoney(s['bank_sale']), xMoney(s['credit_sale']), xMoney(s['purchase']), xMoney(s['expense']), xMoney(s['withdraw']), xMoney(s['expected_balance']), xMoney(s['cash_position'])],
            ], right: {1, 2, 3, 4, 5, 6, 7, 8, 9}, widths: {0: 1.8}, size: 7.5),
            pdfSummary([['Current Stock', xMoney(w['current_stock'])], ['Receivable', xMoney(w['receivable'])], ['Value', xMoney(w['value'])]], title: 'Wholesale'),
            pdfSummary([['Given', xMoney(e['given'])], ['Received', xMoney(e['received'])], ['Balance', xMoney(e['balance'])]], title: 'Employees'),
            pdfSummary([['Total Due', xMoney((p['suppliers'] as Map?)?['total_due'])]], title: 'Suppliers'),
          ], landscape: true, text: 'Monthly Snapshot').catchError((err) => toastError(err)),
        ),
      ),
      SectionCard(title: 'Company', child: Column(children: [
        KV('Total Cash Position', sar(c['total_cash_position'])),
        KV('Total Bank Balance', sar(c['total_bank_balance'])),
        KV('Total Invest', sar(c['total_invest']), bold: true),
        KV('Wholesale Value', sar(c['wholesale_value'])),
      ])),
      for (final s in (p['shops'] as List? ?? []))
        SectionCard(title: '${s['shop_name']}', child: Column(children: [
          KV('Total Sale', sar(s['total_sale'])),
          KV('Cash Sale', sar(s['cash_sale'])),
          KV('Bank Sale', sar(s['bank_sale'])),
          KV('Credit Sale', sar(s['credit_sale'])),
          KV('Purchase', sar(s['purchase'])),
          KV('Expense', sar(s['expense'])),
          KV('Withdraw', sar(s['withdraw'])),
          KV('Expected Balance', sar(s['expected_balance'])),
          KV('Cash Position', sar(s['cash_position']), bold: true),
        ])),
      SectionCard(title: 'Wholesale', child: Column(children: [KV('Current Stock', sar(w['current_stock'])), KV('Receivable', sar(w['receivable'])), KV('Value', sar(w['value']), bold: true)])),
      SectionCard(title: 'Employees', child: Column(children: [KV('Given', sar(e['given'])), KV('Received', sar(e['received'])), KV('Balance', sar(e['balance']), bold: true)])),
      SectionCard(title: 'Suppliers', child: KV('Total Due', sar((p['suppliers'] as Map?)?['total_due']))),
    ]);
  }
}

// ---------------- Monthly Closing ----------------
String expectedReopenPassword(String monthIso) {
  const short = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final y = monthIso.substring(2, 4), m = int.parse(monthIso.substring(5, 7));
  return '${short[m - 1]}$y';
}

Future<Map<String, dynamic>> buildClosingSnapshot(String monthKey) async {
  final d = DateTime.parse(monthKey);
  final from = _first(d), to = _last(d);
  final r = await Future.wait<dynamic>([
    db.from('shops').select('id,name,shop_type').eq('is_deleted', false),
    fetchAllRows(() => db.from('shop_entries').select('shop_id,entry_type,cash_sale,withdraw_amount,purchase_amount,expense_amount').eq('is_deleted', false).gte('txn_date', from).lte('txn_date', to).order('id')),
    fetchAllRows(() => db.from('company_transactions').select('txn_type,amount').eq('is_deleted', false).gte('txn_date', from).lte('txn_date', to).order('id')),
    db.from('company_opening_balances').select('amount').eq('month', monthKey).maybeSingle(),
  ]);
  final shops = sortShops(rows(r[0])), entries = rows(r[1]), comp = rows(r[2]);
  final breakdown = <Map<String, dynamic>>[];
  double sInc = 0, sExp = 0, sProfit = 0;
  for (final s in shops) {
    final simple = s['shop_type'] == 'simple_cash';
    double cash = 0, wd = 0, pur = 0, ex = 0, cin = 0, cex = 0;
    for (final e in entries.where((e) => e['shop_id'] == s['id'])) {
      cash += toNum(e['cash_sale']);
      wd += toNum(e['withdraw_amount']);
      pur += toNum(e['purchase_amount']);
      ex += toNum(e['expense_amount']);
      if (simple) {
        if (e['entry_type'] == 'sale') cin += toNum(e['cash_sale']);
        if (e['entry_type'] == 'expense') cex += toNum(e['expense_amount']);
      }
    }
    final income = simple ? cin : cash + wd, exp = simple ? cex : pur + ex;
    breakdown.add({'shop_id': s['id'], 'name': s['name'] ?? '—', 'income': income, 'expense': exp, 'profit': income - exp});
    sInc += simple ? cin : cash + wd - pur;
    sExp += simple ? cex : ex;
    sProfit += income - exp;
  }
  final ci = comp.where((x) => x['txn_type'] == 'income').fold<double>(0, (a, x) => a + toNum(x['amount']));
  final ce = comp.where((x) => x['txn_type'] == 'expense').fold<double>(0, (a, x) => a + toNum(x['amount']));
  return {
    'period_start': from, 'period_end': to, 'total_shop_income': sInc, 'total_shop_expense': sExp, 'total_shop_profit': sProfit,
    'company_income': ci, 'company_expense': ce, 'company_net': ci - ce, 'final_business_profit': sProfit + ci - ce,
    'total_shop_cash_position': sProfit, 'opening_balance': toNum((r[3] as Map?)?['amount']).toDouble(), 'bank_balance': 0, 'shops': breakdown,
  };
}

class MonthlyClosingScreen extends StatefulWidget {
  const MonthlyClosingScreen({super.key});
  @override
  State<MonthlyClosingScreen> createState() => _MonthlyClosingScreenState();
}

class _MonthlyClosingScreenState extends State<MonthlyClosingScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  late String month = _first(DateTime.now());
  final bank = TextEditingController();
  bool busy = false;

  Future<void> _close() async {
    final uid = AppSession.instance.user!.id;
    if (!await confirm(context, 'Close ${monthLabelIso(month)}?', message: tr('Entries of this month will be locked. Final profit carries forward to next month opening balance.'), ok: 'Close Month')) return;
    setState(() => busy = true);
    try {
      final snap = await buildClosingSnapshot(month);
      final b = double.tryParse(bank.text) ?? 0;
      await db.from('monthly_closings').upsert({
        'month': month, 'status': 'closed', 'closed_at': DateTime.now().toUtc().toIso8601String(), 'closed_by': uid, 'reopened_at': null, 'reopened_by': null,
        'bank_balance': b, 'total_shop_income': snap['total_shop_income'], 'total_shop_expense': snap['total_shop_expense'], 'total_shop_profit': snap['total_shop_profit'],
        'company_income': snap['company_income'], 'company_expense': snap['company_expense'], 'final_business_profit': snap['final_business_profit'],
        'total_shop_cash_position': snap['total_shop_cash_position'], 'snapshot': {...snap, 'bank_balance': b},
      }, onConflict: 'month');
      final d = DateTime.parse(month);
      try {
        await db.from('company_opening_balances').upsert({'month': _first(DateTime(d.year, d.month + 1, 1)), 'amount': snap['final_business_profit'], 'notes': 'Auto: carried from ${month.substring(0, 7)}', 'created_by': uid}, onConflict: 'month');
      } catch (e, st) {
        logError('monthly close carry-forward', e, st);
        toast('Month closed, but next month\'s opening balance could not be saved. Set it in Company Transactions → Opening Balance.', error: true);
      }
      toast('${monthLabelIso(month)} closed');
      bank.clear();
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _reopen(Map c) async {
    final pwd = await promptText(context, 'Reopen ${monthLabelIso('${c['month']}')}?', hint: tr('Enter reopen password'));
    if (pwd == null) return;
    if (pwd.trim() != expectedReopenPassword('${c['month']}')) return toast('Wrong password', error: true);
    try {
      await db.from('monthly_closings').update({'status': 'reopened', 'reopened_at': DateTime.now().toUtc().toIso8601String(), 'reopened_by': AppSession.instance.user!.id}).eq('id', c['id']);
      toast('${monthLabelIso('${c['month']}')} reopened');
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Monthly Closing can only be performed by an administrator.');
    return AsyncBody<(List<Map<String, dynamic>>, Map<String, String>)>(
      key: _k,
      load: () async => (rows(await db.from('monthly_closings').select().order('month', ascending: false)), await profileNames()),
      builder: (context, d, reload) {
        final (list, names) = d;
        final cur = list.where((c) => '${c['month']}'.startsWith(month)).firstOrNull;
        final closed = cur?['status'] == 'closed';
        final reopened = cur?['status'] == 'reopened';
        Widget lbl(String t) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(tr(t), style: TextStyle(fontSize: 12, color: AppColors.muted)));
        return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(Icons.calendar_month_outlined, size: 15, color: AppColors.muted),
                const SizedBox(width: 6),
                Expanded(child: Text(tr('SELECT MONTH'), style: TextStyle(fontSize: 11, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.muted))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: closed ? AppColors.danger : (reopened ? AppColors.warning : const Color(0xFF10B981)), borderRadius: BorderRadius.circular(999)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(closed ? Icons.lock : Icons.lock_open, size: 11, color: Colors.white),
                    const SizedBox(width: 3),
                    Text(tr(closed ? 'CLOSED' : (reopened ? 'REOPENED' : 'OPEN')), style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ]),
              lbl('Month'),
              Container(
                height: 44,
                decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                child: monthPicker(month, (v) => setState(() => month = v)),
              ),
              if (!closed) ...[
                lbl('Bank balance (SAR)'),
                TextField(controller: bank, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: '0.00')),
                const SizedBox(height: 12),
                GradientButton(tr('Close Month'), icon: Icons.lock_outline, height: 42, onPressed: busy ? null : _close),
              ] else ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(onPressed: () => _reopen(cur!), icon: const Icon(Icons.lock_open), label: Text(tr('Reopen'))),
              ],
            ]),
          ),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Icon(Icons.history, size: 15, color: AppColors.foreground), const SizedBox(width: 6), Text(tr('Closing History'), style: const TextStyle(fontWeight: FontWeight.w600))]),
              const SizedBox(height: 4),
              if (list.isEmpty) Text(tr('No closings yet.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          for (final c in list)
            Panel(
              padding: EdgeInsets.zero,
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ExpansionTile(
                shape: const Border(),
                title: Text(monthLabelIso('${c['month']}')),
                subtitle: Text('${tr('${c['status']}')} · ${tr('Final Business Profit')} ${sar(c['final_business_profit'])}'),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                children: [
                  KV('Shop income', sar(c['total_shop_income'])),
                  KV('Shop expense', sar(c['total_shop_expense'])),
                  KV('Shop profit', sar(c['total_shop_profit'])),
                  KV('Company income', sar(c['company_income'])),
                  KV('Company expense', sar(c['company_expense'])),
                  KV('Bank balance', sar(c['bank_balance'])),
                  KV('Final Business Profit', sar(c['final_business_profit']), bold: true),
                  for (final s in (((c['snapshot'] as Map?)?['shops'] as List?) ?? [])) KV('  ${s['name']}', '${num2(s['income'])} − ${num2(s['expense'])} = ${num2(s['profit'])}'),
                  KV('Closed', '${fmtDateTime(c['closed_at'])} · ${names['${c['closed_by']}'] ?? ''}'),
                  if (c['reopened_at'] != null) KV('Reopened', '${fmtDateTime(c['reopened_at'])} · ${names['${c['reopened_by']}'] ?? ''}'),
                  if (c['status'] == 'closed') TextButton(onPressed: () => _reopen(c), child: Text(tr('Reopen'))),
                ],
              ),
            ),
        ]);
      },
    );
  }
}
