// Read-only sale / purchase detail sheets (from pos-sale-details-dialog.tsx, purchase-details-dialog.tsx).
import 'package:flutter/material.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart' show rows;
import '../../core/format.dart';
import '../../core/rules.dart';
import '../../core/i18n.dart';
import '../../core/log.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../logic/money.dart';
import '../../ui/widgets.dart';

double chargeableQty(Map it) {
  final q = toNum(it['qty']) - toNum(it['free_qty']);
  return q < 0 ? 0 : q.toDouble();
}

Future<void> showSaleDetail(BuildContext context, String saleId) async {
  await showSheet(
    context,
    (c) => FutureBuilder<Map<String, dynamic>?>(
      future: db.from('shop_sales').select().eq('id', saleId).maybeSingle(),
      builder: (c, s) {
        if (!s.hasData) return const SizedBox(height: 200, child: Loading());
        final r = s.data!;
        final items = (r['items'] as List? ?? []).cast<Map>();
        return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('${tr('Invoice')} #${r['invoice_number'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text('${fmtDate(r['txn_date'])} · ${r['customer_name'] ?? tr('Walk-in Customer')}', style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 8),
          for (final it in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${it['name']}'),
              subtitle: Text('${num2(it['qty'])} × ${num2(it['price'])}${toNum(it['free_qty']) > 0 ? ' · ${tr('Free')} ${num2(it['free_qty'])}' : ''}'),
              trailing: Text(sar(chargeableQty(it) * toNum(it['price']))),
            ),
          const Divider(),
          KV('Subtotal', sar(r['subtotal'])),
          if (toNum(r['discount']) != 0) KV('Discount', sar(r['discount'])),
          if (toNum(r['tax']) != 0) KV('VAT', sar(r['tax'])),
          KV('Total', sar(r['total']), bold: true),
          KV('Paid', sar(r['paid_amount'])),
          KV('Due', sar(r['due_amount']), color: toNum(r['due_amount']) > 0 ? AppColors.danger : null),
          KV('Payment', '${r['payment_method'] ?? '—'}'),
          KV('Status', '${r['status'] ?? '—'}'),
          if ((r['notes'] ?? '').toString().isNotEmpty) KV('Notes', '${r['notes']}'),
          if (AppSession.instance.access!.can('wholesale.sale.edit') && r['status'] != 'cancelled')
            OutlinedButton.icon(
              key: const Key('sale-edit'),
              onPressed: () async {
                final sd = await salesDeliveryPerms();
                if (!sd.can('allow_invoice_edit')) return toast('You do not have permission to edit invoices.', error: true);
                if (!c.mounted) return;
                Navigator.pop(c);
                await pushSheet(context, (_) => SaleEditScreen(sale: r));
              },
              icon: const Icon(Lucide.pencil),
              label: Text(tr('Edit')),
            ),
        ]);
      },
    ),
  );
}

/// Port of the edit mode in pos-sale-details-dialog.tsx.
class SaleEditScreen extends StatefulWidget {
  final Map<String, dynamic> sale;
  const SaleEditScreen({super.key, required this.sale});
  @override
  State<SaleEditScreen> createState() => _SaleEditScreenState();
}

class _SaleEditScreenState extends State<SaleEditScreen> {
  late List<Map<String, dynamic>> items = [for (final it in (widget.sale['items'] as List? ?? [])) Map<String, dynamic>.from(it as Map)];
  late final discount = TextEditingController(text: num2(widget.sale['discount']).replaceAll(',', ''));
  late final paid = TextEditingController(text: num2(widget.sale['paid_amount']).replaceAll(',', ''));
  late final notes = TextEditingController(text: '${widget.sale['notes'] ?? ''}');
  late String method = '${widget.sale['payment_method'] ?? 'cash'}';
  List<Map<String, dynamic>> products = [];
  String q = '';
  bool saving = false;
  int fk = 0;

  /// Due already removed from this invoice by earlier sales returns; null until it is known.
  double? returned;

  Future<double> _loadReturned() async =>
      returnedDue(rows(await db.from('sales_returns').select('return_value,refund_amount').eq('sale_id', widget.sale['id'])));

