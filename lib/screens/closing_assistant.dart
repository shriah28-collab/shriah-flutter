// Port of src/lib/closing-analyzer.ts + components/closing-assistant.tsx — rule-based, runs on tap only.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../ui/lucide.dart';
import '../ui/widgets.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../logic/shop_totals.dart';

class Finding {
  final String id, severity, title;
  final String? detail, hint;
  Finding(this.id, this.severity, this.title, {this.detail, this.hint});
}

String _fmt(num n) => NumberFormat('#,##0.##', 'en').format(n);

List<Finding> analyzeClosing({
  required double expected,
  required double counted,
  required double diff,
  required double withdraw,
  required double expense,
  required double distributionTotal,
  required List<Map<String, dynamic>> shopEntries,
  required List<Map<String, dynamic>> whEntries,
  required List<Map<String, dynamic>> empEntries,
  required List<Map<String, dynamic>> tomorrowPurchases,
}) {
  final out = <Finding>[];
  final abs = diff.abs();
  if (abs > 0.01) {
    out.add(Finding(
        'diff',
        abs > 500
            ? 'critical'
            : abs > 50
                ? 'warning'
                : 'info',
        diff > 0 ? 'Extra cash detected' : 'Cash shortage detected',
        detail: 'Actual ${_fmt(counted)} vs Expected ${_fmt(expected)} — diff ${diff > 0 ? '+' : ''}${_fmt(diff)}',
        hint: diff < 0 ? 'Likely missing an expense or unrecorded withdrawal.' : 'Check for missed cash sale or duplicate expense entry.'));
  }

  // duplicates: same type + amount on the day, flagged by time gap
  final rs = <({String id, String type, num amount, String at})>[];
  for (final e in shopEntries) {
    final t = '${e['entry_type']}';
    final a = t == 'purchase'
        ? toNum(e['purchase_amount'])
        : t == 'withdraw'
            ? toNum(e['withdraw_amount'])
            : t == 'expense'
                ? toNum(e['expense_amount'])
                : t == 'sale'
                    ? shopSale(e)
                    : 0;
    if (a > 0) rs.add((id: '${e['id']}', type: 'shop_$t', amount: a, at: '${e['created_at']}'));
  }
  for (final e in empEntries) {
    if (toNum(e['amount']) > 0) rs.add((id: '${e['id']}', type: 'emp_${e['entry_type']}', amount: toNum(e['amount']), at: '${e['created_at']}'));
  }
  for (final e in whEntries) {
    if (toNum(e['amount']) > 0) rs.add((id: '${e['id']}', type: 'wh_${e['entry_type']}', amount: toNum(e['amount']), at: '${e['created_at']}'));
  }
  final groups = <String, List<({String id, String type, num amount, String at})>>{};
  for (final r in rs) {
    groups.putIfAbsent('${r.type}|${r.amount}', () => []).add(r);
  }
  for (final g in groups.values.where((g) => g.length > 1)) {
    g.sort((a, b) => a.at.compareTo(b.at));
    for (var i = 1; i < g.length; i++) {
      final a = DateTime.tryParse(g[i - 1].at), b = DateTime.tryParse(g[i].at);
      if (a == null || b == null) continue;
      final gap = b.difference(a).inSeconds.abs() / 60;
      final label = g[i].type.replaceFirst('_', ' ');
      if (gap <= 10) {
        out.add(Finding('dup-${g[i].id}', 'critical', 'Possible duplicate $label',
            detail: 'Two $label entries of ${_fmt(g[i].amount)} saved ${gap.round()} min apart', hint: 'Review and remove the accidental copy.'));
      } else if (gap <= 120) {
        out.add(Finding('dup-${g[i].id}', 'warning', 'Repeated $label amount',
            detail: 'Two $label entries of ${_fmt(g[i].amount)} within ${gap.round()} min', hint: 'Verify these are intentional separate transactions.'));
      }
    }
  }

  if (withdraw > 0 && distributionTotal == 0) {
    out.add(Finding('withdraw-no-dist', 'warning', 'Withdraw not distributed',
        detail: 'Withdrew ${_fmt(withdraw)} but no tomorrow distribution recorded', hint: 'Assign cash to shops or confirm withdraw stays in drawer.'));
  }
  if (tomorrowPurchases.isNotEmpty && distributionTotal == 0) {
    out.add(Finding('purchase-no-dist', 'warning', 'Tomorrow purchases pending distribution',
        detail: '${tomorrowPurchases.length} purchase entries on next day with no cash assigned', hint: 'Open distribution panel and split cash by shop.'));
  }
  for (final e in shopEntries.where((e) => e['entry_type'] == 'expense')) {
    final a = toNum(e['expense_amount']);
    if (a > 500 && expense > 0 && a / expense > .3) {
      out.add(Finding('big-exp-${e['id']}', 'info', 'Large expense entry',
          detail: '${_fmt(a)} — ${(a / expense * 100).round()}% of today\'s expenses',
          hint: '${e['notes'] ?? ''}'.isEmpty ? 'Add a note for audit trail.' : null));
    }
  }
  for (final e in shopEntries.where((e) => e['entry_type'] == 'withdraw')) {
    if (e['cashier_id'] == null && '${e['notes'] ?? ''}'.isEmpty) {
      out.add(Finding('unassigned-w-${e['id']}', 'warning', 'Unassigned withdraw',
          detail: 'Withdraw ${_fmt(toNum(e['withdraw_amount']))} has no cashier or notes', hint: 'Assign a cashier so the cash trail is clear.'));
    }
  }
  if (shopEntries.isEmpty && whEntries.isEmpty && empEntries.isEmpty) {
    out.add(Finding('no-activity', 'info', 'No entries recorded today', detail: 'If today was an active business day, entries may be missing.'));
  }
  if (out.isEmpty) out.add(Finding('ok', 'info', 'Closing looks clean', detail: 'No anomalies detected by the assistant.'));
  return out;
}

class ClosingAssistant extends StatefulWidget {
  final List<Finding> Function() analyze;
  const ClosingAssistant({super.key, required this.analyze});
  @override
  State<ClosingAssistant> createState() => _ClosingAssistantState();
}

class _ClosingAssistantState extends State<ClosingAssistant> {
  List<Finding>? findings;

  Color _c(String s) => s == 'critical'
      ? AppColors.danger
      : s == 'warning'
          ? AppColors.warning
          : AppColors.primary;

  @override
  Widget build(BuildContext context) {
    final counts = {
      for (final s in ['critical', 'warning', 'info']) s: findings?.where((f) => f.severity == s).length ?? 0
    };
    return Panel(
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Lucide.sparkles, color: AppColors.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Closing Assistant'), style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(tr('Rule-based anomaly check — runs on demand'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            OutlinedButton(
                key: const Key('closing-analyze'),
                onPressed: () => setState(() => findings = widget.analyze()),
                child: Text(tr(findings == null ? 'Analyze Closing' : 'Re-analyze'))),
          ]),
          if (findings != null) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final e in counts.entries)
                if (e.value > 0) TonePill('${e.value} ${tr(e.key)}', _c(e.key), filled: true),
            ]),
            for (final f in findings!)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: _c(f.severity).withValues(alpha: .06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _c(f.severity).withValues(alpha: .25))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr(f.title), style: TextStyle(fontWeight: FontWeight.w600, color: _c(f.severity))),
                  if (f.detail != null) Text(f.detail!, style: const TextStyle(fontSize: 12)),
                  if (f.hint != null) Text(tr(f.hint!), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
          ],
        ]),
      ),
    );
  }
}
