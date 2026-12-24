import 'dart:convert';
// Port of src/components/transaction-dialog.tsx (New sale / New purchase / Edit purchase).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/scanner.dart';
import '../../logic/money.dart';
import '../../ui/widgets.dart';
import 'invoice.dart';
import 'wh_data.dart';
import '../../core/num_input.dart';
import '../../logic/sale_math.dart';
import '../../ui/unsaved.dart';
import '../../core/log.dart';
import '../../data/books.dart';

class PosLine {
  String productId, name;
  double qty, price, cost;
  double freeQty;
  String? imageUrl;
  double? stock;
  PosLine(this.productId, this.name, this.qty, this.price, {this.cost = 0, this.freeQty = 0, this.imageUrl, this.stock});
  double get paidQty => (qty - freeQty) < 0 ? 0 : qty - freeQty;
  Map<String, dynamic> toJson() => {
        'product_id': productId,
        'name': name,
        'qty': qty,
        if (freeQty > 0) 'free_qty': freeQty,
        'price': price,
        'cost': cost,
        'image_url': imageUrl,
        if (stock != null) 'stock': stock,
      };
}

Future<bool> openPos(BuildContext context, String kind, {String? editId, Map<String, dynamic>? initial}) async =>
    await pushSheet<bool>(context, (_) => PosScreen(kind: kind, editId: editId, initial: initial)) == true;

class PosScreen extends StatefulWidget {
  final String kind; // sale | purchase
  final String? editId;
  final Map<String, dynamic>? initial; // partyName, partyMobile, items, orderId, notes
  const PosScreen({super.key, required this.kind, this.editId, this.initial});
  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  bool get sale => widget.kind == 'sale';
  bool get isEdit => widget.editId != null && !sale;
  SdPerms? sd;
  final lines = <PosLine>[];
  final search = TextEditingController();
  final party = TextEditingController(), mobile = TextEditingController(), notes = TextEditingController();
  final paid = TextEditingController(), discountC = TextEditingController();
  Map<String, dynamic>? customer;
  PosBalance? balance;
  String method = 'cash';
  String? attachmentUrl, memoDate, invoiceNumber;
  List<Map<String, dynamic>> products = [];
  List<Map<String, dynamic>> suppliers = [];
  bool loading = false, more = true, saving = false;
  int page = 0;
  Timer? _deb;
  String stockMode = 'allow_negative';

