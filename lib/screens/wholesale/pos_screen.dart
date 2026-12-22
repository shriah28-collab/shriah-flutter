// Port of src/components/transaction-dialog.tsx (New sale / New purchase / Edit purchase).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

class PosLine {
  String productId, name;
  double qty, price, cost;
  double freeQty;
  String? imageUrl;
  double? stock;
  PosLine(this.productId, this.name, this.qty, this.price, {this.cost = 0, this.freeQty = 0, this.imageUrl, this.stock});
  double get paidQty => (qty - freeQty) < 0 ? 0 : qty - freeQty;
  Map<String, dynamic> toJson() => {
        'product_id': productId, 'name': name, 'qty': qty, if (freeQty > 0) 'free_qty': freeQty, 'price': price, 'cost': cost,
        'image_url': imageUrl, if (stock != null) 'stock': stock,
      };
}

Future<bool> openPos(BuildContext context, String kind, {String? editId, Map<String, dynamic>? initial}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => PosScreen(kind: kind, editId: editId, initial: initial))) == true;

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

  double get subtotal => lines.fold(0, (s, l) => s + l.paidQty * l.price);
  double get discount => double.tryParse(discountC.text) ?? 0;
  double get total => (subtotal - discount) < 0 ? 0 : subtotal - discount;
  double get vatPortion => subtotal - subtotal / 1.15;
  double get paidAmount => sale ? ((double.tryParse(paid.text) ?? 0) < 0 ? 0 : (double.tryParse(paid.text) ?? 0)) : 0;
  double get dueAmount => sale ? ((total - paidAmount) < 0 ? 0 : total - paidAmount) : 0;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      party.text = '${i['partyName'] ?? ''}';
      mobile.text = '${i['partyMobile'] ?? ''}';
      notes.text = '${i['notes'] ?? ''}';
      for (final it in (i['items'] as List? ?? [])) {
        lines.add(PosLine('${it['product_id']}', '${it['name']}', toNum(it['qty']).toDouble(), toNum(it['price']).toDouble()));
      }
    }
    salesDeliveryPerms().then((s) => safeSet(() => sd = s));
    db.from('app_settings').select('stock_validation_mode').eq('id', 1).maybeSingle().then((r) {
      if (r?['stock_validation_mode'] != null) stockMode = '${r!['stock_validation_mode']}';
    });
    if (!sale) {
      db.from('parties').select('id,name,phone').eq('is_deleted', false).inFilter('party_type', ['supplier', 'mixed']).order('name').limit(200).then((r) => safeSet(() => suppliers = rows(r)));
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
            cost: toNum(it['cost'] ?? it['price']).toDouble(), imageUrl: it['image_url']?.toString(), stock: it['stock'] is num ? (it['stock'] as num).toDouble() : null));
      }
    });
  }

  Future<void> _loadPage({bool reset = false}) async {
    if (loading) return;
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
        final safe = term.replaceAll(RegExp(r'[%,]'), ' ');
        final r = await db.from('shop_products_safe').select(productCols).eq('is_deleted', false).neq('is_active', false)
            .or('name.ilike.%$safe%,barcode.ilike.%$safe%,item_code.ilike.%$safe%').order('name').limit(60);
        products = rows(r);
        more = false;
      } else {
        final r = rows(await db.from('shop_products_safe').select(productCols).eq('is_deleted', false).neq('is_active', false).order('name').range(page * 30, page * 30 + 29));
        final seen = products.map((p) => p['id']).toSet();
        products.addAll(r.where((p) => !seen.contains(p['id'])));
        more = r.length == 30;
        page++;
      }
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => loading = false);
  }

  void _addOrInc(Map<String, dynamic> p) {
    setState(() {
      final ex = lines.where((l) => l.productId == p['id']).firstOrNull;
      if (ex != null) {
        ex.qty += 1;
        ex.stock = toNum(p['stock']).toDouble();
      } else {
        lines.add(PosLine('${p['id']}', '${p['name']}', 1, toNum(sale ? p['price'] : (toNum(p['purchase_price']) != 0 ? p['purchase_price'] : p['price'])).toDouble(),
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

  Future<void> _quickAdd(String name) async {
    final price = TextEditingController(), cost = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${tr('Add')} "$name"'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: price, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Sale price'))),
          TextField(controller: cost, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Purchase price'))),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save')))],
      ),
    );
    if (ok != true) return;
    try {
      final r = await db.from('shop_products').insert({
        'name': name, 'price': double.tryParse(price.text) ?? 0, 'purchase_price': double.tryParse(cost.text) ?? 0, 'stock': 0,
        'created_by': AppSession.instance.user!.id,
      }).select('id').single();
      final p = await db.from('shop_products_safe').select(productCols).eq('id', r['id']).single();
      _addOrInc(p);
      toast('Product added');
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
    toast('${p['name']} · ${tr('Qty')}: ${lines.firstWhere((l) => l.productId == p['id']).qty.toStringAsFixed(0)}');
  }

  Future<void> _complete(String action) async {
    if (lines.isEmpty || saving) return;
    if (sale) {
      final off = lines.where((l) => l.stock != null && l.stock! - l.qty < 0).toList();
      if (off.isNotEmpty) {
        if (stockMode == 'block') {
          final go = await confirm(context, 'Insufficient stock', message: off.map((l) => '${l.name}: ${tr('stock')} ${num2(l.stock)}, ${tr('qty')} ${num2(l.qty)}').join('\n'), ok: 'Continue');
          if (!go) return;
        } else {
          toast('${tr('Insufficient stock for')} ${off.length} ${tr(off.length > 1 ? 'items' : 'item')}. ${tr('Continuing — negative stock is allowed.')}');
        }
      }
    }
    setState(() => saving = true);
    try {
      var active = customer;
      if (sale && active == null && widget.initial?['orderId'] != null) active = await _ensureCustomerForOrder();
      if (sale && active == null) throw Exception('Please select customer first');
      final effName = (active?['name'] ?? party.text.trim()).toString();
      if (!sale && effName.isEmpty) throw Exception('Supplier name required');
      if (sale && paidTooMuch(paidAmount, total)) {
        throw Exception(tr('Paid is more than the invoice total. Enter the invoice total and record the extra as a customer advance payment.'));
      }
      final s = sd!;
      if (sale && s.restricted) {
        if (widget.editId != null && !s.can('allow_invoice_edit')) throw Exception('Invoice edit is not allowed for your account');
        if (subtotal > 0 && discount / subtotal * 100 > s.maxDiscount + 0.0001) throw Exception('${tr('Maximum allowed discount is')} ${s.maxDiscount}%');
        if (!s.can('allow_free_products') && lines.any((l) => !(l.price > 0))) throw Exception('Free products are not allowed for your account');
        if (!s.can('allow_credit_sale') && total - paidAmount > 0.009) throw Exception('Credit / due sale is not allowed for your account');
      }
      final payload = <String, dynamic>{
        'items': [for (final l in lines) l.toJson()],
        'subtotal': subtotal,
        'tax': vatPortion < 0 ? 0 : vatPortion,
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
      final table = sale ? 'shop_sales' : 'shop_purchases';
      final row = isEdit
          ? await db.from(table).update(payload).eq('id', widget.editId!).select().single()
          : await db.from(table).insert(payload).select().single();
      if (sale && widget.initial?['orderId'] != null) {
        await db.from('shop_orders').update({'status': 'delivered'}).eq('id', widget.initial!['orderId']);
      }
      toast(isEdit ? 'Purchase updated' : (sale ? 'Sale completed' : 'Purchase completed'));
      if (!mounted) return;
      Navigator.pop(context, true);
      if (action == 'share' && sale) {
        await shareSaleInvoice(context, '${row['id']}');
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
    found ??= await db.from('pos_customers').insert({'name': name.isEmpty ? 'Web customer' : name, 'phone': phone.isEmpty ? null : phone, 'notes': 'Auto-created from website order'}).select().single();
    setState(() => customer = found);
    return found;
  }

  @override
  Widget build(BuildContext context) {
    if (sd == null) return const Scaffold(body: Loading());
    final title = sale ? (widget.initial?['orderId'] != null ? 'Convert order to sale' : 'New sale') : (isEdit ? '${tr('Edit purchase')}${invoiceNumber != null ? ' #$invoiceNumber' : ''}' : 'New purchase');
    final inCart = {for (final l in lines) l.productId: l};
    return Scaffold(
      appBar: AppBar(title: Text(tr(title)), actions: [IconButton(tooltip: tr('Scan barcode'), icon: const Icon(Icons.qr_code_scanner), onPressed: _scan)]),
      body: Column(children: [
        if (sale)
          ListTile(
            key: const Key('pos-customer'),
            leading: const Icon(Icons.person_outline),
            title: Text(customer == null ? tr('Select customer') : '${customer!['name']}'),
            subtitle: customer == null ? null : Text('${customer!['phone'] ?? ''}${balance != null ? ' · ${tr('Due')} ${sar(balance!.currentDue)}' : ''}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final c = await pickCustomer(context, allowAdd: sd!.can('allow_customer_create'));
              if (c == null) return;
              setState(() {
                customer = c;
                balance = null;
              });
              fetchCustomerBalance('${c['id']}').then((b) => mounted ? setState(() => balance = b) : null);
            },
          ),
        ExpansionTile(
          title: Text(sale ? (discount > 0 ? '${tr('Discount')} SAR ${discount.toStringAsFixed(2)}' : tr('Discount & notes')) : tr('Supplier details')),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          children: [
            if (!sale) ...[
              Autocomplete<String>(
                initialValue: TextEditingValue(text: party.text),
                optionsBuilder: (v) => suppliers.map((s) => '${s['name']}').where((n) => n.toLowerCase().contains(v.text.toLowerCase())),
                onSelected: (v) {
                  party.text = v;
                  final m = suppliers.where((s) => s['name'] == v).firstOrNull;
                  if (m?['phone'] != null && mobile.text.isEmpty) mobile.text = '${m!['phone']}';
                },
                fieldViewBuilder: (c, ctl, f, sub) {
                  ctl.addListener(() => party.text = ctl.text);
                  return TextField(key: const Key('pos-supplier'), controller: ctl, focusNode: f, decoration: InputDecoration(labelText: tr('Supplier name *')));
                },
              ),
              TextField(controller: mobile, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Mobile'))),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final d = await pickDate(context, memoDate == null ? DateTime.now() : DateTime.parse(memoDate!));
                      if (d != null) setState(() => memoDate = ymd(d));
                    },
                    child: Text(memoDate == null ? tr('Invoice date') : '${tr('Invoice date')}: $memoDate'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: Icon(attachmentUrl == null ? Icons.attach_file : Icons.check_circle, size: 18),
                  label: Text(tr('Memo')),
                  onPressed: () async {
                    final f = await pickAttachment(context);
                    if (f == null) return;
                    try {
                      final u = await uploadAttachment(f, 'purchases');
                      setState(() => attachmentUrl = u);
                    } catch (e) {
                      toastError(e);
                    }
                  },
                ),
              ]),
            ],
            if (sale)
              TextField(
                controller: discountC,
                enabled: !(sd!.restricted && sd!.maxDiscount <= 0),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Discount (SAR)'), helperText: sd!.restricted ? '${tr('Max')} ${sd!.maxDiscount}%' : null),
              ),
            TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            key: const Key('pos-search'),
            controller: search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: tr('Search products, barcode…'),
              suffixIcon: search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () { search.clear(); _loadPage(reset: true); }),
            ),
            onChanged: (_) {
              _deb?.cancel();
              _deb = Timer(const Duration(milliseconds: 250), () => _loadPage(reset: true));
            },
          ),
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _loadPage();
              return false;
            },
            child: ListView(children: [
              if (search.text.trim().isNotEmpty && !loading && products.isEmpty)
                ListTile(
                  leading: Icon(Icons.add_circle_outline, color: AppColors.primary),
                  title: Text('${tr('No Match Found')} — ${tr('Add')} "${search.text.trim()}" ${tr('as new product')}'),
                  onTap: () => _quickAdd(search.text.trim()),
                ),
              for (final p in products) _productRow(p, inCart['${p['id']}']),
              if (loading) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
            ]),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Material(
          elevation: 8,
          child: InkWell(
            key: const Key('pos-cart'),
            onTap: lines.isEmpty ? null : _review,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: lines.isEmpty
                  ? Text(tr('Tap a product to add it to the cart'), textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted))
                  : Row(children: [
                      CircleAvatar(radius: 14, child: Text('${lines.length}', style: const TextStyle(fontSize: 12))),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${lines.length} ${tr(lines.length == 1 ? 'item' : 'items')} · ${tr('Qty')} ${lines.fold<double>(0, (s, l) => s + l.qty).toStringAsFixed(0)}')),
                      Text(sar(total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      const SizedBox(width: 8),
                      Text(tr('Review'), style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
                    ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _productRow(Map<String, dynamic> p, PosLine? inCart) {
    final unit = toNum(sale ? p['price'] : (toNum(p['purchase_price']) != 0 ? p['purchase_price'] : p['price']));
    final stock = toNum(p['stock']);
    return ListTile(
      key: Key('pos-p-${p['id']}'),
      leading: p['image_url'] != null
          ? ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network('${p['image_url']}', width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.inventory_2_outlined)))
          : const Icon(Icons.inventory_2_outlined),
      title: Text('${p['name']}', maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text('${sar(unit)} · ${tr('Stock')} ${num2(stock)}${sd!.can('view_purchase_rate') && sale ? ' · ${tr('Buy')} ${num2(p['purchase_price'])}' : ''}',
          style: TextStyle(color: stock <= 0 ? AppColors.danger : null)),
      trailing: inCart == null
          ? IconButton(icon: Icon(Icons.add_circle, color: AppColors.primary), onPressed: () => _addOrInc(p))
          : Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => _setQty('${p['id']}', inCart.qty - 1)),
              Text(inCart.qty.toStringAsFixed(0), style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => _addOrInc(p)),
            ]),
      onTap: () => _addOrInc(p),
    );
  }

  void _review() {
    showSheet(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) {
          void up(VoidCallback f) {
            setState(f);
            set(() {});
          }

          return ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
            Row(children: [
              Expanded(child: Text('${tr('Review cart')} · ${lines.length}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              TextButton(onPressed: () => up(() => lines.clear()), child: Text(tr('Clear'))),
            ]),
            for (final l in [...lines])
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(children: [
                    Row(children: [
                      Expanded(child: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                      IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => up(() => lines.remove(l))),
                    ]),
                    Row(children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: l.qty.toStringAsFixed(l.qty % 1 == 0 ? 0 : 2),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: tr('Qty')),
                          onChanged: (v) => up(() {
                            l.qty = double.tryParse(v) ?? 0;
                            if (l.freeQty > l.qty) l.freeQty = l.qty;
                          }),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextFormField(
                          initialValue: l.price.toString(),
                          enabled: !sale || sd!.can('allow_price_change'),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: tr('Price')),
                          onChanged: (v) => up(() => l.price = double.tryParse(v) ?? 0),
                        ),
                      ),
                      if (sale) ...[
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextFormField(
                            initialValue: l.freeQty == 0 ? '' : l.freeQty.toStringAsFixed(0),
                            enabled: sd!.can('allow_free_products'),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(labelText: tr('Free')),
                            onChanged: (v) => up(() {
                              final f = (double.tryParse(v) ?? 0).floorToDouble();
                              l.freeQty = f < 0 ? 0 : (f > l.qty ? l.qty : f);
                            }),
                          ),
                        ),
                      ],
                    ]),
                    Align(alignment: Alignment.centerRight, child: Text(sar(l.paidQty * l.price), style: const TextStyle(fontWeight: FontWeight.w700))),
                  ]),
                ),
              ),
            KV('Subtotal', sar(subtotal)),
            if (lines.any((l) => l.freeQty > 0)) KV('Free value', sar(lines.fold<double>(0, (s, l) => s + l.freeQty * l.price))),
            if (sale) KV('Discount', sar(discount)),
            KV('VAT (incl. 15%)', sar(vatPortion)),
            KV('Total', sar(total), bold: true),
            if (sale && sd!.can('view_purchase_rate'))
              KV('Est. profit', sar(lines.fold<double>(0, (s, l) => s + l.paidQty * l.price - l.qty * l.cost) - discount)),
            if (sale) ...[
              const Divider(),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const Key('pos-paid'),
                    controller: paid,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    decoration: InputDecoration(labelText: tr('Paid amount')),
                    onChanged: (_) => set(() {}),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(onPressed: () => up(() => paid.text = total.toStringAsFixed(2)), child: Text(tr('Full'))),
              ]),
              Wrap(spacing: 6, children: [
                for (final m in const [['cash', 'Cash'], ['pos', 'POS'], ['bank', 'Bank'], ['due', 'Due'], ['mixed', 'Mixed']])
                  ChoiceChip(label: Text(tr(m[1])), selected: method == m[0], onSelected: (_) => up(() => method = m[0])),
              ]),
              KV('Due', sar(dueAmount), color: dueAmount > 0 ? AppColors.danger : null),
            ],
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton(
                  key: const Key('pos-complete'),
                  onPressed: saving ? null : () { Navigator.pop(c); _complete('save'); },
                  child: Text(tr(sale ? 'Complete Sale' : (isEdit ? 'Update Purchase' : 'Save Purchase'))),
                ),
              ),
              if (sale) ...[
                const SizedBox(width: 6),
                OutlinedButton.icon(onPressed: saving ? null : () { Navigator.pop(c); _complete('share'); }, icon: const Icon(Icons.share), label: Text(tr('Share'))),
              ],
            ]),
          ]);
        },
      ),
    );
  }
}
