// Port of src/routes/_app/sales-return.tsx + components/sales-return-wizard.tsx
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../logic/money.dart';
import '../../ui/widgets.dart';
import 'wh_data.dart';
import '../../core/num_input.dart';

part 'sales_return_view.dart';

const returnReasons = ['Expired', 'Damaged', 'Wrong Item', 'Customer Changed Mind', 'Other'];
const _settle = {'due_reduction': 'Due reduced', 'cash': 'Cash refund', 'credit': 'Credit'};
const _red = AppColors.danger, _green = AppColors.success, _amber = AppColors.warning;

class SalesReturnScreen extends StatefulWidget {
  const SalesReturnScreen({super.key});
  @override
  State<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends State<SalesReturnScreen> {
  String q = '', range = 'month', settlement = 'all';
  final _k = GlobalKey<AsyncBodyState>();

  String? get _from {
    // Midnight in Saudi Arabia, whatever the phone's own clock zone is.
    if (range == 'today') return DateTime.parse('${riyadhToday()}T00:00:00+03:00').toUtc().toIso8601String();
    if (range == 'week') return DateTime.now().toUtc().subtract(const Duration(days: 7)).toIso8601String();
    if (range == 'month') return DateTime.parse('${riyadhToday().substring(0, 7)}-01T00:00:00+03:00').toUtc().toIso8601String();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!(a.isAdmin || a.isManager || a.hasPage('sales-return'))) return EmptyState("You don't have permission to view sales returns.");
    return Scaffold(
      floatingActionButton: AddFab(
          key: const Key('sr-new'),
          icon: Lucide.undo2,
          label: 'New Sales Return',
          onPressed: () async {
            final sd = await salesDeliveryPerms();
            if (!sd.can('allow_sales_return')) return toast('Sales return is not allowed for your account', error: true);
            if (!context.mounted) return;
            if (await pushSheet<bool>(context, (_) => const SalesReturnWizard()) == true) _k.currentState?.reload();
          }),
      body: AsyncBody<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)>(
        key: _k,
        load: () async {
          final r = await Future.wait<dynamic>([
            fetchAllRows(
                () => db
                    .from('sales_returns')
                    .select(
                        'id,sale_id,return_number,invoice_number,customer_name,customer_mobile,total_qty,return_value,refund_type,refund_amount,reason,processed_by_name,notes,created_at')
                    .order('created_at', ascending: false)
                    .order('id'),
                complete: true),
            fetchAllRows(() => db.from('sales_return_items').select('return_id,name,qty,line_value').order('id'), complete: true),
          ]);
          return (rows(r[0]), rows(r[1]));
        },
        builder: (context, d, reload) {
          final (all, items) = d;
          final from = _from;
          final n = q.toLowerCase();
          final list = all.where((r) {
            if (from != null && '${r['created_at']}'.compareTo(from) < 0) return false;
            if (settlement != 'all' && r['refund_type'] != settlement) return false;
            return n.isEmpty ||
                '${r['invoice_number'] ?? ''} ${r['return_number'] ?? ''} ${r['customer_name'] ?? ''} ${r['customer_mobile'] ?? ''}'.toLowerCase().contains(n);
          }).toList();
          final value = list.fold<double>(0, (s, r) => s + toNum(r['return_value']));
          final qty = list.fold<double>(0, (s, r) => s + toNum(r['total_qty']));
          final ids = list.map((r) => r['id']).toSet();
          final byProd = <String, (double, num)>{}, byCust = <String, (double, num)>{}, byDate = <String, (double, num)>{};
          void add(Map<String, (double, num)> m, String k, dynamic v, dynamic n) => m[k] = ((m[k]?.$1 ?? 0) + toNum(v), (m[k]?.$2 ?? 0) + toNum(n));
          for (final it in items) {
            if (ids.contains(it['return_id'])) add(byProd, '${it['name']}', it['line_value'], it['qty']);
          }
          for (final r in list) {
            add(byCust, or(r['customer_name'], 'Walk-in'), r['return_value'], r['total_qty']);
            add(byDate, ymd(parseTs(r['created_at']) ?? DateTime(2000)), r['return_value'], 1);
          }
          List<(String, double, String)> top(Map<String, (double, num)> m) => [
                for (final e in (m.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1))).take(8))
                  (e.key, e.value.$1, '${num2(e.value.$2)} ${tr('qty')}')
              ];
          final dates = [
            for (final e in (byDate.entries.toList()..sort((a, b) => b.key.compareTo(a.key))).take(14))
              (DateFormat('EEE, MMM d').format(DateTime.parse(e.key)), e.value.$1, '${e.value.$2} ${tr('returns')}')
          ];
          Widget stat(IconData i, String l, Widget v, String sub) => Expanded(
                child: Panel(
                  margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(i, size: 13, color: AppColors.muted),
                      const SizedBox(width: 4),
                      Expanded(child: Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .3, color: AppColors.muted))),
                    ]),
                    const SizedBox(height: 4),
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: v),
                    Text(tr(sub), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
              );
          Widget box(IconData i, String title, List<(String, double, String)> l) => Panel(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(i, size: 14, color: AppColors.muted),
                    const SizedBox(width: 6),
                    Text(tr(title).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted))
                  ]),
                  const SizedBox(height: 6),
                  if (l.isEmpty) Text(tr('No data'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  for (final (i, x) in l.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: i == l.length - 1 ? null : BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
                      child: Row(children: [
                        Expanded(child: Text(x.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(sar(x.$2), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                          Text(x.$3, style: TextStyle(fontSize: 12, color: AppColors.muted))
                        ]),
                      ]),
                    ),
                ]),
              );
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
            if (!UiPrefs.instance.aurora)
              Row(children: [
                const Icon(Lucide.undo2, size: 19, color: _red),
                const SizedBox(width: 8),
                Text(tr('Sales Return'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 20, fontWeight: FontWeight.w700))
              ]),
            if (!UiPrefs.instance.aurora)
              Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 10),
                  child: Text(tr('Standalone module for processing and tracking returns.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
            Row(children: [
              stat(Lucide.fileText, 'Total return', Text(sar(value), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  '${list.length} ${tr('returns')}'),
              stat(Lucide.package, 'Total qty', Text(num2(qty), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), 'units returned'),
              stat(Lucide.chartColumn, 'Avg / return',
                  Text(sar(list.isEmpty ? 0 : value / list.length), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), 'per invoice'),
            ]),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              initialValue: range,
              items: [
                for (final r in const [
                  ['today', 'Today'],
                  ['week', 'Last 7 days'],
                  ['month', 'This month'],
                  ['all', 'All time']
                ])
                  DropdownMenuItem(value: r[0], child: Text(tr(r[1])))
              ],
              onChanged: (v) => setState(() => range = v ?? 'month'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              initialValue: settlement,
              items: [
                DropdownMenuItem(value: 'all', child: Text(tr('All settlements'))),
                for (final e in _settle.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))
              ],
              onChanged: (v) => setState(() => settlement = v ?? 'all'),
            ),
            const SizedBox(height: 8),
            TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 19), hintText: tr('Search return #, invoice, customer…')),
                onChanged: (v) => setState(() => q = v.trim())),
            const SizedBox(height: 4),
            box(Lucide.users, 'Top Customers', top(byCust)),
            box(Lucide.package, 'Top Products', top(byProd)),
            box(Lucide.calendar, 'By Date', dates),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                if (list.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr('No returns match the current filters.'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
                for (final (i, r) in list.indexed) ...[
                  if (i > 0) Divider(height: 1, color: AppColors.border),
                  InkWell(
                    onTap: () => showCardPopup(context, (_) => _ReturnDetail(r, items.where((x) => x['return_id'] == r['id']).toList())),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              const Icon(Lucide.fileText, size: 14, color: _red),
                              const SizedBox(width: 6),
                              Flexible(
                                  child: Text(or(r['return_number'], '#${'${r['id']}'.substring(0, 6)}'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _red)))
                            ]),
                            Text('${tr('Original')}: INV-${r['invoice_number'] ?? '—'}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            const SizedBox(height: 2),
                            Text('${or(r['customer_name'], 'Walk-in')}${'${r['customer_mobile'] ?? ''}'.isEmpty ? '' : ' · ${r['customer_mobile']}'}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                            const SizedBox(height: 2),
                            Text('${fmtDateTime(r['created_at'])}${r['processed_by_name'] == null ? '' : ' · ${tr('by')} ${r['processed_by_name']}'}',
                                style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(sar(r['return_value']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _red)),
                          const SizedBox(height: 4),
                          TonePill(tr(_settle[r['refund_type']] ?? '${r['refund_type']}'), AppColors.muted),
                        ]),
                      ]),
                    ),
                  ),
                ],
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

