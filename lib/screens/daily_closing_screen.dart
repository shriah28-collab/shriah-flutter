// Port of src/routes/_app/daily-closing.tsx
import 'package:flutter/material.dart';

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/share_card.dart';
import '../ui/widgets.dart';
import 'closing_assistant.dart';

const _warehouseTarget = 'Wholesale';

class DailyClosingScreen extends StatefulWidget {
  const DailyClosingScreen({super.key});
  @override
  State<DailyClosingScreen> createState() => _DailyClosingScreenState();
}

class _Holder {
  String name;
  double amount;
  _Holder(this.name, this.amount);
}

class _Day {
  late List<Map<String, dynamic>> shopEntries, whEntries, empEntries, tomorrowPurchases, txns, shops, closings;
  Map<String, dynamic>? prev, existing;
}

class _DailyClosingScreenState extends State<DailyClosingScreen> {
  final a = AppSession.instance.access!;
  late String date = WorkingDate.instance.date;
  _Day? d;
  Object? err;
  List<_Holder> holders = [_Holder('Main Drawer', 0)];
  String openingOverride = '';
  bool openingLocked = true, distLocked = true, saving = false;
  final notes = TextEditingController();
  List<({String name, double amount})> distribution = [];
  int formKey = 0;

  String get nextDate => ymd(DateTime.parse(date).add(const Duration(days: 1)));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        db.from('shop_entries').select().eq('is_deleted', false).eq('txn_date', date),
        db.from('warehouse_ledger').select().eq('is_deleted', false).eq('txn_date', date),
        db.from('employee_entries').select().eq('is_deleted', false).eq('txn_date', date),
        db.from('shop_entries').select().eq('is_deleted', false).eq('txn_date', nextDate).eq('entry_type', 'purchase'),
        db.from('transactions').select().eq('is_deleted', false).eq('txn_date', date),
        db.from('shops').select('id,name,status').eq('is_deleted', false),
        db.from('daily_closings').select().eq('is_deleted', false).lt('closing_date', date).order('closing_date', ascending: false).limit(1).maybeSingle(),
        db.from('daily_closings').select().eq('is_deleted', false).eq('closing_date', date).maybeSingle(),
        db.from('daily_closings').select().eq('is_deleted', false).order('closing_date', ascending: false).limit(30),
      ]);
      final x = _Day()
        ..shopEntries = rows(r[0])
        ..whEntries = rows(r[1])
        ..empEntries = rows(r[2])
        ..tomorrowPurchases = rows(r[3])
        ..txns = rows(r[4])
        ..shops = rows(r[5])
        ..prev = r[6] as Map<String, dynamic>?
        ..existing = r[7] as Map<String, dynamic>?
        ..closings = rows(r[8]);
      setState(() {
        d = x;
        err = null;
        _hydrate();
      });
    } catch (e) {
      setState(() => err = e);
    }
  }

  List<String> get distTargets => [
        ...sortShops(d!.shops.where((s) => s['status'] != 'archived').toList()).map((s) => '${s['name']}'),
        _warehouseTarget,
      ];

  String shopName(dynamic id) => '${d!.shops.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';

  List<({String name, double amount})> get autoDistribution {
    final by = <String, double>{};
    for (final e in d!.tomorrowPurchases) {
      final n = shopName(e['shop_id']);
      by[n] = (by[n] ?? 0) + toNum(e['purchase_amount']);
    }
    return [for (final n in distTargets) (name: n, amount: (by[n] ?? 0).floorToDouble())];
  }

  void _hydrate() {
    final ex = d!.existing;
    formKey++;
    openingLocked = true;
    distLocked = true;
    if (ex != null) {
      final saved = (ex['holders'] as List? ?? []).where((h) => h != null && (h['name'] != null || h['amount'] != null)).toList();
      holders = saved.isNotEmpty ? [for (final h in saved) _Holder('${h['name'] ?? 'Cash'}', toNum(h['amount']).toDouble())] : [_Holder('Main Drawer', toNum(ex['counted_cash']).toDouble())];
      openingOverride = '${ex['opening_cash'] ?? ''}';
      notes.text = '${ex['notes'] ?? ''}';
      final sd = (ex['distribution'] as List? ?? []);
      final l = [
        for (final n in distTargets)
          (
            name: n,
            amount: toNum(sd.where((r) {
              final rn = '${r?['name'] ?? ''}'.toLowerCase();
              return rn == n.toLowerCase() || (n.toLowerCase() == 'wholesale' && rn == 'warehouse');
            }).firstOrNull?['amount']).toDouble()
          ),
      ];
      for (final r in sd) {
        final nm = '${r?['name'] ?? ''}';
        if (nm.isNotEmpty && toNum(r['amount']) > 0 && nm.toLowerCase() != 'warehouse' && !l.any((x) => x.name.toLowerCase() == nm.toLowerCase())) {
          l.add((name: nm, amount: toNum(r['amount']).toDouble()));
        }
      }
      distribution = l;
    } else {
      holders = [_Holder('Main Drawer', 0)];
      openingOverride = '';
      notes.text = '';
      distribution = autoDistribution;
    }
  }

  double _sumWhere(List<Map<String, dynamic>> l, bool Function(Map) f, String field) => l.where(f).fold(0, (s, e) => s + toNum(e[field]));

  Widget _bigTotal(String label, double v, Color c) => Panel(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: .08), AppColors.card]),
        borderColor: c.withValues(alpha: .2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 10.5, letterSpacing: .5, fontWeight: FontWeight.w600, color: c)),
          const SizedBox(height: 4),
          Money(v, size: 26, color: c),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (err != null && d == null) return ErrorView(err!, onRetry: _load);
    if (d == null) return const Loading();
    final x = d!;
    final suggestedOpening = toNum(x.prev?['counted_cash']).toDouble();
    final openingCash = openingLocked ? suggestedOpening : (openingOverride.isEmpty ? suggestedOpening : (double.tryParse(openingOverride) ?? 0));
    final autoDistTotal = autoDistribution.fold<double>(0, (s, r) => s + r.amount);
    final cashSale = _sumWhere(x.shopEntries, (e) => e['entry_type'] == 'sale', 'cash_sale');
    final withdraw = _sumWhere(x.shopEntries, (e) => e['entry_type'] == 'withdraw', 'withdraw_amount');
    final otherCashIn = _sumWhere(x.txns, (t) => t['type'] == 'cash_in' && t['payment_method'] == 'cash' && (t['source'] == null || '${t['source']}'.isEmpty), 'amount');
    final employeeReceived = _sumWhere(x.empEntries, (e) => e['entry_type'] == 'received', 'amount');
    final shopPurchase = _sumWhere(x.shopEntries, (e) => e['entry_type'] == 'purchase', 'purchase_amount');
    final whPurchase = x.whEntries
        .where((e) => e['entry_type'] == 'warehouse_purchase' && (e['payment_status'] == 'cash' || e['payment_status'] == 'partial'))
        .fold<double>(0, (s, e) => s + toNum(e['payment_status'] == 'cash' ? e['amount'] : e['paid_amount']));
    final purchase = shopPurchase + whPurchase;
    final employeePaid = _sumWhere(x.empEntries, (e) => e['entry_type'] == 'given', 'amount');
    final expense = _sumWhere(x.shopEntries, (e) => e['entry_type'] == 'expense', 'expense_amount') +
        _sumWhere(x.txns, (t) => t['type'] == 'cash_out' && (t['source'] == null || '${t['source']}'.isEmpty), 'amount');
    final totalReceived = cashSale + withdraw + otherCashIn + employeeReceived;
    final totalGiven = purchase + expense + employeePaid;
    final distTotal = distribution.fold<double>(0, (s, r) => s + r.amount);
    final totalAvailable = openingCash + totalReceived;
    final expected = (openingCash + withdraw + otherCashIn + employeeReceived) - (distTotal + expense + employeePaid);
    final counted = holders.fold<double>(0, (s, h) => s + h.amount);
    final anyHolder = holders.any((h) => h.amount > 0);
    final diff = counted - expected;
    final tone = diff < -0.01 ? 'shortage' : (diff > 0.01 ? 'extra' : 'matched');
    final toneColor = tone == 'shortage' ? AppColors.danger : (tone == 'extra' ? AppColors.success : AppColors.muted);
    final toneLabel = tone == 'shortage' ? 'Cash Shortage' : (tone == 'extra' ? 'Extra Cash' : 'Closing Matched');
    bool lockWarning = false;
    if (x.existing != null) {
      final closedAt = DateTime.tryParse('${x.existing!['updated_at'] ?? x.existing!['created_at']}');
      if (closedAt != null) {
        lockWarning = [...x.txns, ...x.shopEntries].any((e) => (DateTime.tryParse('${e['created_at']}') ?? DateTime(2000)).isAfter(closedAt));
      }
    }

    Future<void> save() async {
      if (counted <= 0 && !anyHolder) return toast('Enter the actual cash in hand', error: true);
      setState(() => saving = true);
      try {
        final payload = {
          'closing_date': date,
          'opening_cash': openingCash,
          'cash_sale': cashSale + otherCashIn + employeeReceived,
          'withdraw': withdraw,
          'purchase': purchase,
          'expense': expense + employeePaid,
          'expected_cash': expected,
          'counted_cash': counted,
          'difference': diff,
          'status': tone,
          'notes': notes.text.isEmpty ? null : notes.text,
          'holders': [for (final h in holders.where((h) => h.amount > 0 || h.name.trim().isNotEmpty)) {'name': h.name.isEmpty ? 'Cash' : h.name, 'amount': h.amount}],
          'distribution': [for (final r in distribution.where((r) => r.amount > 0)) {'name': r.name, 'amount': r.amount}],
          'distribution_total': distTotal,
          'created_by': AppSession.instance.user!.id,
        };
        final wasNew = x.existing == null;
        if (!wasNew) {
          await db.from('daily_closings').update(payload).eq('id', x.existing!['id']);
        } else {
          await db.from('daily_closings').insert(payload);
        }
        toast(wasNew ? 'Closing saved' : 'Closing updated');
        await _load();
      } catch (e) {
        toastError(e);
      }
      if (mounted) setState(() => saving = false);
    }

    Widget stat(String l, double v) => Expanded(child: Panel(
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(l).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, letterSpacing: .4, fontWeight: FontWeight.w600, color: AppColors.muted)),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Money(v, size: 14, decimals: true)),
          ]),
        ));

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(key: ValueKey(formKey), padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 160,
            child: DateField(label: '', value: date, onChanged: (v) async {
              date = v;
              await _load();
            }),
          ),
        ),
        if (x.existing != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('Closing already saved for this date. Editing will update it.'), style: const TextStyle(color: AppColors.warning, fontSize: 12)),
          ),
        if (lockWarning)
          Text(tr('New entries were added after this closing was saved. Re-check and save again.'), style: const TextStyle(color: AppColors.danger, fontSize: 12)),
        const SizedBox(height: 8),
        SectionCard(
          title: '01 · Opening Cash',
          trailing: openingLocked
              ? TextButton.icon(
                  onPressed: () async {
                    if (await confirm(context, 'Edit opening cash?', message: 'Opening cash is taken automatically from the previous closing. Change it only if you are sure.', ok: 'Continue Editing')) {
                      setState(() => openingLocked = false);
                    }
                  },
                  icon: const Icon(Icons.edit, size: 16),
                  label: Text(tr('Edit')),
                )
              : TextButton(onPressed: () => setState(() => openingLocked = true), child: Text(tr('Use auto'))),
          child: openingLocked
              ? Text(sar(openingCash), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))
              : TextFormField(
                  initialValue: openingOverride,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(prefixText: 'SAR  ', helperText: '${tr('Suggested')}: ${sar(suggestedOpening)}'),
                  onChanged: (v) => setState(() => openingOverride = v),
                ),
        ),
        const SizedBox(height: 8),
        const Eyebrow('Today Cash Received', number: '02'),
        _bigTotal('Total Received', totalReceived, const Color(0xFF059669)),
        Row(children: [stat('Cash Sale', cashSale), stat('Withdraw', withdraw), stat('Other In', otherCashIn + employeeReceived)]),
        const Eyebrow('Today Cash Given', number: '03'),
        _bigTotal('Total Given', totalGiven, const Color(0xFFBE123C)),
        Row(children: [stat('Purchase', purchase), stat('Expense', expense), stat('Employee', employeePaid)]),
        const SizedBox(height: 8),
        SectionCard(
          title: '04 · Tomorrow Purchase Distribution',
          trailing: distLocked
              ? TextButton.icon(
                  onPressed: () async {
                    if (await confirm(context, 'Edit distribution?', message: 'Distribution is filled automatically from tomorrow\'s purchase entries.', ok: 'Continue Editing')) {
                      setState(() => distLocked = false);
                    }
                  },
                  icon: const Icon(Icons.edit, size: 16),
                  label: Text(tr('Edit')),
                )
              : TextButton(onPressed: () => setState(() { distLocked = true; distribution = autoDistribution; formKey++; }), child: Text(tr('Reset to auto'))),
          child: Column(children: [
            for (var i = 0; i < distribution.length; i++)
              Row(children: [
                Expanded(child: Text(distribution[i].name)),
                SizedBox(
                  width: 120,
                  child: distLocked
                      ? Text(sar(distribution[i].amount), textAlign: TextAlign.end)
                      : TextFormField(
                          initialValue: distribution[i].amount == 0 ? '' : distribution[i].amount.toStringAsFixed(0),
                          textAlign: TextAlign.end,
                          keyboardType: TextInputType.number,
                          onChanged: (v) => setState(() => distribution[i] = (name: distribution[i].name, amount: double.tryParse(v) ?? 0)),
                        ),
                ),
              ]),
            const Divider(),
            KV('Total', sar(distTotal), bold: true),
            if ((distTotal - autoDistTotal).abs() > 0.01)
              Text('${tr('Manual Override')}: ${distTotal - autoDistTotal >= 0 ? '+' : ''}${num2(distTotal - autoDistTotal)} SAR', style: const TextStyle(fontSize: 11, color: AppColors.warning)),
            KV('Total Available', sar(totalAvailable)),
          ]),
        ),
        const SizedBox(height: 8),
        SectionCard(
          title: '05 · Expected Cash In Hand',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(sar(expected), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: expected < 0 ? AppColors.danger : null)),
            Text(tr('(Opening + Withdraw + Other Income + Employee Received) − (Tomorrow Distribution + Expense + Employee Given)'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
          ]),
        ),
        const SizedBox(height: 8),
        SectionCard(
          title: '06 · Actual Cash In Hand',
          child: Column(children: [
            for (var i = 0; i < holders.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Expanded(child: TextFormField(initialValue: holders[i].name, decoration: InputDecoration(hintText: tr('Label (e.g. Main Drawer)')), onChanged: (v) => holders[i].name = v)),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 120,
                    child: TextFormField(
                      key: Key('holder-$i'),
                      initialValue: holders[i].amount == 0 ? '' : '${holders[i].amount}',
                      textAlign: TextAlign.end,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (v) => setState(() => holders[i].amount = double.tryParse(v) ?? 0),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: holders.length > 1 ? () => setState(() { holders.removeAt(i); formKey++; }) : null),
                ]),
              ),
            OutlinedButton.icon(onPressed: () => setState(() => holders.add(_Holder('', 0))), icon: const Icon(Icons.add), label: Text(tr('Add field'))),
            KV('Total', sar(counted), bold: true),
          ]),
        ),
        const SizedBox(height: 8),
        Card(
          color: toneColor.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('07 · Difference').toUpperCase(), style: TextStyle(fontSize: 11, color: AppColors.muted)),
              Pill(toneLabel, color: toneColor),
              Text('${diff > 0 ? '+' : ''}${sar(diff)}', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: toneColor)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        ClosingAssistant(
          key: ValueKey(date),
          analyze: () => analyzeClosing(
            expected: expected, counted: counted, diff: diff, withdraw: withdraw, expense: expense, distributionTotal: distTotal,
            shopEntries: x.shopEntries, whEntries: x.whEntries, empEntries: x.empEntries, tomorrowPurchases: x.tomorrowPurchases,
          ),
        ),
        const SizedBox(height: 8),
        TextField(controller: notes, decoration: InputDecoration(labelText: tr('Closing notes (optional)')), minLines: 1, maxLines: 3),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              key: const Key('closing-save'),
              onPressed: saving ? null : save,
              icon: const Icon(Icons.lock_outline),
              label: Text(tr(saving ? 'Saving…' : (x.existing != null ? 'Update Closing' : 'Confirm Closing'))),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => shareCardImage(
              context,
              ShareCardData(
                subtitle: 'Daily Closing',
                amount: sar(diff),
                amountLabel: toneLabel,
                date: fmtDate(date),
                badge: 'Daily Closing',
                rows: [
                  ShareRow('Opening Cash', sar(openingCash)),
                  ShareRow('Cash Sale', sar(cashSale)),
                  ShareRow('Withdraw', sar(withdraw)),
                  if (employeeReceived != 0) ShareRow('Employee Received', sar(employeeReceived)),
                  if (otherCashIn != 0) ShareRow('Other Cash In', sar(otherCashIn)),
                  ShareRow('— Total Received', sar(totalReceived)),
                  ShareRow('Purchase', '− ${sar(purchase)}'),
                  ShareRow('Expense', '− ${sar(expense)}'),
                  if (employeePaid != 0) ShareRow('Employee Payment', '− ${sar(employeePaid)}'),
                  ShareRow('— Total Given', '− ${sar(totalGiven)}'),
                  for (final r in distribution.where((r) => r.amount > 0)) ShareRow('Distrib · ${r.name}', '− ${sar(r.amount)}'),
                  if (distTotal > 0) ShareRow('— Tomorrow Distribution', '− ${sar(distTotal)}'),
                  ShareRow('Expected Cash', sar(expected)),
                  ShareRow('Actual Cash', sar(counted)),
                ],
                notes: notes.text,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        SectionCard(
          title: '08 · Closing History',
          child: Column(children: [
            if (x.closings.isEmpty) Text(tr('No closings yet.')),
            for (final c in x.closings)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${c['closing_date']}'),
                subtitle: Text('${tr('Expected')} ${num2(c['expected_cash'])} · ${tr('Actual')} ${num2(c['counted_cash'])}'),
                trailing: Text('${tr('Diff')} ${num2(c['difference'])}', style: TextStyle(color: toNum(c['difference']) < -0.01 ? AppColors.danger : (toNum(c['difference']) > 0.01 ? AppColors.success : null))),
                onTap: () => _detail(c),
              ),
          ]),
        ),
        const SizedBox(height: 40),
      ]),
    );
  }

  void _detail(Map<String, dynamic> c) => showSheet(
        context,
        (s) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('${tr('Closing')} — ${c['closing_date']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          KV('Opening Cash', sar(c['opening_cash'])),
          KV('Cash Sale + Other', sar(c['cash_sale'])),
          KV('Withdraw', sar(c['withdraw'])),
          KV('Purchase', sar(-toNum(c['purchase']))),
          KV('Expense + Employee', sar(-toNum(c['expense']))),
          if (toNum(c['distribution_total']) != 0) KV('Tomorrow Distribution', sar(-toNum(c['distribution_total']))),
          const Divider(),
          KV('Expected', sar(c['expected_cash']), bold: true),
          KV('Actual', sar(c['counted_cash']), bold: true),
          KV('Difference', sar(c['difference']), bold: true),
          if ('${c['notes'] ?? ''}'.isNotEmpty) KV('Notes', '${c['notes']}'),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () => showEditHistory(context, 'daily_closings', '${c['id']}'), icon: const Icon(Icons.history), label: Text(tr('View Edit History'))),
          if (a.isAdmin)
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(s);
                    date = '${c['closing_date']}';
                    toast('${tr('Edit mode')}: ${c['closing_date']}');
                    _load();
                  },
                  icon: const Icon(Icons.edit),
                  label: Text(tr('Edit Closing')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                  onPressed: () async {
                    if (!await confirm(s, 'Delete this closing?', danger: true, ok: 'Delete')) return;
                    try {
                      await db.from('daily_closings').update({'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': AppSession.instance.user!.id}).eq('id', c['id']);
                      toast('Closing deleted');
                      if (s.mounted) Navigator.pop(s);
                      await _load();
                    } catch (e) {
                      toastError(e);
                    }
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('Delete')),
                ),
              ),
            ]),
        ]),
      );
}
