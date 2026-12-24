// Read-only sale / purchase detail sheets (from pos-sale-details-dialog.tsx, purchase-details-dialog.tsx).
import 'package:flutter/material.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart' show rows, fetchAllRows;
import '../../core/format.dart';
import '../../core/rules.dart';
import '../../core/i18n.dart';
import '../../core/log.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../logic/money.dart';
import '../../ui/attachments.dart';
import '../../ui/widgets.dart';
import 'invoice.dart';
import 'pos_screen.dart';
import 'wh_data.dart';
import '../../core/num_input.dart';
import '../../logic/sale_math.dart';
import '../../data/books.dart';

double chargeableQty(Map it) {
  final q = toNum(it['qty']) - toNum(it['free_qty']);
  return q < 0 ? 0 : q.toDouble();
}

const _green = AppColors.success, _rose = AppColors.danger, _amber = AppColors.warning;
String _q(dynamic v) {
  final n = toNum(v);
  return n % 1 == 0 ? n.toStringAsFixed(0) : '$n';
}

/// Total on a tinted card at the top of a sale / purchase.
Widget _hero(String label, dynamic total, Color tone, List<Widget> under) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.alphaBlend(tone.withValues(alpha: .15), AppColors.card), Color.alphaBlend(tone.withValues(alpha: .05), AppColors.card)]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SmallCaps(label, color: tone),
        Text(sar(total), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -.6)),
        const SizedBox(height: 4),
        ...under
      ]),
    );

Widget _cell(String label, String value, {Color? color}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SmallCaps(label),
          const SizedBox(height: 2),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
        ]),
      ),
    );

/// Returns true when something was changed.
Future<bool> showSaleDetail(BuildContext context, String saleId, {bool edit = false}) async =>
    await showCardPopup<bool>(context, (_) => _SaleDetail(saleId, edit: edit)) == true;

class _SaleDetail extends StatefulWidget {
  final String id;
  final bool edit;
  const _SaleDetail(this.id, {this.edit = false});
  @override
  State<_SaleDetail> createState() => _SaleDetailState();
}

class _SaleDetailState extends State<_SaleDetail> {
  Map<String, dynamic>? sale;
  List<Map<String, dynamic>> audit = [];
  String entered = '—';
  Object? error;
  bool editing = false, saving = false, busy = false, changed = false;

  // ---- draft
  List<Map<String, dynamic>> items = [];
  Map<String, dynamic> who = {};
  final discount = TextEditingController(),
      paid = TextEditingController(),
      notes = TextEditingController(),
      name = TextEditingController(),
      mobile = TextEditingController(),
      find = TextEditingController();
  String method = 'cash';
  List<Map<String, dynamic>>? products;
  int fk = 0;