  @override
  void initState() {
    super.initState();
    _loadReturned().then((v) => safeSet(() => returned = v), onError: (Object e, StackTrace st) => logError('sale returned due', e, st));
    db.from('shop_products').select('id,name,barcode,price,purchase_price,image_url').eq('is_deleted', false).neq('is_active', false).order('name').limit(3000)
        .then((r) => safeSet(() => products = [for (final p in r) Map<String, dynamic>.from(p)]))
        .catchError((_) {});
  }

  ({double subtotal, double tax, double total}) get totals {
    final sub = items.fold<double>(0, (s, l) => s + chargeableQty(l) * toNum(l['price']).toDouble());
    final tax = sub - sub / 1.15;
    final tot = sub - (double.tryParse(discount.text) ?? 0);
    return (subtotal: sub, tax: tax < 0 ? 0 : tax, total: tot < 0 ? 0 : tot);
  }

  void _add(Map p) {
    final i = items.indexWhere((x) => x['product_id'] == p['id']);
    setState(() {
      if (i >= 0) {
        items[i]['qty'] = toNum(items[i]['qty']) + 1;
      } else {
        items.add({'product_id': p['id'], 'name': p['name'], 'qty': 1, 'price': toNum(p['price']), 'cost': toNum(p['purchase_price']), 'image_url': p['image_url']});
      }
      q = '';
      fk++;
    });
  }

  Future<void> _save() async {
    if (items.isEmpty) return toast('Add at least one item', error: true);
    if (paidTooMuch(double.tryParse(paid.text) ?? 0, totals.total)) {
      return toast('Paid is more than the invoice total. Enter the invoice total and record the extra as a customer advance payment.', error: true);
    }
    setState(() => saving = true);
    final o = widget.sale, t = totals;
    final paidV = double.tryParse(paid.text) ?? 0, discV = double.tryParse(discount.text) ?? 0;
    final diff = <String, dynamic>{};
    void cmp(String f, dynamic v) {
      if ('${o[f] ?? ''}' != '${v ?? ''}' && !(toNum(o[f]) == toNum(v) && v is num)) diff[f] = {'from': o[f], 'to': v};
    }
    cmp('payment_method', method);
    cmp('paid_amount', paidV);
    cmp('notes', notes.text.trim().isEmpty ? null : notes.text.trim());
    cmp('discount', discV);
    final oItems = (o['items'] as List? ?? []).cast<Map>();
    String key(Map i) => '${i['product_id'] ?? i['name']}';
    final oIds = oItems.map(key).toSet(), nIds = items.map(key).toSet();
    if (oItems.length != items.length || oItems.asMap().entries.any((e) => e.key >= items.length || toNum(e.value['qty']) != toNum(items[e.key]['qty']) || toNum(e.value['price']) != toNum(items[e.key]['price']) || key(e.value) != key(items[e.key]))) {
      diff['items'] = {
        'from': {'count': oItems.length, 'total': toNum(o['total'])},
        'to': {'count': items.length, 'total': t.total, 'added': items.where((i) => !oIds.contains(key(i))).map((i) => i['name']).toList(), 'removed': oItems.where((i) => !nIds.contains(key(i))).map((i) => i['name']).toList()},
      };
    }
    if (toNum(o['total']) != t.total) diff['total'] = {'from': toNum(o['total']), 'to': t.total};
    try {
      // Saving without this number would bring back due that a return already removed.
      final due = editedDue(t.total, paidV, returned ??= await _loadReturned());
      await db.from('shop_sales').update({
        'items': items, 'subtotal': t.subtotal, 'tax': t.tax, 'total': t.total, 'discount': discV, 'paid_amount': paidV, 'due_amount': due,
        'payment_method': method, 'payment_breakdown': {method: paidV}, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'edit_count': toNum(o['edit_count']).toInt() + 1,
      }).eq('id', o['id']);
      if (diff.isNotEmpty) await db.from('pos_sale_edits').insert({'sale_id': o['id'], 'diff': diff, 'note': 'Edited'});
      toast('Sale updated');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      toastError(e);
    }
    safeSet(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = totals;
    final ql = q.toLowerCase();
    final hits = ql.isEmpty ? <Map<String, dynamic>>[] : products.where((p) => '${p['name']} ${p['barcode'] ?? ''}'.toLowerCase().contains(ql)).take(8).toList();
    return Scaffold(
      appBar: SheetBar(title: Text('${tr('Edit')} #${widget.sale['invoice_number'] ?? ''}')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: FilledButton(key: const Key('sale-edit-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save changes'))),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        TextField(
          key: ValueKey('add-$fk'),
          decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.plus), hintText: tr('Add product…')),
          onChanged: (v) => setState(() => q = v.trim()),
        ),
        for (final p in hits) ListTile(dense: true, title: Text('${p['name']}'), trailing: Text(sar(p['price'])), onTap: () => _add(p)),
        const SizedBox(height: 6),
        for (var i = 0; i < items.length; i++)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(children: [
                Row(children: [
                  Expanded(child: Text('${items[i]['name']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                  IconButton(icon: const Icon(Lucide.trash2, color: AppColors.danger), onPressed: () => setState(() => items.removeAt(i))),
                ]),
                Row(children: [
                  for (final f in const [['qty', 'Qty'], ['price', 'Price'], ['free_qty', 'Free']]) ...[
                    Expanded(
                      child: Labeled(tr(f[1]), child: TextFormField(
                        key: ValueKey('${items[i]['product_id'] ?? i}-${f[0]}-$fk'),
                        initialValue: toNum(items[i][f[0]]) == 0 && f[0] == 'free_qty' ? '' : num2(items[i][f[0]]).replaceAll(',', ''),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(isDense: true),
                        onChanged: (v) => setState(() => items[i][f[0]] = double.tryParse(v) ?? 0),
                      )),
                    ),
                    const SizedBox(width: 6),
                  ],
                ]),
                Align(alignment: Alignment.centerRight, child: Text(sar(chargeableQty(items[i]) * toNum(items[i]['price'])), style: const TextStyle(fontWeight: FontWeight.w700))),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Labeled(tr('Discount'), child: TextField(controller: discount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(), onChanged: (_) => setState(() {})))),
          const SizedBox(width: 8),
          Expanded(child: Labeled(tr('Paid'), child: TextField(controller: paid, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(), onChanged: (_) => setState(() {})))),
        ]),
        const SizedBox(height: 8),
        Labeled(tr('Payment'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
          isExpanded: true,
          initialValue: ['cash', 'bank', 'card', 'due'].contains(method) ? method : 'cash',
          decoration: InputDecoration(),
          items: [for (final m in ['cash', 'bank', 'card', 'due']) DropdownMenuItem(value: m, child: Text(tr(m[0].toUpperCase() + m.substring(1))))],
          onChanged: (v) => setState(() => method = v ?? 'cash'),
        )),
        const SizedBox(height: 8),
        Labeled(tr('Notes'), child: TextField(controller: notes, decoration: InputDecoration())),
        const SizedBox(height: 8),
        KV('Subtotal', sar(t.subtotal)),
        KV('VAT (included)', sar(t.tax)),
        KV('Total', sar(t.total), bold: true),
        KV('Due', sar(editedDue(t.total, double.tryParse(paid.text) ?? 0, returned ?? 0)), color: AppColors.danger),
      ]),
    );
  }
}

