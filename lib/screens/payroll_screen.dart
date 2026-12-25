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
import '../core/num_input.dart';
import '../logic/payroll.dart';

double _num(String v) {
  final n = parseNum(v) ?? 0;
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
        toast(none.isNotEmpty ? 'Monthly salary is 0 for: ${none.join(', ')}. Set it in Employees → Edit Employee, then try again.' : 'Nothing new to create',
            error: none.isNotEmpty);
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
            [
              s['shop_name'],
              s['employee_name'],
              s['iqama'],
              toNum(s['basic']),
              toNum(s['absent_days']),
              toNum(s['absence_deduction']),
              toNum(s['overtime_hours']),
              toNum(s['overtime_amount']),
              toNum(s['bonus']),
              toNum(s['advance_deduction']),
              toNum(s['penalty']),
              toNum(s['net']),
              s['status']
            ],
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
        final total = cashToPay(slips);
        final pending = slips.where((s) => s['status'] == 'pending').toList();
        return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          Row(children: [
            Expanded(
              child: UiPrefs.instance.aurora
                  ? const SizedBox.shrink()
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Payroll'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.4)),
                      Text('${tr('Pay date')} ${payDateLabel(month)}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                    ]),
            ),
            Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.border)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      final d = DateTime.parse(month);
                      setState(() => month = ymd(DateTime(d.year, d.month - 1, 1)));
                    },
                    child: const Padding(padding: EdgeInsets.all(9), child: Icon(Lucide.chevronLeft, size: 16))),
                SizedBox(
                    width: 104,
                    child: Text(monthLabelIso(month),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      final d = DateTime.parse(month);
                      setState(() => month = ymd(DateTime(d.year, d.month + 1, 1)));
                    },
                    child: const Padding(padding: EdgeInsets.all(9), child: Icon(Lucide.chevronRight, size: 16))),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .15), borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('TOTAL TO PAY'), style: TextStyle(fontSize: 12, letterSpacing: .4, color: AppColors.foreground)),
                  Text('${slips.length} ${tr('employees')} · ${pending.length} ${tr('pending')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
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
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Column(children: [
                Icon(Lucide.users, size: 30, color: AppColors.muted),
                const SizedBox(height: 8),
                Text('${tr('No payslips for')} ${monthLabelIso(month)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(tr("Created from each active employee's monthly salary."),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 14),
                FilledButton(key: const Key('pay-gen'), onPressed: busy ? null : _generate, child: Text(tr('Create payslips'))),
              ]),
            ),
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
                          Text('${g.value.length} ${tr('employees')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Money(cashToPay(g.value), size: 14, decimals: false),
                        g.value.any((s) => s['status'] == 'pending')
                            ? Text('${g.value.where((s) => s['status'] == 'pending').length} ${tr('pending')}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.warning))
                            : Text(tr('All paid'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.success)),
                      ]),
                    ]),
                  ),
                  for (final s in g.value)
                    InkWell(
                      onTap: () => _slip(s),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 56),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
                        child: Row(children: [
                          Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${s['employee_name']}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              Text(
                                [
                                  '${tr('Salary')} ${num2(s['basic'])}',
                                  if (toNum(s['overtime_amount']) > 0) '${tr('Overtime')} ${num2(s['overtime_amount'])}',
                                  if (toNum(s['bonus']) > 0) '${tr('Bonus')} ${num2(s['bonus'])}',
                                  if (toNum(s['absent_days']) > 0) '${tr('Absent days')} ${toNum(s['absent_days'])}',
                                  if (toNum(s['advance_deduction']) > 0) '${tr('Advance')} −${num2(s['advance_deduction'])}',
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: AppColors.muted),
                              ),
                            ]),
                          ),
                          const SizedBox(width: 10),
                          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(num2(s['net']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                            Text(tr(s['status'] == 'paid' ? 'Paid' : 'Pending'),
                                style:
                                    TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: s['status'] == 'paid' ? AppColors.success : AppColors.warning)),
                          ]),
                        ]),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      Expanded(
                          child: OutlinedButton.icon(onPressed: () => _pdf(g.value), icon: const Icon(Lucide.printer, size: 16), label: Text(tr('Slips PDF')))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GradientButton(
                          tr('Mark all paid'),
                          icon: Lucide.check,
                          onPressed: busy || !g.value.any((s) => s['status'] == 'pending')
                              ? null
                              : () async {
                                  final pend = g.value.where((s) => s['status'] == 'pending').toList();
                                  if (!await confirm(context, 'Mark ${pend.length} paid?',
                                      message: '${g.key}: ${sar(cashToPay(pend))} ${tr('cash')}. ${tr('Advances are deducted.')}')) {
                                    return;
                                  }
                                  await _rpc('payroll_mark_paid', {'_ids': pend.map((s) => s['id']).toList(), '_method': 'cash'}, (n) => '$n marked paid');
                                },
                        ),
                      ),
                    ]),
                  ),
                ]),
              ),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pdf(slips), icon: const Icon(Lucide.printer), label: Text(tr('All slips PDF')))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: () => _xlsx(slips), icon: const Icon(Lucide.download), label: Text(tr('Excel')))),
            ]),
            Row(children: [
              Expanded(child: TextButton(onPressed: busy ? null : _generate, child: Text(tr('Add missing employees')))),
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: pending.isEmpty
                      ? null
                      : () async {
                          if (!await confirm(context, 'Remove all unpaid payslips?',
                              message: '${monthLabelIso(month)} — ${tr('paid ones stay.')}', danger: true)) {
                            return;
                          }
                          await _rpc('payroll_delete_month_unpaid', {'_month': month}, (n) => '$n unpaid payslips removed');
                        },
                  child: Text(tr('Remove unpaid')),
                ),
              ),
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
      'absent': TextEditingController(text: v('absent_days')),
      'pen': TextEditingController(text: v('penalty')),
      'oth': TextEditingController(text: v('overtime_hours')),
      'ota': TextEditingController(text: v('overtime_amount')),
      'bonus': TextEditingController(text: v('bonus')),
      'adv': TextEditingController(text: v('advance_deduction')),
    };
    final basic = toNum(s['basic']).toDouble();
    showSheet(
      context,
      (ctx) => FutureBuilder<dynamic>(
        future: s['employee_id'] == null
            ? Future.value(null)
            : db.rpc('employee_advance_balance', params: {
                '_ids': [s['employee_id']]
              }),
        builder: (ctx, bal) => StatefulBuilder(builder: (ctx, set) {
          final absence = _r2(basic / 30 * _num(c['absent']!.text));
          final net = _r2(basic + _num(c['ota']!.text) + _num(c['bonus']!.text) - absence - _num(c['adv']!.text) - _num(c['pen']!.text));
          final b = bal.data is List && (bal.data as List).isNotEmpty ? toNum((bal.data as List).first['balance']).toDouble() : null;
          final owed = b == null ? 0.0 : (paid ? b + _num(c['adv']!.text) : b);
          final left = _r2(owed - _num(c['adv']!.text)).clamp(0, double.infinity);
          Widget f(String k, String label, [String? hint]) => Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FormLabel(label),
                  TextField(
                      controller: c[k],
                      enabled: !paid,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: numInput,
                      decoration: const InputDecoration(hintText: '0'),
                      onChanged: (_) => set(() {})),
                  if (hint != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(hint, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                ]),
              );
          Widget pair(Widget x, Widget y) => Padding(
              padding: const EdgeInsets.only(top: 12), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [x, const SizedBox(width: 12), y]));
          return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
            SheetTitle('${s['employee_name']}'),
            Text('${s['shop_name'] ?? ''} · ${monthLabelIso('${s['month']}')} · Basic ${num2(basic)}', style: TextStyle(color: AppColors.muted, fontSize: 12)),
            pair(f('absent', 'Absent days', '− ${num2(absence)}'), f('pen', 'Penalty')),
            pair(f('oth', 'Overtime hours'), f('ota', 'Overtime amount')),
            pair(f('bonus', 'Bonus'), f('adv', 'Advance deduction', tr("Prefilled from this month's advances"))),
            if (b != null)
              BoxCard(children: [
                Text.rich(
                  TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                    TextSpan(text: '${tr('Advance owed')}: '),
                    TextSpan(text: num2(owed), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground)),
                    TextSpan(text: ' · ${tr('deducting')} '),
                    TextSpan(text: num2(_num(c['adv']!.text)), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground)),
                    TextSpan(text: ' · ${tr('still due after')}: ${num2(left)}', style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.foreground)),
                  ]),
                ),
              ]),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(child: Text(tr('Net pay'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                Money(net, size: 18, decimals: true)
              ]),
            ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _pdf([s]), icon: const Icon(Lucide.printer, size: 16), label: const Text('PDF'))),
              const SizedBox(width: 10),
              Expanded(
                child: paid
                    ? OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _rpc('payroll_undo_paid', {'_id': s['id']}, (_) => 'Payment undone');
                        },
                        icon: const Icon(Lucide.undo2, size: 16),
                        label: Text(tr('Undo paid')),
                      )
                    : SaveButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await _rpc(
                              'payroll_update',
                              {
                                '_id': s['id'],
                                '_absent': _num(c['absent']!.text),
                                '_ot_hours': _num(c['oth']!.text),
                                '_ot_amount': _num(c['ota']!.text),
                                '_bonus': _num(c['bonus']!.text),
                                '_advance': _num(c['adv']!.text),
                                '_penalty': _num(c['pen']!.text),
                                '_notes': null,
                              },
                              (_) => 'Saved');
                        },
                        child: Text(tr('Save')),
                      ),
              ),
            ]),
            if (!paid) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _rpc(
                      'payroll_mark_paid',
                      {
                        '_ids': [s['id']],
                        '_method': 'cash'
                      },
                      (n) => '$n marked paid');
                },
                icon: const Icon(Lucide.check, size: 16),
                label: Text(tr('Mark paid (saved values)')),
              ),
            ],
          ]);
        }),
      ),
    );
  }
}
