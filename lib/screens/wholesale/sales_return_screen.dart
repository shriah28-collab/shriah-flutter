// Port of src/routes/_app/sales-return.tsx + components/sales-return-wizard.tsx
import 'package:flutter/material.dart';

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

const returnReasons = ['Expired', 'Damaged', 'Wrong Item', 'Customer Changed Mind', 'Other'];
const _settle = {'due_reduction': 'Reduce due', 'cash': 'Cash refund', 'credit': 'Credit'};

class SalesReturnScreen extends StatefulWidget {
  const SalesReturnScreen({super.key});
  @override
  State<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends State<SalesReturnScreen> {
  String q = '', range = 'month', settlement = 'all';
  final _k = GlobalKey<AsyncBodyState>();

  String? get _from {
    final n = DateTime.now();
    if (range == 'today') return DateTime(n.year, n.month, n.day).toUtc().toIso8601String();
    if (range == 'week') return n.subtract(const Duration(days: 7)).toUtc().toIso8601String();
    if (range == 'month') return DateTime(n.year, n.month, 1).toUtc().toIso8601String();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!(a.isAdmin || a.isManager || a.hasPage('sales-return'))) return EmptyState("You don't have permission to view sales returns.");
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(heroTag: null, 
        key: const Key('sr-new'),
        onPressed: () async {
          final sd = await salesDeliveryPerms();
          if (!sd.can('allow_sales_return')) return toast('Sales return is not allowed for your account', error: true);
          if (!context.mounted) return;
          if (await pushSheet<bool>(context, (_) => const SalesReturnWizard()) == true) _k.currentState?.reload();
        },
        icon: const Icon(Lucide.undo2),
        label: Text(tr('New Sales Return')),
      ),
      body: AsyncBody<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)>(
        key: _k,
        load: () async {
          final r = await Future.wait<dynamic>([
            db.from('sales_returns').select('id,sale_id,return_number,invoice_number,customer_name,customer_mobile,total_qty,return_value,refund_type,refund_amount,reason,processed_by_name,notes,created_at').order('created_at', ascending: false).limit(500),
            db.from('sales_return_items').select('return_id,name,qty,line_value').limit(5000),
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
            return n.isEmpty || '${r['invoice_number'] ?? ''} ${r['return_number'] ?? ''} ${r['customer_name'] ?? ''} ${r['customer_mobile'] ?? ''}'.toLowerCase().contains(n);
          }).toList();
          final value = list.fold<double>(0, (s, r) => s + toNum(r['return_value']));
          final qty = list.fold<double>(0, (s, r) => s + toNum(r['total_qty']));
          final ids = list.map((r) => r['id']).toSet();
          final byProd = <String, double>{};
          for (final it in items) {
            if (!ids.contains(it['return_id'])) continue;
            byProd['${it['name']}'] = (byProd['${it['name']}'] ?? 0) + toNum(it['line_value']);
          }
          final top = byProd.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          final byCust = <String, double>{};
          final byDate = <String, double>{};
          for (final r in list) {
            final c = '${r['customer_name'] ?? 'Walk-in'}';
            byCust[c] = (byCust[c] ?? 0) + toNum(r['return_value']);
            final dkey = '${r['created_at']}'.length >= 10 ? '${r['created_at']}'.substring(0, 10) : '—';
            byDate[dkey] = (byDate[dkey] ?? 0) + toNum(r['return_value']);
          }
          final topC = byCust.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          final dates = byDate.entries.toList()..sort((a, b) => b.key.compareTo(a.key));
          Widget stat(IconData i, String l, Widget v, String sub) => Expanded(
                child: Panel(
                  margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(i, size: 13, color: AppColors.muted),
                      const SizedBox(width: 4),
                      Expanded(child: Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 9.5, letterSpacing: .3, color: AppColors.muted))),
                    ]),
                    const SizedBox(height: 4),
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: v),
                    Text(tr(sub), style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                  ]),
                ),
              );
          Widget box(IconData i, String title, List<MapEntry<String, double>> e) => Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Icon(i, size: 14, color: AppColors.foreground), const SizedBox(width: 6), Text(tr(title).toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: .3))]),
                  const SizedBox(height: 6),
                  if (e.isEmpty) Text(tr('No data'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  for (final x in e.take(8)) KV(x.key, sar(x.value)),
                ]),
              );
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
            Row(children: [
              stat(Lucide.fileText, 'Total return', Text(sar(value), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), '${list.length} ${tr('returns')}'),
              stat(Lucide.package, 'Total qty', Text(num2(qty), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), 'units returned'),
              stat(Lucide.chartColumn, 'Avg / return', Text(sar(list.isEmpty ? 0 : value / list.length), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), 'per invoice'),
            ]),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
              initialValue: range,
              items: [for (final r in const [['today', 'Today'], ['week', 'Last 7 days'], ['month', 'This month'], ['all', 'All']]) DropdownMenuItem(value: r[0], child: Text(tr(r[1])))],
              onChanged: (v) => setState(() => range = v ?? 'month'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
              initialValue: settlement,
              items: [DropdownMenuItem(value: 'all', child: Text(tr('All settlements'))), for (final e in _settle.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))],
              onChanged: (v) => setState(() => settlement = v ?? 'all'),
            ),
            const SizedBox(height: 8),
            TextField(decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 19), hintText: tr('Search return #, invoice, customer…')), onChanged: (v) => setState(() => q = v.trim())),
            const SizedBox(height: 4),
            box(Lucide.users, 'Top customers', topC),
            box(Lucide.package, 'Top products', top),
            box(Lucide.calendar, 'By date', dates),
            if (list.isEmpty) EmptyState('No returns'),
            for (final r in list)
              Panel(
                padding: EdgeInsets.zero,
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  title: Text('${r['return_number'] ?? ''} · ${tr('Invoice')} #${r['invoice_number'] ?? ''}'),
                  subtitle: Text('${r['customer_name'] ?? 'Walk-in'} · ${tr(_settle[r['refund_type']] ?? '${r['refund_type']}')} · ${fmtDateTime(r['created_at'])}${r['reason'] != null ? '\n${r['reason']}' : ''}'),
                  trailing: Text(sar(r['return_value']), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.danger)),
                  onTap: () => showSheet(
                    context,
                    (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
                      Text('${r['return_number'] ?? ''}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      KV('Invoice', '#${r['invoice_number']}'),
                      KV('Customer', '${r['customer_name'] ?? ''}'),
                      KV('Settlement', tr(_settle[r['refund_type']] ?? '${r['refund_type']}')),
                      KV('Processed by', '${r['processed_by_name'] ?? ''}'),
                      const Divider(),
                      for (final it in items.where((i) => i['return_id'] == r['id'])) KV('${it['name']} × ${num2(it['qty'])}', sar(it['line_value'])),
                      KV('Return value', sar(r['return_value']), bold: true),
                      if (r['notes'] != null) KV('Notes', '${r['notes']}'),
                    ]),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }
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