  /// Due already removed from this invoice by earlier sales returns; null until it is known.
  double? returned;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (widget.edit && mounted && sale != null) _startEdit();
    });
  }

  @override
  void dispose() {
    for (final c in [discount, paid, notes, name, mobile, find]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<double> _loadReturned() async => returnedDue(rows(await db.from('sales_returns').select('return_value,refund_amount').eq('sale_id', widget.id)));

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        db.from('shop_sales').select().eq('id', widget.id).maybeSingle(),
        profileNames(),
      ]);
      final s = r[0] as Map<String, dynamic>?;
      if (s == null) throw Exception(tr('Sale not found'));
      safeSet(() {
        sale = s;
        entered = (r[1] as Map<String, String>)['${s['created_by']}'] ?? '—';
      });
    } catch (e) {
      safeSet(() => error = e);
      return;
    }
    db
        .from('pos_sale_edits')
        .select('id,changed_at,diff')
        .eq('sale_id', widget.id)
        .order('changed_at', ascending: false)
        .then((r) => safeSet(() => audit = rows(r)), onError: (Object e, StackTrace st) => logError('sale audit', e, st));
    _loadReturned().then((v) => safeSet(() => returned = v), onError: (Object e, StackTrace st) => logError('sale returned due', e, st));
  }

  Future<void> _startEdit() async {
    final sd = await salesDeliveryPerms();
    if (!sd.can('allow_invoice_edit')) return toast('You do not have permission to edit invoices.', error: true);
    final s = sale!;
    String n(dynamic v) => toNum(v) == 0 ? '' : _q(v);
    safeSet(() {
      items = [for (final it in (s['items'] as List? ?? [])) Map<String, dynamic>.from(it as Map)];
      who = {'id': s['customer_id']};
      name.text = '${s['customer_name'] ?? ''}';
      mobile.text = '${s['customer_mobile'] ?? ''}';
      discount.text = n(s['discount']);
      paid.text = n(s['paid_amount']);
      notes.text = '${s['notes'] ?? ''}';
      method = '${s['payment_method'] ?? 'cash'}';
      find.clear();
      fk++;
      editing = true;
    });
    if (products != null) return;
    try {
      final r = await fetchAllRows(
          () => db.from('shop_products_safe').select('id,name,barcode,price,purchase_price,stock,image_url').eq('is_deleted', false).order('name').order('id'));
      safeSet(() => products = rows(r));
    } catch (e) {
      toastError(e);
    }
  }

  ({double subtotal, double tax, double total}) get totals {
    final l = editing ? items : (sale!['items'] as List? ?? []).cast<Map>();
    final t = saleTotals([for (final x in l) (qty: toNum(x['qty']), free: toNum(x['free_qty']), price: toNum(x['price']))],
        editing ? parseNum(discount.text) ?? 0 : toNum(sale!['discount']));
    return (subtotal: t.subtotal, tax: t.vat, total: t.total);
  }

  void _add(Map p) {
    final i = items.indexWhere((x) => x['product_id'] == p['id']);
    setState(() {
      if (i >= 0) {
        items[i]['qty'] = toNum(items[i]['qty']) + 1;
      } else {
        items.add(
            {'product_id': p['id'], 'name': p['name'], 'qty': 1, 'price': toNum(p['price']), 'cost': toNum(p['purchase_price']), 'image_url': p['image_url']});
      }
      find.clear();
      fk++;
    });
  }

  Future<void> _save() async {
    if (items.isEmpty) return toast('Add at least one item', error: true);
    final o = sale!, t = totals;
    final double paidV, discV;
    try {
      paidV = needNum(paid.text, tr('Paid amount'));
      discV = needNum(discount.text, tr('Discount'));
      if (discV > t.subtotal) throw const InputError('The discount is more than the bill');
      if (items.any((i) => !(toNum(i['qty']) > 0))) throw const InputError('Every line needs a quantity');
    } on InputError catch (e) {
      return toastError(e);
    }
    if (paidTooMuch(paidV, t.total)) {
      return toast('Paid is more than the invoice total. Enter the invoice total and record the extra as a customer advance payment.', error: true);
    }
    setState(() => saving = true);
    String? txt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final diff = <String, dynamic>{};
    void cmp(String f, dynamic v) {
      if ('${o[f] ?? ''}' != '${v ?? ''}' && !(v is num && toNum(o[f]) == v)) diff[f] = {'from': o[f], 'to': v};
    }

    cmp('customer_id', who['id']);
    cmp('customer_name', txt(name));
    cmp('customer_mobile', txt(mobile));
    cmp('payment_method', method);
    cmp('paid_amount', paidV);
    cmp('notes', txt(notes));
    cmp('discount', discV);
    final oItems = (o['items'] as List? ?? []).cast<Map>();
    String key(Map i) => '${i['product_id'] ?? i['name']}';
    final oIds = oItems.map(key).toSet(), nIds = items.map(key).toSet();
    if (oItems.length != items.length ||
        oItems.asMap().entries.any((e) =>
            toNum(e.value['qty']) != toNum(items[e.key]['qty']) ||
            toNum(e.value['price']) != toNum(items[e.key]['price']) ||
            key(e.value) != key(items[e.key]))) {
      diff['items'] = {
        'from': {'count': oItems.length, 'total': toNum(o['total'])},
        'to': {
          'count': items.length,
          'total': t.total,
          'added': items.where((i) => !oIds.contains(key(i))).map((i) => i['name']).toList(),
          'removed': oItems.where((i) => !nIds.contains(key(i))).map((i) => i['name']).toList()
        },
      };
    }
    if (toNum(o['total']) != t.total) diff['total'] = {'from': toNum(o['total']), 'to': t.total};
    try {
      // Saving without this number would bring back due that a return already removed.
      final due = editedDue(t.total, paidV, returned ??= await _loadReturned());
      await Books.sales.change(o['id'], {
        'customer_id': who['id'],
        'customer_name': txt(name) ?? 'Walk-in',
        'customer_mobile': txt(mobile),
        'items': items,
        'subtotal': t.subtotal,
        'tax': t.tax,
        'total': t.total,
        'discount': discV,
        'paid_amount': paidV,
        'due_amount': due,
        'payment_method': method,
        'payment_breakdown': {method: paidV},
        'notes': txt(notes),
        'edit_count': toNum(o['edit_count']).toInt() + 1,
      });
      if (diff.isNotEmpty) await db.from('pos_sale_edits').insert({'sale_id': o['id'], 'diff': diff, 'note': 'Edited'});
      toast('Sale updated');
      changed = true;
      safeSet(() => editing = false);
      await _load();
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => saving = false);
  }

  Future<void> _send(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Widget _customer() {
    if (!editing) {
      final m = '${sale!['customer_mobile'] ?? ''}';
      return BoxCard(title: 'Customer', children: [
        Text('${sale!['customer_name'] ?? tr('Walk-in Customer')}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        if (m.isNotEmpty) Text(m, style: TextStyle(fontSize: 12, color: AppColors.muted)),
      ]);
    }
    return BoxCard(title: 'Customer', children: [
      OutlinedButton.icon(
        onPressed: () async {
          final c = await pickCustomer(context);
          if (c == null) return;
          safeSet(() {
            who = c;
            name.text = '${c['name']}';
            mobile.text = '${c['phone'] ?? ''}';
          });
        },
        icon: const Icon(Lucide.users, size: 16),
        label: Text(tr(who['id'] == null ? 'Select customer' : 'Change customer')),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: name, decoration: InputDecoration(hintText: tr('Customer name')))),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: mobile, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: tr('Mobile')))),
      ]),
    ]);
  }

  Widget _finder() {
    final q = find.text.trim().toLowerCase();
    final words = q.split(RegExp(r'\s+'));
    final hits = q.isEmpty || products == null
        ? const <Map<String, dynamic>>[]
        : products!.where((p) => words.every((w) => '${p['name']} ${p['barcode'] ?? ''}'.toLowerCase().contains(w))).take(40).toList();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: .03),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primary.withValues(alpha: .3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: find,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 15), hintText: tr('Add product — search by name or barcode…'))),
        if (q.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(top: 8), children: [
              if (products == null || hits.isEmpty)
                Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(tr(products == null ? 'Loading…' : 'No products found'),
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted))),
              for (final p in hits)
                InkWell(
                  onTap: () => _add(p),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    child: Row(children: [
                      Icon(Lucide.package, size: 14, color: AppColors.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                          Text('${sar(p['price'])} · ${tr('Stock')} ${_q(p['stock'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      Icon(Lucide.plus, size: 15, color: AppColors.primary),
                    ]),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }

  Widget _item(int i, Map it) {
    final free = toNum(it['free_qty']);
    final title =
        Text('${it['name']}', maxLines: editing ? 1 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500));
    final box = BoxDecoration(border: Border(top: BorderSide(color: AppColors.border)));
    if (!editing) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: box,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              title,
              Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                if (free > 0) ...[
                  TextSpan(text: '${tr('Qty')} ${_q(it['qty'])} · '),
                  TextSpan(text: '${tr('Free')} ${_q(free)}', style: const TextStyle(fontWeight: FontWeight.w600, color: _green)),
                  TextSpan(text: ' · ${tr('Chargeable')} ${_q(chargeableQty(it))} × ${sar(it['price'])}'),
                ] else
                  TextSpan(text: '${_q(it['qty'])} × ${sar(it['price'])}'),
              ])),
            ]),
          ),
          const SizedBox(width: 8),
          Text(sar(chargeableQty(it) * toNum(it['price'])), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ]),
      );
    }
    void step(num by) => setState(() {
          final n = toNum(it['qty']) + by;
          n <= 0 ? items.removeAt(i) : it['qty'] = n;
          fk++;
        });
    Widget b(IconData ic, VoidCallback f) => InkWell(onTap: f, child: SizedBox(width: 30, height: 34, child: Icon(ic, size: 13)));
    const pad = EdgeInsets.symmetric(horizontal: 4, vertical: 8);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: box,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        title,
        const SizedBox(height: 6),
        Row(children: [
          Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              b(Lucide.minus, () => step(-1)),
              SizedBox(
                width: 44,
                child: TextFormField(
                  key: ValueKey('q-$i-$fk'),
                  initialValue: _q(it['qty']),
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numInput,
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                      filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: pad),
                  onChanged: (v) => setState(() => it['qty'] = parseNum(v) ?? 0),
                ),
              ),
              b(Lucide.plus, () => step(1)),
            ]),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              key: ValueKey('p-$i-$fk'),
              initialValue: _q(it['price']),
              textAlign: TextAlign.right,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: numInput,
              style: const TextStyle(fontSize: 14),
              decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9)),
              onChanged: (v) => setState(() => it['price'] = parseNum(v) ?? 0),
            ),
          ),
          IconButton(
              tooltip: tr('Delete'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Lucide.trash2, size: 15, color: _rose),
              onPressed: () => setState(() {
                    items.removeAt(i);
                    fk++;
                  })),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = sale;
    if (s == null) {
      return CardPopup(title: Text(tr('Sale')), children: [error == null ? const SizedBox(height: 140, child: Loading()) : ErrorView(error!)]);
    }
    final t = totals;
    final paidV = editing ? parseNum(paid.text) ?? 0 : toNum(s['paid_amount']).toDouble();
    final dueV = editing ? editedDue(t.total, paidV, returned ?? 0) : toNum(s['due_amount']).toDouble();
    final st = '${s['status']}';
    final list = editing ? items : (s['items'] as List? ?? []).cast<Map>();
    const money = TextInputType.numberWithOptions(decimal: true);
    const methods = {'cash': 'Cash', 'pos': 'POS', 'bank': 'Bank', 'due': 'Due (credit)', 'mixed': 'Mixed'};
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) Navigator.pop(context, changed);
      },
      child: CardPopup(
        title: Row(children: [
          Flexible(child: Text('${tr('Sale')} #${s['invoice_number'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          if (st == 'partially_returned') const TonePill('Partial Return', _amber, filled: true, icon: Lucide.undo2),
          if (st == 'fully_returned') const TonePill('Fully Returned', _rose, filled: true, icon: Lucide.undo2),
          if (toNum(s['edit_count']) > 0 && !st.endsWith('returned'))
            TonePill('${tr('Edited')} ${_q(s['edit_count'])}x', AppColors.muted, filled: true, icon: Lucide.history),
        ]),
        footer: editing
            ? Row(children: [
                Expanded(
                    child:
                        OutlinedButton.icon(onPressed: () => setState(() => editing = false), icon: const Icon(Lucide.x, size: 16), label: Text(tr('Cancel')))),
                const SizedBox(width: 8),
                Expanded(
                    child: FilledButton.icon(
                        key: const Key('sale-edit-save'),
                        onPressed: saving ? null : _save,
                        icon: const Icon(Lucide.save, size: 16),
                        label: Text(tr(saving ? 'Saving…' : 'Save changes')))),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  if (AppSession.instance.access!.can('wholesale.sale.edit') && st != 'cancelled') ...[
                    Expanded(
                        child: OutlinedButton.icon(
                            key: const Key('sale-edit'), onPressed: _startEdit, icon: const Icon(Lucide.pencil, size: 16), label: Text(tr('Edit')))),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                      child: FilledButton.icon(
                          key: const Key('sale-invoice'),
                          onPressed: busy ? null : () => _send(() => shareSaleInvoice(context, widget.id)),
                          icon: const Icon(Lucide.printer, size: 16),
                          label: Text(tr('Invoice')))),
                ]),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: AppColors.success.withValues(alpha: .1),
                      foregroundColor: AppColors.success,
                      side: BorderSide(color: AppColors.success.withValues(alpha: .4))),
                  onPressed: busy ? null : () => _send(() => sendSaleInvoiceToWhatsApp(context, widget.id, 'image')),
                  icon: const Icon(Lucide.messageCircle, size: 18),
                  label: Text(tr('Share WhatsApp'), style: const TextStyle(fontSize: 16)),
                ),
              ]),
        children: [
          _hero('Total', t.total, AppColors.primary, [
            Text(fmtDateTime(s['created_at']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
              TextSpan(text: '${tr('Entered by')}: '),
              TextSpan(text: entered, style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground))
            ])),
          ]),
          _customer(),
          if (editing) _finder(),
          BoxCard(padding: EdgeInsets.zero, children: [
            const Padding(padding: EdgeInsets.fromLTRB(12, 9, 12, 8), child: SmallCaps('Items')),
            for (final (i, it) in list.indexed) _item(i, it),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            _cell('Subtotal', sar(t.subtotal)),
            const SizedBox(width: 8),
            _cell('Paid', sar(paidV), color: _green),
            const SizedBox(width: 8),
            _cell('Due', sar(dueV), color: dueV > 0 ? _rose : null),
          ]),
          if (editing) ...[
            Row(children: [
              Expanded(
                  child: Labeled(tr('Discount'),
                      child: TextField(
                          controller: discount,
                          keyboardType: money,
                          inputFormatters: numInput,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(hintText: '0')))),
              const SizedBox(width: 8),
              Expanded(
                  child: Labeled(tr('Paid amount'),
                      child: TextField(
                          controller: paid,
                          keyboardType: money,
                          inputFormatters: numInput,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(hintText: '0')))),
            ]),
            Labeled(
              tr('Method'),
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                icon: const Icon(Lucide.chevronDown, size: 16),
                initialValue: method,
                items: [
                  for (final m in {...methods.keys, method}) DropdownMenuItem(value: m, child: Text(tr(methods[m] ?? m)))
                ],
                onChanged: (v) => setState(() => method = v ?? 'cash'),
              ),
            ),
            const SizedBox(height: 8),
            TextField(controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Notes'))),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                  color: (dueV > 0 ? _rose : _green).withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: (dueV > 0 ? _rose : _green).withValues(alpha: .35))),
              child: DefaultTextStyle.merge(
                style: TextStyle(fontSize: 12, color: dueV > 0 ? _rose : _green),
                child:
                    Row(children: [Expanded(child: Text(tr('New due for this sale'))), Text(sar(dueV), style: const TextStyle(fontWeight: FontWeight.w700))]),
              ),
            ),
          ] else if ('${s['notes'] ?? ''}'.isNotEmpty)
            BoxCard(title: 'Notes', soft: true, children: [Text('${s['notes']}', style: const TextStyle(fontSize: 14))]),
          if (audit.isNotEmpty)
            BoxCard(title: 'Edit history', icon: Lucide.history, soft: true, children: [
              for (final e in audit)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(fmtDateTime(e['changed_at']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    if (e['diff'] is Map)
                      for (final d in (e['diff'] as Map).entries)
                        Text.rich(
                          TextSpan(style: const TextStyle(fontSize: 12), children: [
                            TextSpan(text: '${tr(historyFieldLabel('${d.key}'))}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                            TextSpan(text: _short(d.value is Map ? d.value['from'] : null), style: TextStyle(color: AppColors.muted)),
                            TextSpan(text: ' → ${_short(d.value is Map ? d.value['to'] : d.value)}'),
                          ]),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                  ]),
                ),
            ]),
        ],
      ),
    );
  }

  /// The items change is stored as {count, total, …}; show it as words.
  static String _short(dynamic v) => v == null
      ? '—'
      : v is Map
          ? '${v['count']} ${tr('items')} · ${sar(v['total'])}'
          : '$v';
}