  SaleTotals get _totals => saleTotals([for (final l in lines) (qty: l.qty, free: l.freeQty, price: l.price)], discount);
  double get subtotal => _totals.subtotal;
  double get discount => sale ? parseNum(discountC.text) ?? 0 : 0;
  double get total => _totals.total;
  double get vatPortion => _totals.vat;
  double get paidAmount => sale ? parseNum(paid.text) ?? 0 : 0;
  double get dueAmount => sale ? editedDue(total, paidAmount, 0) : 0;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      party.text = '${i['partyName'] ?? ''}';
      mobile.text = '${i['partyMobile'] ?? ''}';
      notes.text = '${i['notes'] ?? ''}';
      if (i['customer'] is Map<String, dynamic>) {
        customer = i['customer'] as Map<String, dynamic>;
        fetchCustomerBalance('${customer!['id']}').then((b) => safeSet(() => balance = b), onError: (Object e) => toastError(e));
      }
      for (final it in (i['items'] as List? ?? [])) {
        lines.add(PosLine('${it['product_id']}', '${it['name']}', toNum(it['qty']).toDouble(), toNum(it['price']).toDouble()));
      }
    }
    salesDeliveryPerms().then((s) => safeSet(() => sd = s));
    db.from('app_settings').select('stock_validation_mode').eq('id', 1).maybeSingle().then((r) {
      if (r?['stock_validation_mode'] != null) stockMode = '${r!['stock_validation_mode']}';
    });
    if (!sale) {
      db
          .from('parties')
          .select('id,name,phone')
          .eq('is_deleted', false)
          .inFilter('party_type', ['supplier', 'mixed'])
          .order('name')
          .then((r) => safeSet(() => suppliers = rows(r)));
    }
    if (isEdit) _loadEdit();
    for (final c in [paid, discountC]) {
      c.addListener(() => setState(() {}));
    }
    _loadPage(reset: true);
  }

  Future<void> _loadEdit() async {
    final r = await db.from('shop_purchases').select().eq('id', widget.editId!).maybeSingle();
    if (r == null || !mounted) return;
    setState(() {
      invoiceNumber = '${r['invoice_number'] ?? ''}';
      party.text = '${r['supplier_name'] ?? ''}';
      mobile.text = '${r['supplier_mobile'] ?? ''}';
      notes.text = '${r['notes'] ?? ''}';
      attachmentUrl = r['attachment_url']?.toString();
      memoDate = r['memo_date'] == null ? null : '${r['memo_date']}'.substring(0, 10);
      lines.clear();
      for (final it in (r['items'] as List? ?? [])) {
        final pid = '${it['product_id'] ?? it['id'] ?? ''}';
        if (pid.isEmpty) continue;
        lines.add(PosLine(pid, '${it['name'] ?? ''}', toNum(it['qty']).toDouble(), toNum(it['price']).toDouble(),
            cost: toNum(it['cost'] ?? it['price']).toDouble(),
            imageUrl: it['image_url']?.toString(),
            stock: it['stock'] is num ? (it['stock'] as num).toDouble() : null));
      }
    });
  }

  String? _firstCart;
  int _turn = 0;
  Future<void> _loadPage({bool reset = false}) async {
    if (loading && !reset) return;
    final turn = ++_turn; // only the answer to the last search is shown
    if (reset) {
      page = 0;
      more = true;
      products = [];
    }
    if (!more) return;
    setState(() => loading = true);
    try {
      final term = search.text.trim();
      if (term.isNotEmpty) {
        final safe = searchTerm(term);
        final r = await db
            .from('shop_products_safe')
            .select(productCols)
            .eq('is_deleted', false)
            .neq('is_active', false)
            .or('name.ilike.%$safe%,barcode.ilike.%$safe%,item_code.ilike.%$safe%')
            .order('name')
            .limit(60);
        if (turn != _turn) return;
        products = rows(r);
        more = false;
      } else {
        final r = rows(await db
            .from('shop_products_safe')
            .select(productCols)
            .eq('is_deleted', false)
            .neq('is_active', false)
            .order('name')
            .order('id')
            .range(page * 30, page * 30 + 29));
        if (turn != _turn) return;
        final seen = products.map((p) => p['id']).toSet();
        products.addAll(r.where((p) => !seen.contains(p['id'])));
        more = r.length == 30;
        page++;
      }
    } catch (e) {
      if (turn == _turn) toastError(e);
    }
    if (mounted && turn == _turn) setState(() => loading = false);
  }

  void _addOrInc(Map<String, dynamic> p) {
    setState(() {
      final ex = lines.where((l) => l.productId == p['id']).firstOrNull;
      if (ex != null) {
        ex.qty += 1;
        ex.stock = toNum(p['stock']).toDouble();
      } else {
        lines.add(PosLine(
            '${p['id']}', '${p['name']}', 1, toNum(sale ? p['price'] : (toNum(p['purchase_price']) != 0 ? p['purchase_price'] : p['price'])).toDouble(),
            cost: toNum(p['purchase_price']).toDouble(), imageUrl: p['image_url']?.toString(), stock: toNum(p['stock']).toDouble()));
      }
    });
  }

  void _setQty(String id, double q) => setState(() {
        for (final l in lines) {
          if (l.productId == id) {
            l.qty = q;
            if (l.freeQty > q) l.freeQty = q;
          }
        }
        lines.removeWhere((l) => l.qty <= 0);
      });

  Future<void> _quickAdd(String text) async {
    final name = TextEditingController(text: text), price = TextEditingController(), cost = TextEditingController();
    const money = TextInputType.numberWithOptions(decimal: true);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => SheetDialog(
        icon: const Icon(Lucide.plus, size: 17, color: AppColors.success),
        title: Text(tr('Add new product')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Create a product and add it to the cart. You can edit full details later.'), style: TextStyle(fontSize: 13, color: AppColors.muted)),
            Labeled(tr('Product name *'), child: TextField(controller: name)),
            Row(children: [
              Expanded(
                  child: Labeled(tr('Sale price'),
                      child:
                          TextField(controller: price, keyboardType: money, inputFormatters: numInput, decoration: const InputDecoration(hintText: '0.00')))),
              const SizedBox(width: 8),
              Expanded(
                  child: Labeled(tr('Purchase cost'),
                      child: TextField(controller: cost, keyboardType: money, inputFormatters: numInput, decoration: const InputDecoration(hintText: '0.00')))),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(
              style: solidButton(AppColors.success),
              onPressed: () => name.text.trim().isEmpty ? null : Navigator.pop(c, true),
              child: Text(tr('Create & Add'))),
        ],
      ),
    );
    if (ok != true) return;
    final n = name.text.trim();
    try {
      var p = rows(await db.from('shop_products_safe').select(productCols).ilike('name', n).eq('is_deleted', false).limit(1)).firstOrNull;
      if (p != null) {
        toast('Product already exists — added to cart');
      } else {
        final r = await db
            .from('shop_products')
            .insert({
              'name': n,
              'price': needNum(price.text, tr('Sale price')),
              'purchase_price': needNum(cost.text, tr('Purchase price')),
              'stock': 0,
              'tax_rate': 15,
              'is_visible': true,
              'show_stock': true,
              'created_by': AppSession.instance.user!.id,
            })
            .select('id')
            .single();
        p = await db.from('shop_products_safe').select(productCols).eq('id', r['id']).single();
        toast('Product added');
      }
      _addOrInc(p);
      search.clear();
      _loadPage(reset: true);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null) return;
    final p = await lookupScannedProduct(code);
    if (p == null) {
      toast('No product matches this barcode', error: true);
      return;
    }
    _addOrInc(p);
    toast('${p['name']} · ${tr('Qty')}: ${_n(lines.firstWhere((l) => l.productId == p['id']).qty)}');
  }

  Future<void> _complete(String action) async {
    if (lines.isEmpty || saving) return;
    if (sale) {
      final off = lines.where((l) => l.stock != null && l.stock! - l.qty < 0).toList();
      if (off.isNotEmpty) {
        if (stockMode == 'block') {
          final go = await confirm(context, 'Low stock warning',
              message: off.map((l) => '${l.name}: ${tr('stock')} ${num2(l.stock)}, ${tr('qty')} ${num2(l.qty)}').join('\n'),
              ok: 'Continue',
              tone: ConfirmTone.warning);
          if (!go) return;
        } else {
          toast('${tr('Insufficient stock for')} ${off.length} ${tr(off.length > 1 ? 'items' : 'item')}. ${tr('Continuing — negative stock is allowed.')}');
        }
      }
    }
    safeSet(() => saving = true);
    try {
      var active = customer;
      if (sale && active == null && widget.initial?['orderId'] != null) active = await _ensureCustomerForOrder();
      if (sale && active == null) throw Exception('Please select customer first');
      final effName = (active?['name'] ?? party.text.trim()).toString();
      if (!sale && effName.isEmpty) throw Exception('Supplier name required');
      if (sale && paidTooMuch(paidAmount, total)) {
        throw Exception(tr('Paid is more than the invoice total. Enter the invoice total and record the extra as a customer advance payment.'));
      }
      if (sale) {
        needNum(discountC.text, tr('Discount'));
        needNum(paid.text, tr('Paid amount'));
        if (discount > subtotal) throw const InputError('The discount is more than the bill');
      }
      final s = sd;
      if (s == null) throw const InputError('Your permissions are still loading. Try again in a moment.');
      if (sale && s.restricted) {
        if (widget.editId != null && !s.can('allow_invoice_edit')) throw Exception('Invoice edit is not allowed for your account');
        if (subtotal > 0 && discount / subtotal * 100 > s.maxDiscount + 0.0001) throw Exception('${tr('Maximum allowed discount is')} ${s.maxDiscount}%');
        if (!s.can('allow_free_products') && lines.any((l) => !(l.price > 0))) throw Exception('Free products are not allowed for your account');
        if (!s.can('allow_credit_sale') && total - paidAmount > 0.009) throw Exception('Credit / due sale is not allowed for your account');
      }
      final payload = <String, dynamic>{
        'items': [for (final l in lines) l.toJson()],
        'subtotal': subtotal,
        'tax': vatPortion,
        'total': total,
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      };
      if (sale) {
        payload.addAll({
          'customer_name': effName,
          'customer_mobile': ((active?['phone'] ?? mobile.text).toString().trim().isEmpty) ? null : (active?['phone'] ?? mobile.text).toString().trim(),
          'discount': discount,
          'customer_id': active!['id'],
          'paid_amount': paidAmount,
          'due_amount': dueAmount,
          'payment_method': method == 'mixed' ? 'mixed' : (paidAmount >= total ? method : (paidAmount > 0 ? 'mixed' : 'due')),
          'payment_breakdown': {method: paidAmount},
          if (widget.initial?['orderId'] != null) 'order_id': widget.initial!['orderId'],
        });
      } else {
        payload.addAll({
          'supplier_name': effName,
          'supplier_mobile': mobile.text.trim().isEmpty ? null : mobile.text.trim(),
          'memo_date': memoDate,
          if (attachmentUrl != null) 'attachment_url': attachmentUrl,
        });
      }
      final book = sale ? Books.sales : Books.purchases;
      final row = isEdit ? await book.changeGet(widget.editId, payload) : await book.addGet(payload);
      if (sale && widget.initial?['orderId'] != null) {
        // The sale is saved already: a problem here must not look like a failed sale.
        try {
          await mustChange(db.from('shop_orders').update({'status': 'delivered'}).eq('id', widget.initial!['orderId']));
        } catch (e, st) {
          logError('pos_screen:order', e, st);
          toast('The sale is saved, but the website order is still open. Mark it as delivered in Orders.', error: true);
        }
      }
      toast(isEdit ? 'Purchase updated' : (sale ? 'Sale completed' : 'Purchase completed'));
      if (!mounted) return;
      final page = Navigator.of(context, rootNavigator: true).context; // this form is gone by the time the invoice is ready
      Navigator.pop(context, true);
      if (action == 'save' || !page.mounted) return;
      if (sale) {
        action == 'share' ? await sendSaleInvoiceToWhatsApp(page, '${row['id']}', 'image') : await shareSaleInvoice(page, '${row['id']}');
      } else if (action == 'share') {
        final to = normalizeMobile('${row['supplier_mobile'] ?? ''}');
        if (to.isEmpty) return toast('Supplier mobile number not found.', error: true);
        final text = 'Purchase Invoice #${row['invoice_number']}\nTotal: SAR ${toNum(row['total']).toStringAsFixed(2)}';
        await launchUrl(Uri.parse('https://wa.me/$to?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      final msg = '$e';
      if (msg.contains('MONTH_CLOSED') || msg.toLowerCase().contains('month is closed')) {
        toast('This month is closed. Entries cannot be added or changed.', error: true);
      } else {
        showActionError(e);
      }
    }
    if (mounted) setState(() => saving = false);
  }

  Future<Map<String, dynamic>?> _ensureCustomerForOrder() async {
    final name = '${widget.initial?['partyName'] ?? ''}'.trim();
    final phone = '${widget.initial?['partyMobile'] ?? ''}'.trim();
    if (name.isEmpty && phone.isEmpty) return null;
    Map<String, dynamic>? found;
    if (phone.isNotEmpty) found = rows(await db.from('pos_customers').select().eq('phone', phone).limit(1)).firstOrNull;
    if (found == null && name.isNotEmpty) found = rows(await db.from('pos_customers').select().ilike('name', name).limit(1)).firstOrNull;
    found ??= await db
        .from('pos_customers')
        .insert({'name': name.isEmpty ? 'Web customer' : name, 'phone': phone.isEmpty ? null : phone, 'notes': 'Auto-created from website order'})
        .select()
        .single();
    safeSet(() => customer = found);
    return found;
  }

  bool details = false, picking = false;
  String? editingQty;
  final custQ = TextEditingController(), custFocus = FocusNode(), qtyC = TextEditingController(), pctC = TextEditingController();
  List<Map<String, dynamic>>? customers;
  Map<String, double> dues = {};

  static const _green = AppColors.success, _rose = AppColors.danger;
  double get totalQty => lines.fold(0, (s, l) => s + l.qty);
  double get freeValue => lines.fold(0, (s, l) => s + l.freeQty * l.price);
  double get estProfit => sale ? lines.fold<double>(0, (s, l) => s + l.paidQty * l.price - l.qty * l.cost) - discount : 0;
  String _n(num v) => qtyText(v);

  Future<void> _openPicker() async {
    setState(() => picking = true);
    if (customers != null) return;
    try {
      final r = await Future.wait<dynamic>(
          [fetchAllRows(() => db.from('pos_customers').select().eq('is_deleted', false).eq('is_active', true).order('name').order('id')), posDueMap()]);
      safeSet(() {
        customers = rows(r[0]);
        dues = r[1] as Map<String, double>;
      });
    } catch (e) {
      toastError(e);
    }
  }

  void _pick(Map<String, dynamic> c) {
    custFocus.unfocus();
    setState(() {
      customer = c;
      picking = false;
      balance = null;
      custQ.clear();
      if ('${c['phone'] ?? ''}'.isNotEmpty) mobile.text = '${c['phone']}';
    });
    fetchCustomerBalance('${c['id']}').then((b) => safeSet(() => balance = b), onError: (Object e) => toastError(e));
  }

  Widget _customerCard() {
    final c = customer!;
    final due = balance?.currentDue ?? dues['${c['id']}'] ?? 0;
    final tone = due > 0 ? _rose : _green;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: .04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primary.withValues(alpha: .3))),
      child: Row(children: [
        Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .15), borderRadius: BorderRadius.circular(12)),
            child: Icon(Lucide.user, size: 16, color: AppColors.primary)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                  child: Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: tone.withValues(alpha: .4))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Lucide.wallet, size: 11, color: tone),
                  const SizedBox(width: 3),
                  Text('${tr('Due')} ${sar(due)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tone))
                ]),
              ),
            ]),
            if ('${c['phone'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(children: [
                  Icon(Lucide.phone, size: 11, color: AppColors.muted),
                  const SizedBox(width: 4),
                  Text('${c['phone']}', style: TextStyle(fontSize: 12, color: AppColors.muted))
                ]),
              ),
          ]),
        ),
        IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: tr('Change customer'),
            icon: Icon(Lucide.x, size: 16, color: AppColors.muted),
            onPressed: () => setState(() => customer = null)),
      ]),
    );
  }

  Widget _customerField() => customer != null
      ? _customerCard()
      : TextField(
          key: const Key('pos-customer'),
          controller: custQ,
          focusNode: custFocus,
          onTap: _openPicker,
          onChanged: (_) => _openPicker(),
          decoration: InputDecoration(
            prefixIcon: const Icon(Lucide.search, size: 16),
            hintText: tr('Customer name * — search or add'),
            suffixIcon: !picking
                ? null
                : IconButton(
                    tooltip: tr('Close'),
                    icon: const Icon(Lucide.x, size: 16),
                    onPressed: () => setState(() {
                      custQ.clear();
                      custFocus.unfocus();
                      picking = false;
                    }),
                  ),
          ),
        );

  /// Suggestions under the customer box: those with due first, then the rest.
  Widget _customerList() {
    final q = custQ.text.trim().toLowerCase();
    final all = [...?customers];
    if (q.isEmpty) all.sort((x, y) => (dues['${y['id']}'] ?? 0).compareTo(dues['${x['id']}'] ?? 0));
    final list = all
        .where((c) => q.isEmpty || '${c['name']} ${c['phone'] ?? ''} ${c['alias'] ?? ''} ${c['name_ar'] ?? ''}'.toLowerCase().contains(q))
        .take(100)
        .toList();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      clipBehavior: Clip.antiAlias,
      decoration:
          BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border), boxShadow: softShadow()),
      child: Material(
        type: MaterialType.transparency,
        child: ListView(padding: const EdgeInsets.all(4), children: [
          if (customers == null)
            const Loading()
          else ...[
            if (q.isEmpty && list.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                  child: Text(tr('Recent & due').toUpperCase(),
                      style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w500, color: AppColors.muted))),
            for (final c in list)
              InkWell(
                key: Key('cust-${c['id']}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pick(c),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
                        child: Icon(Lucide.user, size: 16, color: AppColors.muted)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                        Text('${c['phone'] ?? '—'}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                    if ((dues['${c['id']}'] ?? 0) > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: _rose.withValues(alpha: .4))),
                        child:
                            Text('${tr('Due')} ${num2(dues['${c['id']}']!)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _rose)),
                      ),
                  ]),
                ),
              ),
            if (list.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(q.isEmpty ? tr('No customers yet') : '${tr('No match for')} "${custQ.text.trim()}"',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted))),
            if (sd!.can('allow_customer_create')) ...[
              Divider(height: 9, color: AppColors.border),
              InkWell(
                key: const Key('pos-new-customer'),
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final c = await addCustomerDialog(context, name: custQ.text.trim());
                  if (c == null) return;
                  customers = null;
                  _pick(c);
                },
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    Icon(Lucide.userPlus, size: 16, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text('${tr('Add new customer')}${custQ.text.trim().isEmpty ? '' : ' "${custQ.text.trim()}"'}',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.primary))),
                  ]),
                ),
              ),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _small(String t) => Text(tr(t).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.muted));

  Widget _details() {
    final head = sale
        ? '${discount > 0 ? '${tr('Discount')} ${sar(discount)}' : tr('Discount & notes')}${notes.text.trim().isNotEmpty ? ' · ${tr('note added')}' : ''}'
        : (party.text.trim().isEmpty ? tr('Tap to add details') : '${party.text.trim()}${mobile.text.trim().isEmpty ? '' : ' · ${mobile.text.trim()}'}');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .3), border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .5),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            key: const Key('pos-details'),
            onTap: () => setState(() => details = !details),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _small(sale ? 'Sale options' : 'Supplier details'),
                  Text(head,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w500, color: !sale && party.text.trim().isNotEmpty ? AppColors.foreground : AppColors.muted)),
                ]),
              ),
              Icon(details ? Lucide.chevronUp : Lucide.chevronDown, size: 16, color: AppColors.muted),
            ]),
          ),
          if (details) ...[
            const SizedBox(height: 8),
            if (!sale) ...[
              Autocomplete<String>(
                initialValue: TextEditingValue(text: party.text),
                optionsBuilder: (v) => suppliers.map((s) => '${s['name']}').where((n) => n.toLowerCase().contains(v.text.toLowerCase())),
                onSelected: (v) => setState(() {
                  party.text = v;
                  final m = suppliers.where((s) => s['name'] == v).firstOrNull;
                  if (m?['phone'] != null && mobile.text.isEmpty) mobile.text = '${m!['phone']}';
                }),
                fieldViewBuilder: (c, ctl, f, sub) => TextField(
                    key: const Key('pos-supplier'),
                    controller: ctl,
                    focusNode: f,
                    onChanged: (v) => party.text = v,
                    decoration: InputDecoration(hintText: tr('Supplier name *'))),
              ),
              const SizedBox(height: 8),
              TextField(controller: mobile, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: tr('Mobile'))),
              const SizedBox(height: 8),
              DateField(label: 'Invoice Date', value: memoDate ?? '', onChanged: (d) => setState(() => memoDate = d)),
              const SizedBox(height: 8),
              _memo(),
              const SizedBox(height: 8),
            ],
            if (sale) ...[
              TextField(
                controller: discountC,
                enabled: !_discountLocked,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: numInput,
                decoration: InputDecoration(hintText: tr('Discount (SAR)'), helperText: sd!.restricted ? '${tr('Max')} ${sd!.maxDiscount}%' : null),
              ),
              const SizedBox(height: 8),
            ],
            TextField(controller: notes, minLines: 2, maxLines: 3, decoration: InputDecoration(hintText: tr('Notes'))),
          ],
        ]),
      ),
    );
  }

  bool uploading = false;
  Widget _memo() => DottedBox(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _small('Attachment (optional)'),
            const SizedBox(height: 6),
            if (attachmentUrl != null)
              Row(children: [
                ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(attachmentUrl!, width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Lucide.fileText))),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('Invoice photo attached'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
                IconButton(tooltip: tr('Close'), icon: const Icon(Lucide.x, size: 16), onPressed: () => setState(() => attachmentUrl = null)),
              ])
            else
              OutlinedButton(
                onPressed: uploading
                    ? null
                    : () async {
                        final f = await pickAttachment(context);
                        if (f == null) return;
                        safeSet(() => uploading = true);
                        try {
                          final u = await uploadAttachment(f, 'purchases');
                          safeSet(() => attachmentUrl = u);
                          toast('Attachment uploaded');
                        } catch (e) {
                          toastError(e);
                        }
                        safeSet(() => uploading = false);
                      },
                child: Text(tr(uploading ? 'Uploading…' : 'Add invoice photo')),
              ),
          ]),
        ),
      );

  bool get _discountLocked => sale && sd!.restricted && sd!.maxDiscount <= 0;

  @override
  void dispose() {
    for (final c in [search, party, mobile, notes, paid, discountC]) {
      c.dispose();
    }
    _deb?.cancel();
    for (final c in [custQ, qtyC, pctC]) {
      c.dispose();
    }
    custFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (sd == null) return const Scaffold(body: Loading());
    final cart = jsonEncode([for (final l in lines) l.toJson()]);
    _firstCart ??= isEdit && lines.isEmpty ? null : cart; // what was there when the form opened
    UnsavedGuard.mark(context, _firstCart != null && cart != _firstCart);
    final title = sale
        ? (widget.initial?['orderId'] != null ? 'Convert order to sale' : 'New sale')
        : (isEdit ? '${tr('Edit purchase')}${invoiceNumber != null ? ' #$invoiceNumber' : ''}' : 'New purchase');
    final inCart = {for (final l in lines) l.productId: l};
    final q = search.text.trim();
    final noMatch = q.isNotEmpty && !loading && products.isEmpty;
    final edge = BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6))));
    return Scaffold(
      appBar: SheetBar(title: Text(tr(title)), actions: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.border)),
          child: Text(tr(sale ? 'POS' : 'Purchase').toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .4)),
        ),
      ]),
      body: Column(children: [
        if (sale) Container(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), decoration: picking ? null : edge, child: _customerField()),
        if (picking && customer == null)
          Expanded(child: _customerList())
        else ...[
          _details(),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: edge,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const Key('pos-search'),
                    controller: search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Lucide.search, size: 16),
                      hintText: tr('Search products, barcode…'),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr('Close'),
                              icon: const Icon(Lucide.x, size: 16),
                              onPressed: () {
                                search.clear();
                                _loadPage(reset: true);
                              },
                            ),
                    ),
                    onChanged: (_) {
                      setState(() {});
                      _deb?.cancel();
                      _deb = Timer(const Duration(milliseconds: 250), () => _loadPage(reset: true));
                    },
                  ),
                ),
                if (noMatch) ...[const SizedBox(width: 8), _square(Lucide.plus, 'Add new product', () => _quickAdd(q), solid: true)],
                const SizedBox(width: 8),
                _square(Lucide.scanLine, 'Scan barcode', _scan),
              ]),
              if (noMatch)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: GestureDetector(
                    onTap: () => _quickAdd(q),
                    child: Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                      TextSpan(text: '${tr('No Match Found')} — '),
                      TextSpan(text: '${tr('Add')} "$q" ${tr('as new product')}', style: const TextStyle(color: _green, fontWeight: FontWeight.w500)),
                    ])),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.axis == Axis.vertical && n.metrics.pixels > n.metrics.maxScrollExtent - 300) _loadPage();
                return false;
              },
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 12), children: [
                if (noMatch)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Column(children: [
                      Icon(Lucide.package, size: 40, color: AppColors.muted.withValues(alpha: .5)),
                      const SizedBox(height: 8),
                      Text(tr('Tap + above to create this product'), style: TextStyle(fontSize: 14, color: AppColors.muted))
                    ]),
                  ),
                for (final p in products) _productRow(p, inCart['${p['id']}']),
                if (loading) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
                if (!loading && !more && q.isEmpty && products.length > 30)
                  Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(tr('All products loaded'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted))),
              ]),
            ),
          ),
        ],
      ]),
      bottomNavigationBar: _cartBar(),
    );
  }

  Widget _square(IconData icon, String tip, VoidCallback onTap, {bool solid = false}) => Tooltip(
        message: tr(tip),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
                color: solid ? _green : _green.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _green.withValues(alpha: .4))),
            child: Icon(icon, size: 20, color: solid ? Colors.white : _green),
          ),
        ),
      );

  Widget _cartBar() {
    final bottom = MediaQuery.paddingOf(context).bottom;
    if (lines.isEmpty) {
      return Container(
        padding: EdgeInsets.fromLTRB(16, 13, 16, 13 + bottom),
        decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
        child: Text(tr('Tap a product to add it to the cart'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
      );
    }
    return GestureDetector(
      key: const Key('pos-cart'),
      onTap: _review,
      child: Container(
        padding: EdgeInsets.fromLTRB(16, 11, 16, 11 + bottom),
        decoration: BoxDecoration(gradient: primaryGradient()),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            const Icon(Lucide.shoppingCart, size: 21, color: Colors.white),
            Positioned(
              right: -7,
              top: -7,
              child: Container(
                constraints: const BoxConstraints(minWidth: 16),
                height: 16,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(99)),
                child: Text('${lines.length}',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, height: 1.6, fontWeight: FontWeight.w700, color: AppColors.primary)),
              ),
            ),
          ]),
          const SizedBox(width: 14),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${lines.length} ${tr(lines.length == 1 ? 'item' : 'items')} · ${tr('Qty')} ${_n(totalQty)}'.toUpperCase(),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: .4, color: Color(0xE6FFFFFF))),
              Text(sar(total), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Review'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
              const SizedBox(width: 5),
              const Icon(Lucide.chevronUp, size: 14, color: Colors.white)
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _photo(String? url, double size) => ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: size,
          height: size,
          color: AppColors.soft,
          child: url == null || url.isEmpty
              ? Icon(Lucide.package, size: 16, color: AppColors.muted.withValues(alpha: .6))
              : Image.network(url, cacheWidth: 150, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Lucide.package, size: 16, color: AppColors.muted)),
        ),
      );

  Widget _productRow(Map<String, dynamic> p, PosLine? cart) {
    final unit = toNum(sale ? p['price'] : (toNum(p['purchase_price']) != 0 ? p['purchase_price'] : p['price']));
    final stock = toNum(p['stock']), buy = toNum(p['purchase_price']);
    final id = '${p['id']}';
    void commit() {
      final n = parseNum(qtyC.text);
      setState(() => editingQty = null);
      if (n != null) _setQty(id, n); // an empty or unclear quantity leaves the line as it was
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: InkWell(
        key: Key('pos-p-$id'),
        borderRadius: BorderRadius.circular(16),
        onTap: editingQty == id ? null : () => _addOrInc(p),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: cart != null ? Color.alphaBlend(AppColors.primary.withValues(alpha: .04), AppColors.card) : AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cart != null ? AppColors.primary.withValues(alpha: .5) : AppColors.border.withValues(alpha: .7)),
          ),
          child: Row(children: [
            _photo(p['image_url']?.toString(), 40),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                    TextSpan(text: sar(unit), style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.foreground)),
                    if (sd!.can('view_purchase_rate') && buy > 1) TextSpan(text: ' · ${tr('Buy')} ${num2(buy)}'),
                    TextSpan(text: ' · ${tr('Stock')} ${_n(stock)}', style: stock <= 0 ? const TextStyle(color: _rose) : null),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ]),
            ),
            const SizedBox(width: 8),
            if (cart == null)
              Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(shape: BoxShape.circle, gradient: primaryGradient()),
                  child: const Icon(Lucide.plus, size: 16, color: Colors.white))
            else if (editingQty == id)
              SizedBox(
                width: 68,
                child: TextField(
                  key: Key('pos-qty-$id'),
                  controller: qtyC,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numInput,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 9)),
                  onSubmitted: (_) => commit(),
                  onTapOutside: (_) => commit(),
                ),
              )
            else
              GestureDetector(
                onTap: () => setState(() {
                  editingQty = id;
                  qtyC.text = qtyText(cart.qty);
                  qtyC.selection = TextSelection(baseOffset: 0, extentOffset: qtyC.text.length);
                }),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 48),
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(gradient: primaryGradient(), borderRadius: BorderRadius.circular(99)),
                  child: Text(_n(cart.qty),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  void _review() {
    pctC.text = discount > 0 && subtotal > 0 ? _n(double.parse((discount / subtotal * 100).toStringAsFixed(2))) : '';
    showSheet<void>(
      context,
      (c) => StatefulBuilder(builder: (c, set) {
        void up(VoidCallback f) {
          setState(f);
          set(() {});
        }

        return SizedBox(height: MediaQuery.sizeOf(c).height * .88, child: _cart(c, up));
      }),
    );
  }

  void _setPct(String v) {
    var pct = parseNum(v) ?? 0;
    if (pct < 0) pct = 0;
    if (sd!.restricted && pct > sd!.maxDiscount) {
      toast('${tr('Maximum allowed discount is')} ${sd!.maxDiscount}%', error: true);
      pct = sd!.maxDiscount;
    }
    final d = (subtotal * pct).round() / 100;
    discountC.text = d == 0 ? '' : '$d';
  }

  Widget _cart(BuildContext c, void Function(VoidCallback) up) {
    final needCustomer = sale && customer == null && widget.initial?['orderId'] == null;
    final blocked = saving || lines.isEmpty || needCustomer;
    Widget line(String k, String v, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1.5),
          child: Row(children: [
            Expanded(
                child: Text(k,
                    style: TextStyle(
                        fontSize: 12, fontWeight: bold ? FontWeight.w600 : FontWeight.w400, color: bold ? AppColors.foreground : (color ?? AppColors.muted)))),
            Text(v, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.w600 : FontWeight.w400, color: color)),
          ]),
        );
    Widget panel(List<Widget> x) => Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: AppColors.soft.withValues(alpha: .25),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border.withValues(alpha: .7))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: x),
        );
    Widget mini(String t, VoidCallback f, {Key? key}) => InkWell(
          key: key,
          borderRadius: BorderRadius.circular(8),
          onTap: () => up(f),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
            child: Text(tr(t), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
          ),
        );
    void done(String action) {
      Navigator.pop(c);
      _complete(action);
    }

    final narrow = MediaQuery.sizeOf(c).width < 400;
    Widget action(String label, IconData icon, String a, {Key? key, bool main = false}) {
      final style =
          ButtonStyle(minimumSize: const WidgetStatePropertyAll(Size(0, 44)), padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)));
      final text = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 15),
        const SizedBox(width: 4),
        Flexible(child: FitText(tr(label), style: const TextStyle(fontSize: 13))),
      ]);
      final tap = blocked ? null : () => done(a);
      return Expanded(
          child:
              main ? FilledButton(key: key, style: style, onPressed: tap, child: text) : OutlinedButton(key: key, style: style, onPressed: tap, child: text));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(16, 0, 10, 6),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
        child: Row(children: [
          Icon(Lucide.shoppingCart, size: 16, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(tr('Review cart'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(99)),
            child: Text('${lines.length} ${tr(lines.length == 1 ? 'item' : 'items')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          const Spacer(),
          if (lines.isNotEmpty)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: _rose, visualDensity: VisualDensity.compact),
              onPressed: () {
                up(() => lines.clear());
                toast('Cart cleared');
              },
              child: Text(tr('Clear all'), style: const TextStyle(fontSize: 12)),
            ),
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (lines.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(children: [
                  Icon(Lucide.shoppingCart, size: 40, color: AppColors.muted.withValues(alpha: .4)),
                  const SizedBox(height: 8),
                  Text(tr('Cart is empty'), style: TextStyle(color: AppColors.muted))
                ]),
              ),
            for (final l in [...lines])
              _CartLine(
                key: ValueKey(l.productId),
                line: l,
                sale: sale,
                showCost: sale && sd!.can('view_purchase_rate'),
                priceLocked: sale && !sd!.can('allow_price_change'),
                freeAllowed: sd!.can('allow_free_products'),
                photo: _photo(l.imageUrl, 36),
                onChanged: () => up(() {
                  if (l.freeQty > l.qty) l.freeQty = l.qty;
                  lines.removeWhere((x) => x.qty <= 0);
                }),
                onRemove: () => up(() => lines.remove(l)),
              ),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: 4),
              TextField(
                  controller: notes,
                  minLines: 2,
                  maxLines: 3,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(hintText: tr('Add notes (optional)'))),
            ],
            if (sale && lines.isNotEmpty) ...[
              panel([
                Row(children: [
                  Expanded(child: _small('Discount')),
                  SizedBox(
                    width: 84,
                    child: TextField(
                      key: const Key('pos-discount-pct'),
                      controller: pctC,
                      readOnly: _discountLocked,
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: numInput,
                      style: const TextStyle(fontSize: 14),
                      decoration: const InputDecoration(hintText: '0', contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                      onChanged: (v) => up(() => _setPct(v)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text('%', style: TextStyle(color: AppColors.muted)),
                ]),
                if (sd!.restricted)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(_discountLocked ? tr('Discount not allowed') : '${tr('Maximum allowed')}: ${sd!.maxDiscount}%',
                        textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ),
                const SizedBox(height: 7),
                Divider(height: 1, color: AppColors.border.withValues(alpha: .6)),
                const SizedBox(height: 5),
                line(tr('Subtotal'), num2(subtotal + freeValue)),
                if (freeValue > 0) line('${tr('Free')} (${_n(lines.fold<double>(0, (s, l) => s + l.freeQty))} pcs)', '−${num2(freeValue)}', color: _green),
                if (discount > 0) line('${tr('Discount')} (${subtotal > 0 ? (discount / subtotal * 100).toStringAsFixed(2) : 0}%)', '−${num2(discount)}'),
                line(tr('Payable'), num2(total), bold: true),
                line(tr('Paid'), num2(paidAmount)),
                line(tr('Due'), num2(dueAmount), color: dueAmount > 0 ? _rose : _green),
              ]),
              panel([
                Row(children: [
                  Expanded(child: _small('Payment')),
                  mini('Paid full', () => paid.text = total.toStringAsFixed(2), key: const Key('pos-paid-full')),
                  const SizedBox(width: 5),
                  mini('All due', () {
                    paid.clear();
                    method = 'due';
                  }),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: const Key('pos-paid'),
                      controller: paid,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: numInput,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(hintText: tr('Paid (SAR)')),
                      onChanged: (_) => up(() {}),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('method-$method'),
                      icon: const Icon(Lucide.chevronDown, size: 16),
                      isExpanded: true,
                      initialValue: method,
                      items: [
                        for (final m in [
                          ('cash', 'Cash'),
                          ('pos', 'POS'),
                          ('bank', 'Bank'),
                          if (sd!.can('allow_credit_sale') || method == 'due') ('due', 'Due (credit)'),
                          ('mixed', 'Mixed')
                        ])
                          DropdownMenuItem(value: m.$1, child: Text(tr(m.$2), style: const TextStyle(fontSize: 14))),
                      ],
                      onChanged: (v) => up(() => method = v ?? 'cash'),
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
                line(tr('Due this sale'), sar(dueAmount), color: dueAmount > 0 ? _rose : _green),
                if (customer != null)
                  line('${customer!['name']} · ${tr('total after')}', sar((balance?.currentDue ?? 0) + dueAmount), color: AppColors.foreground),
              ]),
            ],
          ]),
        ),
      ),
      Container(
        padding: EdgeInsets.fromLTRB(12, 9, 12, 10 + MediaQuery.paddingOf(c).bottom),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _small('Total · VAT incl.'),
                Text(sar(total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.3))
              ]),
            ),
            DefaultTextStyle.merge(
              style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.muted),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('${lines.length} ${tr(lines.length == 1 ? 'item' : 'items')} · ${_n(totalQty)} ${tr('qty')}'),
                Text('${tr('VAT')} ${num2(vatPortion)}${discount > 0 ? ' · −${num2(discount)}' : ''}'),
                if (sale && sd!.can('view_purchase_rate') && lines.isNotEmpty && estProfit != 0)
                  Text('P/L ${signedMoney(estProfit)}', style: TextStyle(fontWeight: FontWeight.w500, color: estProfit >= 0 ? _green : _rose)),
              ]),
            ),
          ]),
          const SizedBox(height: 7),
          if (needCustomer)
            Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.warning.withValues(alpha: .4))),
              child: Text('⚠ ${tr('Select customer before completing sale')}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.warning)),
            ),
          if (sale && !needCustomer && total > 0 && paidAmount == 0 && method != 'due') ...[
            OutlinedButton.icon(
              key: const Key('pos-cash-save'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
              onPressed: blocked
                  ? null
                  : () {
                      method = 'cash';
                      paid.text = total.toStringAsFixed(2);
                      done('save');
                    },
              icon: const Icon(Lucide.banknote, size: 16),
              label: FitText(tr('Cash, paid in full: save')),
            ),
            const SizedBox(height: 8),
          ],
          if (narrow) ...[
            Row(children: [
              action(sale ? 'Complete Sale' : (isEdit ? 'Update Purchase' : 'Save Purchase'), Lucide.circleCheck, 'save',
                  key: const Key('pos-complete'), main: true)
            ]),
            const SizedBox(height: 8),
          ],
          Row(children: [
            if (!narrow) ...[
              action(sale ? 'Complete Sale' : (isEdit ? 'Update Purchase' : 'Save Purchase'), Lucide.circleCheck, 'save',
                  key: const Key('pos-complete'), main: true),
              const SizedBox(width: 8),
            ],
            action('Save & Share', Lucide.messageCircle, 'share'),
            if (sale) ...[const SizedBox(width: 8), action('Save & Print', Lucide.printer, 'print')],
          ]),
        ]),
      ),
    ]);
  }
}