class _SalesReturnWizardState extends State<SalesReturnWizard> {
  Map<String, dynamic>? customer, sale;
  List<Map<String, dynamic>> sales = [];
  List<_Line> lines = [];
  PosBalance? balance;
  String refundType = 'due_reduction';
  final notes = TextEditingController();
  bool busy = false;

  Future<void> _pickCustomer() async {
    final c = await pickCustomer(context, allowAdd: false);
    if (c == null) return;
    setState(() {
      customer = c;
      sale = null;
      lines = [];
    });
    final r = rows(await db.from('shop_sales').select('id,invoice_number,created_at,total,paid_amount,due_amount,status,items').eq('customer_id', c['id']).neq('status', 'fully_returned').order('created_at', ascending: false).limit(200));
    final b = await fetchCustomerBalance('${c['id']}');
    if (mounted) setState(() {
      sales = r;
      balance = b;
    });
  }

  Future<void> _pickSale(Map<String, dynamic> s) async {
    final ret = <String, double>{};
    for (final x in rows(await db.from('sale_returned_qty_v').select('item_key,returned_qty').eq('sale_id', s['id']))) {
      ret['${x['item_key']}'] = toNum(x['returned_qty']).toDouble();
    }
    setState(() {
      sale = s;
      lines = [
        for (final it in (s['items'] as List? ?? []))
          _Line('${it['product_id'] ?? it['name']}', it['product_id']?.toString(), '${it['name']}', toNum(it['qty']).toDouble(), ret['${it['product_id'] ?? it['name']}'] ?? 0, toNum(it['free_qty']).toDouble(), toNum(it['price']).toDouble()),
      ];
    });
  }

