// Port of src/routes/_app/payroll.tsx
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'manual_payslips_screen.dart';
import 'monthly_screens.dart' show monthLabelIso;
import 'payslip_pdf.dart';

double _num(String v) {
  final n = double.tryParse(v) ?? 0;
  return n > 0 ? n : 0;
}

double _r2(num n) => (n * 100).round() / 100;

String defaultPayrollMonth() {
  final t = riyadhToday();
  final first = DateTime.parse('${t.substring(0, 8)}01');
  return int.parse(t.substring(8, 10)) <= 10 ? ymd(DateTime(first.year, first.month - 1, 1)) : ymd(first);
}

class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key});
  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String month = defaultPayrollMonth();
  bool busy = false;

  void _reload() => _k.currentState?.reload();

  Future<void> _rpc(String fn, Map<String, dynamic> args, String Function(dynamic) ok) async {
    setState(() => busy = true);
    try {
      final r = await db.rpc(fn, params: args);
      toast(ok(r));
      _reload();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _generate() async {
    setState(() => busy = true);
    try {
      final n = toNum(await db.rpc('payroll_generate', params: {'_month': month}));
      if (n > 0) {
        toast('${n.toInt()} payslips created');
      } else {
        final emps = rows(await db.from('employees').select('name,monthly_salary,status').eq('is_deleted', false));
        final none = emps.where((e) => (e['status'] ?? 'active') == 'active' && !(toNum(e['monthly_salary']) > 0)).map((e) => e['name']).toList();
        toast(none.isNotEmpty ? 'Monthly salary is 0 for: ${none.join(', ')}. Set it in Employees → Edit Employee, then try again.' : 'Nothing new to create', error: none.isNotEmpty);
      }
      _reload();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  List<Map<String, dynamic>> _shops = [];

  Future<void> _pdf(List<Map<String, dynamic>> slips) async {
    toast('Making PDF…');
    try {
      await sharePayslips(await withAdvanceDue(slips), _shops, 'payslips-${month.substring(0, 7)}.pdf');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _xlsx(List<Map<String, dynamic>> slips) async {
    try {
      await shareExcel('payroll-${month.substring(0, 7)}.xlsx', {
        'Payroll': [
          ['Shop', 'Employee', 'Iqama', 'Basic', 'Absent days', 'Absence deduction', 'OT hours', 'OT amount', 'Bonus', 'Advance', 'Penalty', 'Net', 'Status'],
          for (final s in slips)
            [s['shop_name'], s['employee_name'], s['iqama'], toNum(s['basic']), toNum(s['absent_days']), toNum(s['absence_deduction']), toNum(s['overtime_hours']), toNum(s['overtime_amount']),
              toNum(s['bonus']), toNum(s['advance_deduction']), toNum(s['penalty']), toNum(s['net']), s['status']],
        ],
      });
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Only admin can see payroll.');
    return AsyncBody<List<Map<String, dynamic>>>(
      key: ValueKey(month),
      load: () async {
        final r = await Future.wait<dynamic>([
          db.from('payslips').select().eq('month', month).order('shop_name').order('employee_name'),
          db.from('shops').select('id,name').eq('is_deleted', false).order('name'),
        ]);
        _shops = rows(r[1]);
        return rows(r[0]);
      },
      builder: (context, slips, reload) {
        final groups = <String, List<Map<String, dynamic>>>{};
        for (final s in slips) {
          groups.putIfAbsent('${s['shop_name'] ?? 'No shop'}', () => []).add(s);
        }
        final total = slips.fold<num>(0, (a, s) => a + toNum(s['net']));
        final pending = slips.where((s) => s['status'] == 'pending').toList();
        return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              height: 38,
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                InkWell(onTap: () { final d = DateTime.parse(month); setState(() => month = ymd(DateTime(d.year, d.month - 1, 1))); }, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Lucide.chevronLeft, size: 16))),
                Text(monthLabelIso(month), style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
                InkWell(onTap: () { final d = DateTime.parse(month); setState(() => month = ymd(DateTime(d.year, d.month + 1, 1))); }, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Lucide.chevronRight, size: 16))),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .15), borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('TOTAL TO PAY'), style: TextStyle(fontSize: 10.5, letterSpacing: .4, color: AppColors.foreground)),
                  Text('${slips.length} ${tr('employees')} · ${pending.length} ${tr('pending')}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                ]),
              ),
              Money(total, size: 20, decimals: false),
            ]),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('pay-manual'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ManualPayslipsScreen(shops: _shops, month: month))),
              icon: const Icon(Lucide.printer, size: 16),
              label: Text(tr('Manual pay slips (type yourself)')),
            ),
          ),
          const SizedBox(height: 6),
          if (slips.isEmpty) ...[
            EmptyState('${tr('No payslips for')} ${monthLabelIso(month)}'),
            GradientButton(tr('Create payslips'), key: const Key('pay-gen'), icon: Lucide.plus, onPressed: busy ? null : _generate),
          ] else ...[
            for (final g in groups.entries)
              Panel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  Container(
                    color: AppColors.soft,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(g.key, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${g.value.length} ${tr('employees')}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Money(g.value.fold<num>(0, (a, s) => a + toNum(s['net'])), size: 14, decimals: false),
                        if (g.value.any((s) => s['status'] == 'pending'))
                          Text('${g.value.where((s) => s['status'] == 'pending').length} ${tr('pending')}', style: const TextStyle(fontSize: 11, color: AppColors.warning)),
                      ]),
                    ]),
                  ),
                  for (final s in g.value)
                    ListTile(
                      dense: true,
                      title: Text('${s['employee_name']}'),
                      subtitle: Text('Basic ${num2(s['basic'])}${toNum(s['overtime_amount']) > 0 ? ' · OT ${num2(s['overtime_amount'])}' : ''}${toNum(s['bonus']) > 0 ? ' · Bonus ${num2(s['bonus'])}' : ''}${toNum(s['absent_days']) > 0 ? ' · Absent ${num2(s['absent_days'])}d' : ''}'),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(num2(s['net']), style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(tr('${s['status']}'), style: TextStyle(fontSize: 11, color: s['status'] == 'paid' ? AppColors.success : AppColors.warning)),
                      ]),
                      onTap: () => _slip(s),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      Expanded(child: OutlinedButton.icon(onPressed: () => _pdf(g.value), icon: const Icon(Lucide.printer, size: 16), label: Text(tr('Slips PDF')))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GradientButton(
                          tr('Mark all paid'),
                          icon: Lucide.check,
                          onPressed: busy || !g.value.any((s) => s['status'] == 'pending')
                              ? null
                              : () async {
                                  final pend = g.value.where((s) => s['status'] == 'pending').toList();
                                  if (!await confirm(context, 'Mark ${pend.length} paid?', message: '${g.key}: ${sar(pend.fold<num>(0, (a, s) => a + toNum(s['net'])))} cash. ${tr('Advances are deducted.')}')) return;
                                  await _rpc('payroll_mark_paid', {'_ids': pend.map((s) => s['id']).toList(), '_method': 'cash'}, (n) => '$n marked paid');
                                },
                        ),
                      ),
                    ]),
                  ),
                ]),
              ),
            Row(children: [
              Expanded(child: TextButton(onPressed: busy ? null : _generate, child: Text(tr('Add missing employees')))),
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: pending.isEmpty
                      ? null
                      : () async {
                          if (!await confirm(context, 'Remove all unpaid payslips?', message: '${monthLabelIso(month)} — ${tr('paid ones stay.')}', danger: true)) return;
                          await _rpc('payroll_delete_month_unpaid', {'_month': month}, (n) => '$n unpaid payslips removed');
                        },
                  child: Text(tr('Remove unpaid')),
                ),
              ),
            ]),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pdf(slips), icon: const Icon(Lucide.printer), label: Text(tr('All slips PDF')))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: () => _xlsx(slips), icon: const Icon(Lucide.download), label: Text(tr('Excel')))),
            ]),
          ],
        ]);
      },
    );
  }

  void _slip(Map<String, dynamic> s) {
    final paid = s['status'] == 'paid';
    String v(String k) => toNum(s[k]) == 0 ? '' : '${s[k]}';
    final c = {
      'absent': TextEditingController(text: v('absent_days')), 'pen': TextEditingController(text: v('penalty')), 'oth': TextEditingController(text: v('overtime_hours')),
      'ota': TextEditingController(text: v('overtime_amount')), 'bonus': TextEditingController(text: v('bonus')), 'adv': TextEditingController(text: v('advance_deduction')),
    };
    final basic = toNum(s['basic']).toDouble();
    showSheet(
      context,
      (ctx) => FutureBuilder<dynamic>(
        future: s['employee_id'] == null ? Future.value(null) : db.rpc('employee_advance_balance', params: {'_ids': [s['employee_id']]}),
        builder: (ctx, bal) => StatefulBuilder(builder: (ctx, set) {
          final absence = _r2(basic / 30 * _num(c['absent']!.text));
          final net = _r2(basic + _num(c['ota']!.text) + _num(c['bonus']!.text) - absence - _num(c['adv']!.text) - _num(c['pen']!.text));
          final b = bal.data is List && (bal.data as List).isNotEmpty ? toNum((bal.data as List).first['balance']).toDouble() : null;
          Widget f(String k, String label) => Expanded(
                child: Labeled(tr(label), child: TextField(controller: c[k], enabled: !paid, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(), onChanged: (_) => set(() {}))),
              );
          return Padding(
            padding: EdgeInsets.fromLTRB(14, 14, 14, MediaQuery.of(ctx).viewInsets.bottom + 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${s['employee_name']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              Text('${s['shop_name'] ?? ''} · ${monthLabelIso('${s['month']}')} · Basic ${num2(basic)}', style: TextStyle(color: AppColors.muted, fontSize: 12)),
              Row(children: [f('absent', 'Absent days'), const SizedBox(width: 8), f('pen', 'Penalty')]),
              Text('− ${num2(absence)}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              Row(children: [f('oth', 'Overtime hours'), const SizedBox(width: 8), f('ota', 'Overtime amount')]),
              Row(children: [f('bonus', 'Bonus'), const SizedBox(width: 8), f('adv', 'Advance deduction')]),
              if (b != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('${tr('Advance owed')}: ${num2(paid ? b + _num(c['adv']!.text) : b)} · ${tr('deducting')} ${num2(_num(c['adv']!.text))} · ${tr('left')} ${num2((_r2((paid ? b + _num(c['adv']!.text) : b) - _num(c['adv']!.text))).clamp(0, double.infinity))}', style: const TextStyle(fontSize: 12)),
                ),
              KV('Net pay', sar(net), bold: true),
              const SizedBox(height: 8),
              if (paid)
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _rpc('payroll_undo_paid', {'_id': s['id']}, (_) => 'Payment undone');
                  },
                  icon: const Icon(Lucide.undo2),
                  label: Text(tr('Undo paid')),
                )
              else ...[
                FilledButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _rpc('payroll_update', {
                      '_id': s['id'], '_absent': _num(c['absent']!.text), '_ot_hours': _num(c['oth']!.text), '_ot_amount': _num(c['ota']!.text),
                      '_bonus': _num(c['bonus']!.text), '_advance': _num(c['adv']!.text), '_penalty': _num(c['pen']!.text), '_notes': null,
                    }, (_) => 'Saved');
                  },
                  child: Text(tr('Save')),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _rpc('payroll_mark_paid', {'_ids': [s['id']], '_method': 'cash'}, (n) => '$n marked paid');
                  },
                  icon: const Icon(Lucide.check),
                  label: Text(tr('Mark paid (saved values)')),
                ),
              ],
            ]),
          );
        }),
      ),
    );
  }
}
