// Wholesale data helpers: lib/pos-ledger.ts, hooks/use-pos-due-map.ts, customer picker queries.
import 'package:flutter/material.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

const productCols = 'id,name,price,purchase_price,stock,image_url,tax_rate,barcode,item_code';

class PosBalance {
  final double opening, totalSales, totalPaid, currentDue;
  PosBalance(this.opening, this.totalSales, this.totalPaid, this.currentDue);
}

Future<PosBalance> fetchCustomerBalance(String customerId) async {
  final data = await db.rpc('pos_customer_balance', params: {'_customer_id': customerId});
  final r = (data is List ? (data.isEmpty ? {} : data.first) : data) as Map? ?? {};
  return PosBalance(toNum(r['opening']).toDouble(), toNum(r['total_sales']).toDouble(), toNum(r['total_paid']).toDouble(), toNum(r['current_due']).toDouble());
}

Future<Map<String, double>> posDueMap() async {
  final r = await Future.wait<dynamic>([
    fetchAllRows(() => db.from('pos_customers').select('id,opening_due').eq('is_active', true).eq('is_deleted', false).order('id')),
    fetchAllRows(() => db.from('shop_sales').select('customer_id,due_amount,status').not('customer_id', 'is', null).eq('is_deleted', false).order('id')),
    fetchAllRows(() => db.from('pos_payments').select('customer_id,amount,allocated_amount,kind').order('id')),
  ]);
  final m = <String, double>{};
  for (final c in rows(r[0])) {
    m['${c['id']}'] = toNum(c['opening_due']).toDouble();
  }
  for (final s in rows(r[1])) {
    if (s['customer_id'] == null || s['status'] == 'cancelled') continue;
    m['${s['customer_id']}'] = (m['${s['customer_id']}'] ?? 0) + toNum(s['due_amount']);
  }
  for (final p in rows(r[2])) {
    if (p['customer_id'] == null || p['kind'] != 'payment_in') continue;
    m['${p['customer_id']}'] = (m['${p['customer_id']}'] ?? 0) - unallocatedPaymentAmount(p);
  }
  return m;
}

/// Scanned code → product (item_code, then barcode, then tolerant numeric match).
Future<Map<String, dynamic>?> lookupScannedProduct(String code) async {
  final clean = code.replaceAll(RegExp(r'[\u0000-\u001F\u007F​-‏﻿]'), '').trim();
  if (clean.isEmpty) return null;
  var d = await db.from('shop_products_safe').select(productCols).eq('item_code', clean).eq('is_deleted', false).limit(1).maybeSingle();
  d ??= await db.from('shop_products_safe').select(productCols).eq('barcode', clean).eq('is_deleted', false).limit(1).maybeSingle();
  if (d == null && RegExp(r'^\d+$').hasMatch(clean)) {
    final l = rows(await db.from('shop_products_safe').select(productCols).eq('is_deleted', false).or('item_code.ilike.%$clean%,barcode.ilike.%$clean%').limit(5));
    d = l.where((r) => '${r['item_code'] ?? ''}'.replaceAll(RegExp(r'\D'), '') == clean || '${r['barcode'] ?? ''}'.replaceAll(RegExp(r'\D'), '') == clean).firstOrNull;
  }
  return d;
}

/// Customer picker sheet with due amounts (pos-customer-picker.tsx). Returns the picked customer.
Future<Map<String, dynamic>?> pickCustomer(BuildContext context, {bool allowAdd = true}) async {
  final all = rows(await db.from('pos_customers').select().eq('is_deleted', false).eq('is_active', true).order('name').limit(2000));
  final due = await posDueMap();
  if (!context.mounted) return null;
  return showSheet<Map<String, dynamic>>(
    context,
    (c) => _CustomerPicker(all, due, allowAdd),
  );
}