  double get value => sumSar(lines.map((l) => l.value));
  double get totalQty => lines.fold(0, (s, l) => s + l.qty);
  bool get canSubmit => totalQty > 0 && lines.every((l) => l.qty == 0 || (l.qty > 0 && l.qty <= l.sold - l.already && l.reason.isNotEmpty));

  Future<void> _submit() async {
    setState(() => busy = true);
    try {
      final items = [
        for (final l in lines.where((l) => l.qty > 0)) {'product_id': l.productId, 'name': l.name, 'qty': l.qty, 'price': l.price, 'reason': l.reason},
      ];
      final tally = <String, double>{};
      for (final l in items) {
        tally['${l['reason']}'] = (tally['${l['reason']}'] ?? 0) + toNum(l['qty']);
      }
      final header = (tally.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      await db.rpc('process_sales_return', params: {'_sale_id': sale!['id'], '_items': items, '_refund_type': refundType, '_notes': notes.text.trim().isEmpty ? null : notes.text.trim(), '_reason': header});
      toast('Sales return recorded');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final oldBal = balance?.currentDue ?? 0;
    final preview = returnPreview(oldBalance: oldBal.toDouble(), value: value, saleDue: sale?['due_amount'], cash: refundType == 'cash');
    final newBal = preview.newBalance;
    return Scaffold(
      appBar: SheetBar(title: Text(tr('New Sales Return'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(
          key: const Key('sr-customer'),
          leading: const Icon(Lucide.user),
          title: Text(customer == null ? tr('1. Select customer') : '${customer!['name']}'),
          subtitle: balance == null ? null : Text('${tr('Current due')}: ${sar(balance!.currentDue)}'),
          trailing: const Icon(Lucide.chevronRight),
          onTap: _pickCustomer,
        ),
        if (customer != null && sale == null) ...[
          FieldLabel('2. Select invoice'),
          if (sales.isEmpty) Text(tr('No invoices for this customer')),
          for (final s in sales)
            ListTile(
              title: Text('#${s['invoice_number']} · ${sar(s['total'])}'),
              subtitle: Text('${fmtDateTime(s['created_at'])} · ${tr('Due')} ${num2(s['due_amount'])}'),
              trailing: const Icon(Lucide.chevronRight),
              onTap: () => _pickSale(s),
            ),
        ],
        if (sale != null) ...[
          ListTile(
            title: Text('${tr('Invoice')} #${sale!['invoice_number']}'),
            trailing: TextButton(onPressed: () => setState(() => sale = null), child: Text(tr('Change'))),
          ),
          for (final l in lines)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${tr('Sold')} ${num2(l.sold)} · ${tr('Already returned')} ${num2(l.already)} · ${sar(l.price)}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  Row(children: [
                    Expanded(
                      child: Labeled('${tr('Return qty')} (max ${num2(l.sold - l.already)})', child: TextFormField(
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(errorText: l.qty > l.sold - l.already ? tr('Too many') : null),
                        onChanged: (v) => setState(() => l.qty = double.tryParse(v) ?? 0),
                      )),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Labeled(tr('Reason'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
                        initialValue: l.reason.isEmpty ? null : l.reason,
                        isExpanded: true,
                        decoration: InputDecoration(),
                        items: [for (final r in returnReasons) DropdownMenuItem(value: r, child: Text(tr(r)))],
                        onChanged: (v) => setState(() => l.reason = v ?? ''),
                      )),
                    ),
                  ]),
                  if (l.qty > 0) Text('${tr('Line')}: ${sar(l.value)}'),
                ]),
              ),
            ),
          FieldLabel('Settlement'),
          Wrap(spacing: 6, children: [
            for (final k in const ['due_reduction', 'cash']) ChoicePill(label: Text(tr(_settle[k]!)), selected: refundType == k, onSelected: (_) => setState(() => refundType = k)),
          ]),
          Labeled(tr('Notes'), child: TextField(controller: notes, decoration: InputDecoration())),
          const SizedBox(height: 8),
          KV('Return Value', sar(value), bold: true),
          KV('Old Balance', sar(oldBal)),
          KV('New Balance', sar(newBal), bold: true, color: newBal < 0 ? AppColors.danger : null),
          if (preview.cashOut > 0) KV('Cash out to customer', sar(preview.cashOut), bold: true),
          const SizedBox(height: 10),
          FilledButton(key: const Key('sr-submit'), onPressed: canSubmit && !busy ? _submit : null, child: Text(tr('Confirm return'))),
        ],
      ]),
    );
  }
}