class _ReturnDetail extends StatelessWidget {
  final Map<String, dynamic> r;
  final List<Map<String, dynamic>> items;
  const _ReturnDetail(this.r, this.items);
  @override
  Widget build(BuildContext context) => CardPopup(
        title: Text(or(r['return_number'], tr('Sales Return')), maxLines: 1, overflow: TextOverflow.ellipsis),
        footer: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close'))),
        children: [
          KV('Original invoice', 'INV-${r['invoice_number'] ?? '—'}'),
          KV('Customer', or(r['customer_name'], 'Walk-in')),
          KV('Settlement', tr(_settle[r['refund_type']] ?? '${r['refund_type']}')),
          if (r['reason'] != null) KV('Reason', tr('${r['reason']}')),
          KV('Processed by', or(r['processed_by_name'], '—')),
          KV('Date', fmtDateTime(r['created_at'])),
          BoxCard(title: 'Items', children: [
            for (final it in items) KV('${it['name']} × ${num2(it['qty'])}', sar(it['line_value'])),
            Divider(height: 14, color: AppColors.border),
            KV('Return Value', sar(r['return_value']), bold: true, color: _red),
          ]),
          if ('${r['notes'] ?? ''}'.isNotEmpty) BoxCard(title: 'Notes', soft: true, children: [Text('${r['notes']}', style: const TextStyle(fontSize: 14))]),
        ],
      );
}

class SalesReturnWizard extends StatefulWidget {
  const SalesReturnWizard({super.key});
  @override
  State<SalesReturnWizard> createState() => _SalesReturnWizardState();
}

class _Line {
  final String? productId;
  final String key, name;
  final double sold, already, free, price;
  double qty = 0;
  String reason = '';
  _Line(this.key, this.productId, this.name, this.sold, this.already, this.free, this.price);
  double get value => returnLineValue(sold: sold, already: already, free: free, price: price, qty: qty);
}
