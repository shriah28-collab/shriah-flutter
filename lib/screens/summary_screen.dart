// Port of src/routes/_app/summary.tsx (Home).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'shell.dart';

class _HomeData {
  final double companyOpening, totalShopCash, wholesaleValue, employeeOutstanding, companyBalance, companyOpeningMonth;
  final WholesaleFinancials wh;
  final List<({String id, String name, double position})> shops;
  final List<Map<String, dynamic>> snapshots;
  _HomeData(this.companyOpening, this.totalShopCash, this.wholesaleValue, this.employeeOutstanding, this.companyBalance,
      this.companyOpeningMonth, this.wh, this.shops, this.snapshots);
  double get totalInvest => companyOpening + totalShopCash + companyBalance;
  double get cashInApp => totalInvest - wholesaleValue - employeeOutstanding;
}

Future<_HomeData> _load() async {
  final range = WorkingDate.instance.monthRange;
  final monthKey = '${range.from.substring(0, 7)}-01';
  final r = await Future.wait<dynamic>([
    fetchCompanyOpening(),
    db.from('shops').select().eq('is_deleted', false),
    fetchAllShopEntries(),
    fetchWholesaleFinancials(),
    fetchEmployeeBalances(),
    db.from('company_transactions').select('txn_type, amount').eq('is_deleted', false).gte('txn_date', range.from).lte('txn_date', range.to),
    db.from('company_opening_balances').select('amount').eq('month', monthKey).maybeSingle(),
    db.from('cash_in_hand_snapshots').select().order('snapshot_date', ascending: false).order('created_at', ascending: false).limit(60),
  ]);
  final shops = sortShops(rows(r[1]));
  final pos = computeShopPositions(shops, r[2] as List<Map<String, dynamic>>, from: range.from, to: range.to);
  double income = 0, expense = 0;
  for (final t in rows(r[5])) {
    if (t['txn_type'] == 'income') income += toNum(t['amount']);
    if (t['txn_type'] == 'expense') expense += toNum(t['amount']);
  }
  final openMonth = toNum((r[6] as Map?)?['amount']).toDouble();
  final wh = r[3] as WholesaleFinancials;
  return _HomeData(
    r[0] as double,
    pos.total,
    wh.warehouseValue,
    sumEmployeeOutstanding(r[4] as List<Map<String, dynamic>>),
    openMonth + income - expense,
    openMonth,
    wh,
    [for (final s in shops) (id: '${s['id']}', name: '${s['name']}', position: pos.byId['${s['id']}'] ?? 0)],
    rows(r[7]),
  );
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

class _SummaryView extends StatefulWidget {
  final _HomeData d;
  final Future<void> Function() reload;
  const _SummaryView(this.d, this.reload);
  @override
  State<_SummaryView> createState() => _SummaryViewState();
}

class _SummaryViewState extends State<_SummaryView> {
  static const _lsKey = 'summary_cash_holders_v1';
  List<_Holder> holders = [_Holder('', 0)];
  bool saving = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final raw = p.getString(_lsKey);
      if (raw == null) return;
      try {
        final l = (jsonDecode(raw) as List).map((e) => _Holder('${e['name'] ?? ''}', toNum(e['amount']).toDouble())).toList();
        if (l.isNotEmpty && mounted) setState(() => holders = l);
      } catch (_) {}
    });
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_lsKey, jsonEncode([for (final h in holders) {'name': h.name, 'amount': h.amount}]));
  }

  double get cashInHand => holders.fold(0, (s, h) => s + h.amount);

  Future<void> _saveSnapshot() async {
    final d = widget.d;
    final diff = cashInHand - d.cashInApp;
    setState(() => saving = true);
    try {
      await db.from('cash_in_hand_snapshots').insert({
        'snapshot_date': WorkingDate.instance.date,
        'cash_in_hand': double.parse(cashInHand.toStringAsFixed(2)),
        'cash_in_app': double.parse(d.cashInApp.toStringAsFixed(2)),
        'difference': double.parse(diff.toStringAsFixed(2)),
        'holders': [for (final h in holders.where((h) => h.name.isNotEmpty || h.amount != 0)) {'name': h.name, 'amount': h.amount}],
        'created_by': AppSession.instance.user!.id,
      });
      toast('${tr('Saved snapshot for')} ${WorkingDate.instance.date}');
      await widget.reload();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => saving = false);
  }

  Future<void> _deleteSnapshot(String id) async {
    try {
      await db.from('cash_in_hand_snapshots').delete().eq('id', id);
      toast('Snapshot deleted');
      await widget.reload();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final a = AppSession.instance.access!;
    final diff = cashInHand - d.cashInApp;
    final tone = diff < -0.01 ? 'short' : (diff > 0.01 ? 'extra' : 'perfect');
    final toneColor = tone == 'short' ? AppColors.danger : (tone == 'extra' ? AppColors.warning : AppColors.success);
    final toneLabel = tone == 'short' ? 'Cash Shortage' : (tone == 'extra' ? 'Extra Cash Found' : 'Perfect Match');

    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
        color: const Color(0xFFF0FDFA),
        child: ListTile(
          leading: const Icon(Icons.account_balance_wallet, color: AppColors.primary),
          title: Text(tr('Total Cash In App').toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1, color: AppColors.primary)),
          subtitle: Text(sar(d.cashInApp, decimals: false), key: const Key('cash-in-app'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.foreground)),
          trailing: IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: () => _info('Total Cash In App',
                'Total Invest:        ${num2(d.totalInvest)}\n− Wholesale Value:   ${num2(d.wholesaleValue)}\n− Employee Outstand: ${num2(d.employeeOutstanding)}\n──────────\n= Cash In App:       ${num2(d.cashInApp)}'),
          ),
        ),
      ),
      if (a.hasPage('ai-insights')) ...[
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.auto_awesome, color: AppColors.primary),
            title: Text(tr('Ask ShRiAh AI')),
            subtitle: Text(tr('Get insights on demand')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => goRoute(context, 'ai-insights'),
          ),
        ),
      ],
      const SizedBox(height: 12),
      SectionCard(
        title: '01 · Company Foundation',
        child: Column(children: [
          _row('Company Opening Balance', d.companyOpening,
              trailing: a.isSuperAdmin
                  ? IconButton(icon: const Icon(Icons.edit, size: 16), onPressed: () => _editOpening(d.companyOpening))
                  : null),
          const Divider(),
          _row('Total Shop Cash Position', d.totalShopCash, onTap: _shopsDrill),
          const Divider(),
          _row('Total Invest', d.totalInvest, bold: true,
              onTap: () => _info('Total Invest', '${num2(d.companyOpening)} + ${num2(d.totalShopCash)} + ${num2(d.companyBalance)} = ${num2(d.totalInvest)}')),
        ]),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: '02 · Wholesale & Employee',
        child: Column(children: [
          StatTile('Wholesale Current Value', d.wholesaleValue, icon: Icons.inventory_2_outlined, onTap: _whDrill),
          const SizedBox(height: 8),
          StatTile('Employee Outstanding', d.employeeOutstanding, icon: Icons.paid_outlined),
          const SizedBox(height: 8),
          StatTile('Current Company Balance', d.companyBalance, icon: Icons.apartment,
              onTap: () => _info('Current Company Balance', 'Opening ${num2(d.companyOpeningMonth)} + Income − Expense = ${num2(d.companyBalance)}')),
        ]),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: '04 · Cash In Hand',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Real-world cash holders'), style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(tr('Add every person or location that physically holds cash.'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 8),
          for (var i = 0; i < holders.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('h-name-$i-${holders.length}'),
                    initialValue: holders[i].name,
                    decoration: InputDecoration(hintText: '${tr('Holder')} ${i + 1}'),
                    onChanged: (v) {
                      holders[i].name = v;
                      _persist();
                    },
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 120,
                  child: TextFormField(
                    key: ValueKey('h-amt-$i-${holders.length}'),
                    initialValue: holders[i].amount == 0 ? '' : num2(holders[i].amount).replaceAll(',', ''),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.end,
                    decoration: const InputDecoration(hintText: '0'),
                    onChanged: (v) {
                      setState(() => holders[i].amount = double.tryParse(v) ?? 0);
                      _persist();
                    },
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: holders.length <= 1
                      ? null
                      : () {
                          setState(() => holders.removeAt(i));
                          _persist();
                        },
                ),
              ]),
            ),
          OutlinedButton.icon(
            onPressed: () => setState(() => holders.add(_Holder('', 0))),
            icon: const Icon(Icons.add),
            label: Text(tr('Add Holder')),
          ),
          const SizedBox(height: 8),
          KV('Total Cash In Hand', sar(cashInHand), bold: true),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: saving ? null : _saveSnapshot,
            icon: const Icon(Icons.save_outlined),
            label: Text(saving ? tr('Saving...') : '${tr('Save Today')} (${WorkingDate.instance.date})'),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: '04b · Cash In Hand History',
        child: d.snapshots.isEmpty
            ? Text(tr('No saved snapshots yet. Save your first daily cash count above.'), style: const TextStyle(color: AppColors.muted, fontSize: 12))
            : Column(children: [
                for (final s in d.snapshots)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Row(children: [
                      Text('${s['snapshot_date']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      () {
                        final df = toNum(s['difference']);
                        if (df < -0.01) return Pill('${tr('Shortage')} ${num2(df)}', color: AppColors.danger);
                        if (df > 0.01) return Pill('${tr('Extra')} +${num2(df)}', color: AppColors.warning);
                        return const Pill('Matched', color: AppColors.success);
                      }(),
                    ]),
                    subtitle: Text('${tr('Hand')} ${num2(s['cash_in_hand'])} · ${tr('App')} ${num2(s['cash_in_app'])}'),
                    trailing: IconButton(icon: const Icon(Icons.delete_outline, size: 18), onPressed: () => _deleteSnapshot('${s['id']}')),
                  ),
              ]),
      ),
      const SizedBox(height: 12),
      Card(
        color: toneColor.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('05 · Verification').toUpperCase(), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            const SizedBox(height: 6),
            Pill(toneLabel, color: toneColor),
            const SizedBox(height: 4),
            Text(tr('Cash In Hand − Cash In App'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Text(sar(diff.abs()), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: toneColor)),
          ]),
        ),
      ),
      const SizedBox(height: 24),
    ]);
  }

  Widget _row(String label, double v, {bool bold = false, VoidCallback? onTap, Widget? trailing}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Expanded(child: Text(tr(label), style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.normal))),
            if (trailing != null) trailing,
            Text(sar(v), style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: v < 0 ? AppColors.danger : null)),
            if (onTap != null) const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
          ]),
        ),
      );

  void _info(String title, String formula) => showDialog(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr(title)),
          content: Text(formula, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Close')))],
        ),
      );

  void _shopsDrill() => showSheet(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text(tr('Shop Cash Position Breakdown'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (widget.d.shops.isEmpty) Text(tr('No shops yet.')),
          for (final s in widget.d.shops) KV(s.name, sar(s.position)),
          const Divider(),
          KV('Total', sar(widget.d.totalShopCash), bold: true),
        ]),
      );

  void _whDrill() => showSheet(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text(tr('Warehouse Current Value'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          KV('Current Stock', sar(widget.d.wh.currentStock)),
          KV('Receivable', sar(widget.d.wh.receivable)),
          const Divider(),
          KV('Current Value', sar(widget.d.wholesaleValue), bold: true),
        ]),
      );

  Future<void> _editOpening(double current) async {
    Map? status;
    try {
      status = await db.rpc('company_opening_status') as Map?;
    } catch (_) {
      toast('Only Super Admin can edit this.', error: true);
      return;
    }
    if (!mounted) return;
    final pinSet = status?['pin_set'] == true;
    final amount = TextEditingController(text: current.toStringAsFixed(0));
    final note = TextEditingController();
    final pin = TextEditingController();
    final newPin = TextEditingController();
    final newPin2 = TextEditingController();
    var mode = pinSet ? 'edit' : 'pin';
    await showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('Company Opening Balance')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: mode == 'pin'
                ? [
                    Text(tr(pinSet ? 'Change the edit password.' : 'First, set a hard edit password (min 8 characters, letters + numbers). You will need it every time you edit.'),
                        style: const TextStyle(fontSize: 12)),
                    if (pinSet) TextField(controller: pin, obscureText: true, decoration: InputDecoration(hintText: tr('Current password'))),
                    TextField(controller: newPin, obscureText: true, decoration: InputDecoration(hintText: tr('New password'))),
                    TextField(controller: newPin2, obscureText: true, decoration: InputDecoration(hintText: tr('Confirm new password'))),
                  ]
                : [
                    Text('${tr('Current')}: ${num2(current)} SAR'),
                    TextField(controller: amount, keyboardType: TextInputType.number, decoration: InputDecoration(hintText: tr('New amount (SAR)'))),
                    TextField(controller: note, decoration: InputDecoration(hintText: tr('Reason / note (optional)'))),
                    TextField(controller: pin, obscureText: true, decoration: InputDecoration(hintText: tr('Edit password'))),
                    TextButton(onPressed: () => set(() => mode = 'pin'), child: Text(tr('Change edit password'))),
                  ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
            FilledButton(
              onPressed: () async {
                try {
                  if (mode == 'pin') {
                    if (newPin.text != newPin2.text) {
                      toast('Passwords do not match', error: true);
                      return;
                    }
                    await db.rpc('set_company_opening_pin', params: {'new_pin': newPin.text, 'old_pin': pinSet ? pin.text : null});
                    toast('Edit password saved');
                    set(() => mode = 'edit');
                  } else {
                    final n = double.tryParse(amount.text);
                    if (n == null || n < 0) {
                      toast('Enter a valid amount', error: true);
                      return;
                    }
                    await db.rpc('update_company_opening', params: {'new_amount': n, 'pin': pin.text, 'note': note.text});
                    toast('Company Opening Balance updated');
                    if (c.mounted) Navigator.pop(c);
                    await widget.reload();
                  }
                } catch (e) {
                  toastError(e);
                }
              },
              child: Text(tr(mode == 'pin' ? 'Save password' : 'Update balance')),
            ),
          ],
        ),
      ),
    );
  }
}