/// One product in the cart (CartItem on the web): photo, amount, − qty +, price, free quantity.
class _CartLine extends StatefulWidget {
  final PosLine line;
  final bool sale, showCost, priceLocked, freeAllowed;
  final Widget photo;
  final VoidCallback onChanged, onRemove;
  const _CartLine(
      {super.key,
      required this.line,
      required this.sale,
      required this.showCost,
      required this.priceLocked,
      required this.freeAllowed,
      required this.photo,
      required this.onChanged,
      required this.onRemove});
  @override
  State<_CartLine> createState() => _CartLineState();
}

class _CartLineState extends State<_CartLine> {
  static String _s(double v) => v == 0 ? '' : (v % 1 == 0 ? v.toStringAsFixed(0) : '$v');
  late final qty = TextEditingController(text: _s(widget.line.qty)), price = TextEditingController(text: _s(widget.line.price));

  @override
  void dispose() {
    qty.dispose();
    price.dispose();
    super.dispose();
  }

  void _step(double by) {
    final l = widget.line;
    l.qty = l.qty + by < 0 ? 0 : l.qty + by;
    qty.text = _s(l.qty);
    widget.onChanged();
  }

  void _free(double by) {
    if (!widget.freeAllowed) return toast('Free products are not allowed for your account', error: true);
    final l = widget.line;
    l.freeQty = (l.freeQty + by).clamp(0, l.qty).toDouble();
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final amount = l.paidQty * l.price, profit = amount - l.cost * l.qty;
    const green = AppColors.success, rose = AppColors.danger;
    final line = BorderSide(color: AppColors.border.withValues(alpha: .6));
    Widget btn(IconData i, VoidCallback f, {double size = 34}) =>
        InkWell(borderRadius: BorderRadius.circular(8), onTap: f, child: SizedBox(width: size, height: size, child: Icon(i, size: 14, color: AppColors.muted)));
    const flat = InputDecoration(
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(vertical: 7),
        hintText: '0');
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primary.withValues(alpha: .3)),
          boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 3, offset: Offset(0, 1))]),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            widget.photo,
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                      child: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                  if (l.freeQty > 0)
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: green.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                      child: Text('${_s(l.freeQty)} FREE', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success)),
                    ),
                ]),
                if (widget.showCost && l.cost > 0)
                  Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                    TextSpan(text: '${tr('Buy')} ${l.cost.toStringAsFixed(1)} · '),
                    TextSpan(text: signedMoney(profit), style: TextStyle(fontWeight: FontWeight.w500, color: profit >= 0 ? green : rose)),
                  ])),
              ]),
            ),
            const SizedBox(width: 6),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(num2(amount), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              Text('SAR', style: TextStyle(fontSize: 12, color: AppColors.muted))
            ]),
            InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: widget.onRemove,
                child: const SizedBox(width: 30, height: 30, child: Icon(Lucide.trash2, size: 14, color: Color(0xFFF43F5E)))),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: line)),
          child: Row(children: [
            Container(
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                btn(Lucide.minus, () => _step(-1)),
                SizedBox(
                  width: 48,
                  child: TextField(
                    controller: qty,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: numInput,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    decoration: flat,
                    onChanged: (v) {
                      final n = parseNum(v) ?? 0;
                      if (n <= 0) return; // an empty box while typing must not throw the product out of the cart
                      l.qty = n;
                      widget.onChanged();
                    },
                  ),
                ),
                btn(Lucide.plus, () => _step(1)),
              ]),
            ),
            const SizedBox(width: 8),
            Text('SAR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: price,
                readOnly: widget.priceLocked,
                onTap: widget.priceLocked ? () => toast('Price change is not allowed for your account', error: true) : null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: numInput,
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(hintText: '0.00', contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9)),
                onChanged: (v) {
                  l.price = parseNum(v) ?? 0;
                  widget.onChanged();
                },
              ),
            ),
          ]),
        ),
        if (widget.sale)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(border: Border(top: line)),
            child: Row(children: [
              Expanded(child: Text(tr('Free Qty'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted))),
              btn(Lucide.minus, () => _free(-1), size: 30),
              SizedBox(
                  width: 24,
                  child: Text(l.freeQty == 0 ? '0' : _s(l.freeQty),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              btn(Lucide.plus, () => _free(1), size: 30),
              Expanded(
                  child: Text('${tr('Paid Qty')}: ${l.paidQty == 0 ? '0' : _s(l.paidQty)}',
                      textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppColors.muted))),
            ]),
          ),
      ]),
    );
  }
}