/// Returns true when the purchase was edited or deleted.
Future<bool> showPurchaseDetail(BuildContext context, String purchaseId) async =>
    await showCardPopup<bool>(context, (_) => _PurchaseDetail(purchaseId)) == true;

class _PurchaseDetail extends StatefulWidget {
  final String id;
  const _PurchaseDetail(this.id);
  @override
  State<_PurchaseDetail> createState() => _PurchaseDetailState();
}

class _PurchaseDetailState extends State<_PurchaseDetail> {
  bool changed = false, busy = false;
  late Future<(Map<String, dynamic>?, Map<String, String>)> f = _load();

  Future<(Map<String, dynamic>?, Map<String, String>)> _load() async =>
      (await db.from('shop_purchases').select().eq('id', widget.id).maybeSingle(), await profileNames());

  Future<void> _delete(Map<String, dynamic> p) async {
    if (!await confirm(context, 'Delete purchase?',
        message: 'This will move the purchase to Recycle Bin and reverse the stock movement. You can restore it later.',
        ok: 'Move to Bin',
        details: [
          ('Invoice', '#${p['invoice_number'] ?? ''}'),
          ('Supplier', '${p['supplier_name'] ?? '—'}'),
          ('Amount', sar(p['total'])),
          ('Date', fmtDate(p['created_at'])),
        ])) {
      return;
    }
    safeSet(() => busy = true);
    try {
      await softDelete('shop_purchases', widget.id);
      toast('Moved to Recycle Bin — stock restored');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
      safeSet(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (done, _) {
          if (!done) Navigator.pop(context, changed);
        },
        child: FutureBuilder<(Map<String, dynamic>?, Map<String, String>)>(
          future: f,
          builder: (c, s) {
            final p = s.data?.$1;
            final title = Row(children: [
              const Icon(Lucide.truck, size: 16, color: AppColors.warning),
              const SizedBox(width: 8),
              Flexible(child: Text('${tr('Purchase')}${p == null ? '' : ' #${p['invoice_number'] ?? ''}'}', maxLines: 1, overflow: TextOverflow.ellipsis))
            ]);
            if (p == null)
              return CardPopup(title: title, children: [
                s.hasError
                    ? ErrorView(s.error!)
                    : s.hasData
                        ? EmptyState('Not found')
                        : const SizedBox(height: 140, child: Loading())
              ]);
            final items = (p['items'] as List? ?? []).cast<Map>();
            final line = BoxDecoration(border: Border(top: BorderSide(color: AppColors.border)));
            Widget meta(String k, String v, {String? sub, bool first = false, IconData? icon}) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: first ? null : line,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child:
                            Text(tr(k).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .4, fontWeight: FontWeight.w500, color: AppColors.muted))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          if (icon != null) ...[Icon(icon, size: 14), const SizedBox(width: 4)],
                          Flexible(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)))
                        ]),
                        if (sub != null) Text(sub, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                  ]),
                );
            Widget foot(String k, String v, {bool bold = false}) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                      color: bold ? const Color(0x1AF59E0B) : AppColors.soft.withValues(alpha: .3), border: Border(top: BorderSide(color: AppColors.border))),
                  child: Row(children: [
                    Expanded(
                        child: Text(tr(k),
                            style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w600 : FontWeight.w400, color: bold ? null : AppColors.muted))),
                    Text(v, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w600 : FontWeight.w400))
                  ]),
                );
            final mobile = '${p['supplier_mobile'] ?? ''}';
            return CardPopup(
              title: title,
              footer: Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, changed), child: Text(tr('Close')))),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('purchase-edit'),
                    onPressed: busy
                        ? null
                        : () async {
                            if (!await openPos(context, 'purchase', editId: widget.id)) return;
                            changed = true;
                            safeSet(() => f = _load());
                          },
                    icon: const Icon(Lucide.pencil, size: 14),
                    label: Text(tr('Edit')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                    child: FilledButton.icon(
                        style: solidButton(AppColors.danger),
                        onPressed: busy ? null : () => _delete(p),
                        icon: const Icon(Lucide.trash2, size: 14),
                        label: Text(tr('Delete')))),
              ]),
              children: [
                _hero('Total Purchase', p['total'], _amber, [
                  Wrap(spacing: 12, runSpacing: 4, children: [
                    for (final (ic, t) in [
                      (Lucide.calendarDays, fmtDateTime(p['created_at'])),
                      (Lucide.hash, '${tr('Invoice')} #${p['invoice_number'] ?? ''}')
                    ])
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(ic, size: 12, color: AppColors.muted),
                        const SizedBox(width: 4),
                        Text(t, style: TextStyle(fontSize: 12, color: AppColors.muted))
                      ]),
                  ]),
                ]),
                BoxCard(padding: EdgeInsets.zero, children: [
                  meta('Supplier', '${p['supplier_name'] ?? '—'}', sub: mobile.isEmpty ? null : mobile, first: true),
                  meta('Invoice / Memo #', '#${p['invoice_number'] ?? '—'}'),
                  if (p['memo_date'] != null) meta('Invoice Date', fmtDate(p['memo_date'])),
                  meta('Created By', s.data!.$2['${p['created_by']}'] ?? '—', icon: Lucide.user),
                  if (p['txn_date'] != null) meta('Entry Date', fmtDate(p['txn_date'])),
                ]),
                BoxCard(padding: EdgeInsets.zero, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
                    child: Row(children: [
                      const Expanded(child: SmallCaps('Purchased Products')),
                      Text('${items.length} ${tr(items.length == 1 ? 'item' : 'items')}', style: TextStyle(fontSize: 12, color: AppColors.muted))
                    ]),
                  ),
                  for (final it in items)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: line,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Expanded(
                              child: Text('${it['name']}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                          const SizedBox(width: 8),
                          Text(sar(toNum(it['qty']) * toNum(it['price'])), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        ]),
                        Text('${tr('Qty')} ${_q(it['qty'])} × ${sar(it['price'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                  foot('Total Quantity', _q(items.fold<num>(0, (a, it) => a + toNum(it['qty'])))),
                  foot('Subtotal', sar(p['subtotal'])),
                  if (toNum(p['tax']) > 0) foot('Tax', sar(p['tax'])),
                  foot('Grand Total', sar(p['total']), bold: true),
                ]),
                if ('${p['notes'] ?? ''}'.isNotEmpty)
                  BoxCard(title: 'Notes', icon: Lucide.fileText, soft: true, children: [Text('${p['notes']}', style: const TextStyle(fontSize: 14))]),
                AttachmentView(p['attachment_url']?.toString()),
              ],
            );
          },
        ),
      );
}