class _CustomerPicker extends StatefulWidget {
  final List<Map<String, dynamic>> all;
  final Map<String, double> due;
  final bool allowAdd;
  const _CustomerPicker(this.all, this.due, this.allowAdd);
  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final t = q.trim().toLowerCase();
    final list = widget.all.where((c) => t.isEmpty || '${c['name']} ${c['phone'] ?? ''} ${c['alias'] ?? ''} ${c['name_ar'] ?? ''}'.toLowerCase().contains(t)).take(200).toList();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          key: const Key('cust-search'),
          autofocus: true,
          decoration: InputDecoration(prefixIcon: const Icon(Lucide.search), hintText: tr('Search customer name or mobile')),
          onChanged: (v) => setState(() => q = v),
        ),
      ),
      if (widget.allowAdd)
        ListTile(
          leading: Icon(Lucide.userPlus, color: AppColors.primary),
          title: Text(q.trim().isEmpty ? tr('Add new customer') : '${tr('Add')} "${q.trim()}"'),
          onTap: () async {
            final created = await addCustomerDialog(context, name: q.trim());
            if (created != null && context.mounted) Navigator.pop(context, created);
          },
        ),
      Flexible(
        child: ListView(shrinkWrap: true, children: [
          for (final c in list)
            ListTile(
              key: Key('cust-${c['id']}'),
              title: Text('${c['name']}'),
              subtitle: Text('${c['phone'] ?? ''}'),
              trailing: (widget.due['${c['id']}'] ?? 0) > 0.009
                  ? Text(sar(widget.due['${c['id']}']), style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600))
                  : null,
              onTap: () => Navigator.pop(context, c),
            ),
        ]),
      ),
    ]);
  }
}

/// pos-customer-add-dialog.tsx
Future<Map<String, dynamic>?> addCustomerDialog(BuildContext context, {String name = '', Map<String, dynamic>? editing}) async {
  final n = TextEditingController(text: editing?['name']?.toString() ?? name);
  final phone = TextEditingController(text: '${editing?['phone'] ?? ''}');
  final opening = TextEditingController(text: editing == null ? '' : '${editing['opening_due'] ?? ''}');
  final address = TextEditingController(text: '${editing?['address'] ?? ''}');
  final vat = TextEditingController(text: '${editing?['vat_number'] ?? ''}');
  final notes = TextEditingController(text: '${editing?['notes'] ?? ''}');
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => SheetDialog(
      icon: Icon(Lucide.userPlus, size: 19, color: AppColors.primary),
      title: Text(tr(editing == null ? 'Add customer' : 'Edit customer')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Labeled(tr('Customer name *'), child: TextField(key: const Key('nc-name'), controller: n, decoration: InputDecoration(hintText: tr('Full name')))),
          Labeled(tr('Mobile'), child: TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(hintText: '05xxxxxxxx'))),
          Labeled(tr('Address'), child: TextField(controller: address, decoration: InputDecoration(hintText: tr('Optional')))),
          Labeled(tr('Tax / VAT number'), child: TextField(controller: vat, decoration: InputDecoration(hintText: tr('Optional')))),
          _fieldHint('Used on B2B invoices (ZATCA)'),
          Labeled(tr('Opening balance (SAR)'), child: TextField(controller: opening, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: '0'))),
          _fieldHint('Previous due owed by customer'),
          Labeled(tr('Notes'), child: TextField(controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Optional')))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
        FilledButton(
          key: const Key('nc-save'),
          onPressed: () async {
            if (n.text.trim().isEmpty) return toast('Name is required', error: true);
            String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
            final payload = {
              'name': n.text.trim(), 'phone': t(phone), 'opening_due': double.tryParse(opening.text) ?? 0,
              'address': t(address), 'vat_number': t(vat), 'notes': t(notes),
            };
            try {
              final r = editing == null
                  ? await db.from('pos_customers').insert(payload).select().single()
                  : await db.from('pos_customers').update(payload).eq('id', editing['id']).select().single();
              toast(editing == null ? 'Customer added' : 'Customer updated');
              if (c.mounted) Navigator.pop(c, r);
            } catch (e) {
              toastError(e);
            }
          },
          child: Text(tr(editing == null ? 'Save customer' : 'Save')),
        ),
      ],
    ),
  );
}

Widget _fieldHint(String t) => Padding(padding: const EdgeInsets.only(top: 3), child: Text(tr(t), style: TextStyle(fontSize: 10.5, color: AppColors.muted)));