Future<void> showPurchaseDetail(BuildContext context, String purchaseId) async {
  await showSheet(
    context,
    (c) => FutureBuilder<Map<String, dynamic>?>(
      future: db.from('shop_purchases').select().eq('id', purchaseId).maybeSingle(),
      builder: (c, s) {
        if (!s.hasData) return const SizedBox(height: 200, child: Loading());
        final r = s.data!;
        final items = (r['items'] as List? ?? []).cast<Map>();
        return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('${tr('Purchase')} #${r['invoice_number'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text('${fmtDate(r['txn_date'])} · ${r['supplier_name'] ?? tr('Supplier')}', style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 8),
          for (final it in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${it['name']}'),
              subtitle: Text('${num2(it['qty'])} × ${num2(it['price'])}'),
              trailing: Text(sar(toNum(it['qty']) * toNum(it['price']))),
            ),
          const Divider(),
          KV('Subtotal', sar(r['subtotal'])),
          if (toNum(r['tax']) != 0) KV('VAT', sar(r['tax'])),
          KV('Total', sar(r['total']), bold: true),
          KV('Status', '${r['status'] ?? '—'}'),
          if ((r['notes'] ?? '').toString().isNotEmpty) KV('Notes', '${r['notes']}'),
        ]);
      },
    ),
  );
}
