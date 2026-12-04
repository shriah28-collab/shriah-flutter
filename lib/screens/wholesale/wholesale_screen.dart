// Port of src/routes/_app/store-admin.tsx (Wholesale): dashboard, sales, purchases, customers, payments, orders, expenses.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../pages.dart';
import 'invoice.dart';
import 'pos_screen.dart';
import '../low_stock_screen.dart';
import 'products_screen.dart';
import 'sales_return_screen.dart';
import 'stock_count_screen.dart';
import 'invoice_settings_screen.dart';
import 'website_screen.dart';
import 'sale_detail.dart';
import 'wh_data.dart';

const _tabs = [
  ['dashboard', 'Dashboard', 'wholesale.dashboard.view'],
  ['sales', 'Sale', 'wholesale.sale.view'],
  ['purchases', 'Purchase', 'wholesale.purchase.view'],
  ['customers', 'Customer', 'wholesale.customers.view'],
  ['payments', 'Payment', 'wholesale.payment.view'],
  ['orders', 'Order', 'wholesale.orders.view'],
  ['wexpense', 'W. Expense', 'wholesale.expense.view'],
  ['website', 'Website', 'wholesale.website.view'],
];

class WholesaleScreen extends StatefulWidget {
  const WholesaleScreen({super.key});

  /// One-shot tab to open next time (e.g. 'orders' from the notification bell).
  static String? initialTab;
  @override
  State<WholesaleScreen> createState() => _WholesaleScreenState();
}

class _WholesaleScreenState extends State<WholesaleScreen> {
  SdPerms? sd;
  int _v = 0; // bump to reload children

  @override
  void initState() {
    super.initState();
    salesDeliveryPerms().then((s) => mounted ? setState(() => sd = s) : null);
  }

  void bump() => setState(() => _v++);
  List<List<String>> _visibleTabs = [];

  @override
  Widget build(BuildContext context) {
    if (sd == null) return const Loading();
    final a = AppSession.instance.access!;
    final tabs = _tabs.where((t) {
      if (!a.can(t[2])) return false;
      if (t[0] == 'purchases' && !sd!.can('view_purchase_rate')) return false;
      if (t[0] == 'wexpense' && !sd!.can('allow_expense')) return false;
      if (t[0] == 'website' && a.isSalesDelivery) return false;
      return true;
    }).toList();
    _visibleTabs = tabs;
    if (tabs.isEmpty) return EmptyState('No wholesale access');
    final start = tabs.indexWhere((t) => t[0] == WholesaleScreen.initialTab);
    WholesaleScreen.initialTab = null;
    return DefaultTabController(
      length: tabs.length,
      initialIndex: start < 0 ? 0 : start,
      child: Column(children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in tabs) Tab(key: Key('wh-tab-${t[0]}'), text: tr(t[1]))]),
        ),
        Expanded(
          child: TabBarView(children: [
            for (final t in tabs) KeyedSubtree(key: ValueKey('${t[0]}-$_v'), child: _tab(t[0])),
          ]),
        ),
      ]),
    );
  }

  Future<void> _newSale([Map<String, dynamic>? initial]) async {
    if (await openPos(context, 'sale', initial: initial)) bump();
  }

  Future<void> _newPurchase() async {
    if (await openPos(context, 'purchase')) bump();
  }

  Future<void> _paymentIn([Map<String, dynamic>? c]) async {
    if (await paymentInDialog(context, sd!, customer: c)) bump();
  }

  Widget _tab(String k) {
    switch (k) {
      case 'dashboard':
        if (AppSession.instance.access!.isSalesDelivery) {
          return Builder(
            builder: (ctx) => _SdDashboard(
              onSale: _newSale,
              onPurchase: _newPurchase,
              onPaymentIn: _paymentIn,
              onTab: (key) {
                final i = _visibleTabs.indexWhere((t) => t[0] == key);
                if (i >= 0) DefaultTabController.of(ctx).animateTo(i);
              },
              onProducts: () => openPage(context, 'Products', (_) => const ProductsScreen()),
              onExpenses: sd!.can('allow_expense') ? () => openPage(context, 'W. Expense', (_) => WholesaleExpenses(sd: sd!)) : null,
            ),
          );
        }
        return _Dashboard(sd: sd!, onSale: _newSale, onPurchase: _newPurchase, onPaymentIn: _paymentIn, reload: bump);
      case 'sales':
        return TxnList(kind: 'sale', onNew: _newSale);
      case 'purchases':
        return TxnList(kind: 'purchase', onNew: _newPurchase);
      case 'customers':
        return CustomersTab(sd: sd!, onPaymentIn: _paymentIn);
      case 'payments':
        return PaymentsTab(onPaymentIn: _paymentIn);
      case 'orders':
        return OrdersTab(
          onConvert: (o) => _newSale({
            'partyName': o['customer_name'], 'partyMobile': o['customer_mobile'], 'orderId': o['id'], 'notes': o['notes'] ?? '',
            'items': [
              for (final it in (o['items'] as List? ?? []))
                {'product_id': it['id'] ?? it['product_id'] ?? '', 'name': it['name'], 'qty': toNum(it['qty']) == 0 ? 1 : toNum(it['qty']), 'price': toNum(it['price'])},
            ],
          }),
        );
      case 'wexpense':
        return WholesaleExpenses(sd: sd!);
      case 'website':
        return const WebsiteScreen();
    }
    return ComingSoon(k);
  }
}

// ---------------- Dashboard ----------------
class _Dashboard extends StatelessWidget {
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onSale;
  final Future<void> Function() onPurchase;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  final VoidCallback reload;
  const _Dashboard({required this.sd, required this.onSale, required this.onPurchase, required this.onPaymentIn, required this.reload});

  Future<Map<String, dynamic>> _load() async {
    final day = WorkingDate.instance.date;
    final start = DateTime.parse('${day}T00:00:00').toUtc().toIso8601String();
    final end = DateTime.parse('${day}T23:59:59.999').toUtc().toIso8601String();
    final r = await Future.wait<dynamic>([
      db.from('shop_orders').select('id').eq('status', 'pending').eq('is_deleted', false),
      db.from('shop_products_safe').select('price,purchase_price,stock,min_stock').eq('is_deleted', false),
      db.from('shop_sales').select('total,created_at').gte('created_at', start).lte('created_at', end).eq('is_deleted', false),
      db.from('shop_purchases').select('total,created_at').gte('created_at', start).lte('created_at', end).eq('is_deleted', false),
      db.from('pos_customers').select('opening_due').eq('is_active', true).eq('is_deleted', false),
      db.from('pos_payments').select('amount,kind'),
      db.from('shop_sales').select('total,due_amount,customer_id').eq('is_deleted', false),
      fetchWholesaleFinancials(),
    ]);
    double sum(List l, String k) => l.fold(0.0, (s, x) => s + toNum(x[k]));
    final products = rows(r[1]);
    final stockValue = products.fold<double>(0, (s, p) {
      final q = toNum(p['stock']) < 0 ? 0 : toNum(p['stock']);
      final cost = toNum(p['purchase_price']) != 0 ? toNum(p['purchase_price']) : toNum(p['price']);
      return s + q * cost;
    });
    final low = products.where((p) => toNum(p['stock']) <= 0 || (toNum(p['min_stock']) > 0 && toNum(p['stock']) <= toNum(p['min_stock']))).length;
    final neg = products.where((p) => toNum(p['stock']) < 0).length;
    final paidIn = rows(r[5]).where((p) => p['kind'] == 'payment_in').fold<double>(0, (s, p) => s + toNum(p['amount']));
    final due = sum(rows(r[4]), 'opening_due') + sum(rows(r[6]), 'due_amount') - paidIn;
    return {
      'pending': rows(r[0]).length, 'stock': stockValue, 'low': low, 'neg': neg,
      'sales': sum(rows(r[2]), 'total'), 'purchases': sum(rows(r[3]), 'total'), 'due': due < 0 ? 0 : due, 'fin': r[7],
    };
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: _load,
      builder: (context, d, reloadSelf) {
        final fin = d['fin'];
        return RefreshIndicator(
          onRefresh: () async => reloadSelf(),
          child: ListView(padding: const EdgeInsets.all(12), children: [
            Text('${tr('Business overview')} · ${WorkingDate.instance.date}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 2.3,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              children: [
                StatTile('Today sales', d['sales'], icon: Icons.shopping_bag_outlined),
                StatTile('Today purchase', d['purchases'], icon: Icons.local_shipping_outlined),
                StatTile('Customer due', d['due'], icon: Icons.account_balance_wallet_outlined, color: toNum(d['due']) > 0 ? AppColors.danger : null),
                StatTile('Stock value', d['stock'], icon: Icons.inventory_2_outlined),
                StatTile('Pending orders', d['pending'], money: false, icon: Icons.shopping_cart_outlined),
                StatTile('Warehouse value', (fin as WholesaleFinancials).warehouseValue, icon: Icons.warehouse_outlined),
              ],
            ),
            if (toNum(d['neg']) > 0)
              Card(color: AppColors.danger.withValues(alpha: .06), child: ListTile(leading: const Icon(Icons.error_outline, color: AppColors.danger), title: Text('⚠ ${d['neg']} ${tr('product(s) need stock update (negative stock)')}'))),
            if (toNum(d['low']) > 0)
              Card(color: Colors.amber.withValues(alpha: .08), child: ListTile(leading: const Icon(Icons.warning_amber, color: Colors.amber), title: Text('${d['low']} ${tr('product(s) low or out of stock')}'))),
            const SizedBox(height: 8),
            Text(tr('Quick actions'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _act(context, Icons.shopping_bag, 'New sale', () => onSale(), key: 'qa-sale'),
              if (sd.can('view_purchase_rate')) _act(context, Icons.local_shipping, 'New purchase', onPurchase, key: 'qa-purchase'),
              _act(context, Icons.account_balance_wallet, 'Payment In', () => onPaymentIn(), key: 'qa-payin'),
              if (sd.can('allow_customer_create'))
                _act(context, Icons.person_add_alt, 'Add customer', () async {
                  if (await addCustomerDialog(context) != null) reloadSelf();
                }),
              _act(context, Icons.inventory_2, 'Products', () => openPage(context, 'Products', (_) => const ProductsScreen())),
              _act(context, Icons.category, 'Categories', () => openPage(context, 'Categories', (_) => const CategoriesScreen())),
              _act(context, Icons.store, 'Suppliers', () => openPage(context, 'Suppliers', (_) => const SuppliersScreen())),
              if (sd.can('allow_sales_return')) _act(context, Icons.undo, 'Sales Return', () => openPage(context, 'Sales Return', (_) => const SalesReturnScreen()), key: 'qa-return'),
              _act(context, Icons.fact_check_outlined, 'Stock Count', () => openPage(context, 'Stock Count', (_) => const StockCountScreen())),
              if (AppSession.instance.access!.isAdmin) _act(context, Icons.receipt_long, 'Invoice Settings', () => openPage(context, 'Invoice Settings', (_) => const InvoiceSettingsScreen())),
              _act(context, Icons.warning_amber, 'Low Stock', () => openPage(context, 'Low Stock', (_) => const LowStockScreen())),
              if (AppSession.instance.access!.isAdmin)
                _act(context, Icons.upload_file, 'Import from Vyapar', () => launchUrl(Uri.parse('https://shriah.shop/store-admin'), mode: LaunchMode.externalApplication)),
            ]),
            const SizedBox(height: 12),
            RecentEntries(key: ValueKey(d.hashCode)),
          ]),
        );
      },
    );
  }

  Widget _act(BuildContext c, IconData i, String label, VoidCallback f, {String? key}) => SizedBox(
        width: (MediaQuery.of(c).size.width - 40) / 3,
        child: OutlinedButton(
          key: key == null ? null : Key(key),
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
          onPressed: f,
          child: Column(children: [Icon(i, color: AppColors.primary), const SizedBox(height: 4), Text(tr(label), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))]),
        ),
      );
}

/// Merged recent sales / purchases / payments (10 per page).
class RecentEntries extends StatefulWidget {
  const RecentEntries({super.key});
  @override
  State<RecentEntries> createState() => _RecentEntriesState();
}

class _RecentEntriesState extends State<RecentEntries> {
  final items = <Map<String, dynamic>>[];
  String? cursor;
  bool loading = false, done = false;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (loading || done) return;
    setState(() => loading = true);
    try {
      dynamic q(String t, String cols) {
        var x = db.from(t).select(cols);
        if (t != 'pos_payments') x = x.eq('is_deleted', false);
        if (cursor != null) x = x.lt('created_at', cursor!);
        return x.order('created_at', ascending: false).limit(10);
      }

      final r = await Future.wait<dynamic>([
        q('shop_sales', 'id,invoice_number,total,created_at,customer_name'),
        q('shop_purchases', 'id,invoice_number,total,created_at,supplier_name'),
        q('pos_payments', 'id,amount,created_at,kind,notes,customer:pos_customers(name)'),
      ]);
      final merged = [
        for (final s in rows(r[0])) {'kind': 'sale', 'id': s['id'], 'title': '${tr('Sale')} #${s['invoice_number']}', 'sub': s['customer_name'], 'amount': s['total'], 'at': s['created_at']},
        for (final s in rows(r[1])) {'kind': 'purchase', 'id': s['id'], 'title': '${tr('Purchase')} #${s['invoice_number']}', 'sub': s['supplier_name'], 'amount': s['total'], 'at': s['created_at']},
        for (final s in rows(r[2]))
          if (s['kind'] == 'payment_in' || s['kind'] == 'refund')
            {'kind': s['kind'], 'id': s['id'], 'title': tr(s['kind'] == 'refund' ? 'Refund' : 'Payment In'), 'sub': (s['customer'] as Map?)?['name'] ?? s['notes'], 'amount': s['amount'], 'at': s['created_at']},
      ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
      final page = merged.take(10).toList();
      items.addAll(page);
      if (page.isEmpty) {
        done = true;
      } else {
        cursor = '${page.last['at']}';
      }
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Recent entries',
      child: Column(children: [
        for (final e in items)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(e['kind'] == 'sale' ? Icons.shopping_bag_outlined : e['kind'] == 'purchase' ? Icons.local_shipping_outlined : Icons.payments_outlined,
                color: e['kind'] == 'sale' ? AppColors.primary : null),
            title: Text('${e['title']}'),
            subtitle: Text('${e['sub'] ?? ''} · ${fmtDateTime(e['at'])}', maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Text(sar(e['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
            onTap: () {
              if (e['kind'] == 'sale') showSaleDetail(context, '${e['id']}');
              if (e['kind'] == 'purchase') showPurchaseDetail(context, '${e['id']}');
            },
          ),
        if (loading) const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()),
        if (!loading && !done) TextButton(onPressed: _more, child: Text(tr('Load more'))),
        if (done && items.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(tr('No entries yet'))),
      ]),
    );
  }
}

// ---------------- Sales / Purchases list ----------------
class TxnList extends StatefulWidget {
  final String kind;
  final Future<void> Function() onNew;
  const TxnList({super.key, required this.kind, required this.onNew});
  @override
  State<TxnList> createState() => _TxnListState();
}

class _TxnListState extends State<TxnList> {
  final _k = GlobalKey<AsyncBodyState>();
  bool get sale => widget.kind == 'sale';
  String q = '';

  @override
  Widget build(BuildContext context) {
    final table = sale ? 'shop_sales' : 'shop_purchases';
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr(sale ? 'Search invoice or customer' : 'Search invoice or supplier')),
              onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(key: Key('new-${widget.kind}'), onPressed: () => widget.onNew(), icon: const Icon(Icons.add), label: Text(tr(sale ? 'New Sale' : 'New purchase'))),
        ]),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          key: _k,
          load: () async => rows(await db.from(table).select().eq('is_deleted', false).order('created_at', ascending: false).limit(200)),
          builder: (context, data, reload) {
            final list = data.where((r) => q.isEmpty || '${r['invoice_number']} ${r['customer_name'] ?? r['supplier_name'] ?? ''}'.toLowerCase().contains(q)).toList();
            if (list.isEmpty) return EmptyState(sale ? 'No sales yet.' : 'No purchases yet.');
            return RefreshIndicator(
              onRefresh: () async => reload(),
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: list.length,
                itemBuilder: (c, i) {
                  final r = list[i];
                  return Card(
                    child: ListTile(
                      key: Key('${widget.kind}-row-$i'),
                      onTap: () async {
                        if (sale) {
                          await showSaleDetail(context, '${r['id']}');
                        } else {
                          await showPurchaseDetail(context, '${r['id']}');
                        }
                      },
                      title: Text('#${r['invoice_number']}  ${r[sale ? 'customer_name' : 'supplier_name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${(r['items'] as List? ?? []).length} ${tr('items')} · ${fmtDateTime(r['created_at'])}${sale && toNum(r['due_amount']) > 0 ? ' · ${tr('Due')} ${num2(r['due_amount'])}' : ''}'),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('SAR ${toNum(r['total']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          iconSize: 18,
                          onSelected: (v) => _action(v, r, table, reload),
                          itemBuilder: (_) => [
                            if (sale) PopupMenuItem(value: 'share', child: Text(tr('Share invoice'))),
                            if (!sale) PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
                            PopupMenuItem(value: 'history', child: Text(tr('Edit history'))),
                            if (AppSession.instance.access!.isAdmin) PopupMenuItem(value: 'delete', child: Text(tr('Move to Recycle Bin'), style: const TextStyle(color: AppColors.danger))),
                          ],
                        ),
                      ]),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    ]);
  }

  Future<void> _action(String v, Map<String, dynamic> r, String table, VoidCallback reload) async {
    switch (v) {
      case 'share':
        await shareSaleInvoice(context, '${r['id']}');
      case 'edit':
        if (await openPos(context, 'purchase', editId: '${r['id']}')) reload();
      case 'history':
        await showEditHistory(context, table, '${r['id']}');
      case 'delete':
        if (!await confirm(context, 'Delete this ${widget.kind}?', message: tr('Stock will be restored. You can recover it from Recycle Bin.'), danger: true)) return;
        try {
          await softDelete(table, '${r['id']}');
          toast('Moved to Recycle Bin — stock restored');
          reload();
        } catch (e) {
          showActionError(e);
        }
    }
  }
}

// ---------------- Payment In ----------------
Future<bool> paymentInDialog(BuildContext context, SdPerms sd, {Map<String, dynamic>? customer}) async {
  if (!sd.can('allow_due_collection')) {
    toast('You do not have permission to collect dues', error: true);
    return false;
  }
  var c = customer ?? await pickCustomer(context, allowAdd: false);
  if (c == null || !context.mounted) return false;
  final bal = await fetchCustomerBalance('${c['id']}').catchError((_) => PosBalance(0, 0, 0, 0));
  if (!context.mounted) return false;
  final amount = TextEditingController(), notes = TextEditingController();
  var method = 'cash';
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) {
        final amt = double.tryParse(amount.text) ?? 0;
        return AlertDialog(
          title: Text('${tr('Payment In')} · ${c['name']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              KV('Current due', sar(bal.currentDue), color: bal.currentDue > 0 ? AppColors.danger : null),
              TextField(
                key: const Key('payin-amount'),
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Amount')),
                onChanged: (_) => set(() {}),
              ),
              Wrap(spacing: 6, children: [
                for (final m in const [['cash', 'Cash'], ['bank', 'Bank'], ['pos', 'POS']]) ChoiceChip(label: Text(tr(m[1])), selected: method == m[0], onSelected: (_) => set(() => method = m[0])),
              ]),
              TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
              if (amt > 0) KV('Due after', sar(bal.currentDue - amt)),
              if (amt > bal.currentDue && bal.currentDue >= 0 && amt > 0)
                Text('${tr('Overpayment of')} ${sar(amt - bal.currentDue)} ${tr('will be kept as credit balance.')}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
            FilledButton(
              key: const Key('payin-save'),
              onPressed: () async {
                final a = double.tryParse(amount.text) ?? 0;
                if (a <= 0) return toast('Enter amount', error: true);
                try {
                  await db.from('pos_payments').insert({'customer_id': c['id'], 'amount': a, 'method': method, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'kind': 'payment_in'});
                  toast('Payment recorded');
                  if (d.mounted) Navigator.pop(d, true);
                } catch (e) {
                  showActionError(e);
                }
              },
              child: Text(tr('Save')),
            ),
          ],
        );
      },
    ),
  );
  return ok == true;
}

class PaymentsTab extends StatelessWidget {
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const PaymentsTab({super.key, required this.onPaymentIn});
  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => rows(await db.from('pos_payments').select('id,amount,method,kind,notes,created_at,customer:pos_customers(name)').order('created_at', ascending: false).limit(200)),
      builder: (context, data, reload) => ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: ListTile(
            title: Text(tr('Record customer payment'), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(tr('Apply a payment against open dues or as advance.')),
            trailing: FilledButton.icon(key: const Key('payments-payin'), onPressed: () => onPaymentIn(), icon: const Icon(Icons.account_balance_wallet), label: Text(tr('Payment In'))),
          ),
        ),
        if (data.isEmpty) EmptyState('No payments yet.'),
        for (final p in data)
          ListTile(
            leading: Icon(p['kind'] == 'refund' ? Icons.undo : Icons.call_received, color: p['kind'] == 'payment_in' ? AppColors.primary : null),
            title: Text('${(p['customer'] as Map?)?['name'] ?? '—'}'),
            subtitle: Text('${tr('${p['kind']}')} · ${'${p['method'] ?? ''}'.toUpperCase()} · ${fmtDateTime(p['created_at'])}${p['notes'] != null ? '\n${p['notes']}' : ''}'),
            trailing: Text(sar(p['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
      ]),
    );
  }
}

// ---------------- Customers ----------------
class CustomersTab extends StatefulWidget {
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const CustomersTab({super.key, required this.sd, required this.onPaymentIn});
  @override
  State<CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<CustomersTab> {
  String q = '';
  bool dueOnly = false;

  Future<(List<Map<String, dynamic>>, Map<String, double>)> _load() async {
    final r = await Future.wait<dynamic>([
      db.from('pos_customers').select('id,name,phone,alias,opening_due,notes,is_active,created_at,tags,address,vat_number').eq('is_deleted', false).order('name').limit(2000),
      posDueMap(),
    ]);
    return (rows(r[0]), r[1] as Map<String, double>);
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(List<Map<String, dynamic>>, Map<String, double>)>(
      load: _load,
      builder: (context, d, reload) {
        final (all, due) = d;
        final t = q.toLowerCase();
        final list = all.where((c) => (t.isEmpty || '${c['name']} ${c['phone'] ?? ''} ${c['alias'] ?? ''}'.toLowerCase().contains(t)) && (!dueOnly || (due['${c['id']}'] ?? 0) > 0.009)).toList();
        final totalDue = due.values.where((v) => v > 0).fold<double>(0, (s, v) => s + v);
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(children: [
              Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search customer name or mobile')), onChanged: (v) => setState(() => q = v.trim()))),
              if (widget.sd.can('allow_customer_create'))
                IconButton.filled(
                  key: const Key('cust-add'),
                  onPressed: () async {
                    if (await addCustomerDialog(context) != null) reload();
                  },
                  icon: const Icon(Icons.person_add_alt),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              FilterChip(label: Text(tr('Due only')), selected: dueOnly, onSelected: (v) => setState(() => dueOnly = v)),
              const Spacer(),
              Text('${list.length} · ${tr('Total due')} ${sar(totalDue)}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          Expanded(
            child: list.isEmpty
                ? EmptyState('No customers')
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (c, i) {
                      final x = list[i];
                      final d = due['${x['id']}'] ?? 0;
                      return ListTile(
                        key: Key('cust-row-$i'),
                        title: Text('${x['name']}'),
                        subtitle: Text('${x['phone'] ?? ''}'),
                        trailing: Text(sar(d), style: TextStyle(fontWeight: FontWeight.w700, color: d > 0.009 ? AppColors.danger : (d < -0.009 ? AppColors.primary : null))),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CustomerStatement(customer: x, sd: widget.sd, onPaymentIn: widget.onPaymentIn)));
                          reload();
                        },
                      );
                    },
                  ),
          ),
        ]);
      },
    );
  }
}

class CustomerStatement extends StatefulWidget {
  final Map<String, dynamic> customer;
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const CustomerStatement({super.key, required this.customer, required this.sd, required this.onPaymentIn});
  @override
  State<CustomerStatement> createState() => _CustomerStatementState();
}

class _CustomerStatementState extends State<CustomerStatement> {
  final _k = GlobalKey<AsyncBodyState>();
  late Map<String, dynamic> c = widget.customer;

  Future<(PosBalance, List<Map<String, dynamic>>)> _load() async {
    final id = '${c['id']}';
    final r = await Future.wait<dynamic>([
      fetchCustomerBalance(id),
      db.from('shop_sales').select('id,invoice_number,total,paid_amount,due_amount,txn_date,created_at,status,payment_method').eq('customer_id', id).eq('is_deleted', false).order('created_at').order('id'),
      db.from('pos_payments').select('id,amount,allocated_amount,method,txn_date,created_at,kind,notes,sale_id').eq('customer_id', id).order('created_at').order('id'),
    ]);
    return _last = (r[0] as PosBalance, customerStatementLedger(toNum(c['opening_due']).toDouble(), rows(r[1]), rows(r[2])));
  }

  (PosBalance, List<Map<String, dynamic>>)? _last;

  Future<void> _pdf() async {
    final d = _last;
    if (d == null) return;
    final (b, ledger) = d;
    try {
      await sharePdf('statement-${'${c['name']}'.replaceAll(RegExp(r'[^\w-]+'), '_')}-${riyadhToday()}.pdf', [
        pdfHeader('Customer Statement', subtitle: '${c['name']}${c['phone'] != null ? ' · ${c['phone']}' : ''}', branch: 'Wholesale'),
        pdfTable(['Date', 'Details', 'Note', 'Debit', 'Credit', 'Balance'], [
          ['', 'Opening balance', '', '', '', xMoney(b.opening)],
          for (final e in ledger) [fmtDate(e['ts']), '${e['label']}', '${e['sub'] ?? ''}', toNum(e['debit']) > 0 ? xMoney(e['debit']) : '', toNum(e['credit']) > 0 ? xMoney(e['credit']) : '', xMoney(e['balance'])],
        ], right: {3, 4, 5}, widths: {0: 1.2, 1: 1.6, 2: 2.2, 3: 1.1, 4: 1.1, 5: 1.2}),
        pdfSummary([['Opening', xMoney(b.opening)], ['Total sales', xMoney(b.totalSales)], ['Total paid', xMoney(b.totalPaid)], ['Current due', xMoney(b.currentDue)]]),
      ], text: 'Statement · ${c['name']}');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _editOpening() async {
    final v = await promptText(context, 'Opening balance', initial: '${c['opening_due'] ?? 0}');
    if (v == null) return;
    final next = double.tryParse(v);
    if (next == null) return toast('Enter a valid number', error: true);
    final old = toNum(c['opening_due']).toDouble();
    if (next == old) return;
    if (!mounted || !await confirm(context, 'Update opening balance?', message: 'Change from SAR ${old.toStringAsFixed(2)} to SAR ${next.toStringAsFixed(2)}. ${tr('Ledger history stays intact; only the base balance changes.')}', ok: 'Update')) return;
    try {
      await db.from('pos_customers').update({'opening_due': next}).eq('id', c['id']);
      await db.from('pos_customer_opening_edits').insert({'customer_id': c['id'], 'old_value': old, 'new_value': next, 'note': null});
      setState(() => c = {...c, 'opening_due': next});
      toast('Opening balance updated');
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${c['name']}'), actions: [
        IconButton(
          tooltip: tr('Edit'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: () async {
            final r = await addCustomerDialog(context, editing: c);
            if (r != null) {
              setState(() => c = r);
              _k.currentState?.reload();
            }
          },
        ),
        IconButton(tooltip: tr('Statement PDF'), icon: const Icon(Icons.picture_as_pdf_outlined), onPressed: _pdf),
        if (c['phone'] != null)
          IconButton(icon: const Icon(Icons.call_outlined), onPressed: () => launchUrl(Uri.parse('tel:${c['phone']}'))),
      ]),
      floatingActionButton: FloatingActionButton.extended(heroTag: null, 
        key: const Key('stmt-payin'),
        onPressed: () async {
          await widget.onPaymentIn(c);
          _k.currentState?.reload();
        },
        icon: const Icon(Icons.account_balance_wallet),
        label: Text(tr('Payment In')),
      ),
      body: AsyncBody<(PosBalance, List<Map<String, dynamic>>)>(
        key: _k,
        load: _load,
        builder: (context, d, reload) {
          final (b, ledger) = d;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            SectionCard(
              title: 'Balance',
              child: Column(children: [
                Row(children: [
                  Expanded(child: KV('Opening', sar(b.opening))),
                  if (AppSession.instance.access!.isAdmin) IconButton(icon: const Icon(Icons.edit, size: 18), onPressed: _editOpening),
                ]),
                KV('Total sales', sar(b.totalSales)),
                KV('Total paid', sar(b.totalPaid)),
                KV('Current due', sar(b.currentDue), bold: true, color: b.currentDue > 0 ? AppColors.danger : null),
              ]),
            ),
            SectionCard(
              title: 'Statement',
              child: Column(children: [
                if (ledger.isEmpty) Text(tr('No transactions yet')),
                for (final e in ledger.reversed)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${e['label']}'),
                    subtitle: Text('${fmtDate(e['ts'])} · ${e['sub']}'),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(toNum(e['debit']) > 0 ? '+${num2(e['debit'])}' : '−${num2(e['credit'])}', style: TextStyle(fontWeight: FontWeight.w700, color: toNum(e['debit']) > 0 ? AppColors.danger : AppColors.primary)),
                      Text(num2(e['balance']), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    ]),
                    onTap: '${e['key']}'.startsWith('sale:') ? () => showSaleDetail(context, '${e['key']}'.substring(5)) : null,
                  ),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

/// customer-statement-ledger.ts
List<Map<String, dynamic>> customerStatementLedger(double opening, List<Map<String, dynamic>> sales, List<Map<String, dynamic>> payments) {
  final items = <Map<String, dynamic>>[];
  for (final s in sales) {
    if (s['is_deleted'] == true || s['status'] == 'cancelled') continue;
    items.add({'key': 'sale:${s['id']}', 'ts': '${s['created_at']}', 'label': 'Sale #${s['invoice_number']}', 'sub': 'Paid ${toNum(s['paid_amount']).toStringAsFixed(2)} · Due ${toNum(s['due_amount']).toStringAsFixed(2)}', 'debit': toNum(s['total']), 'credit': 0});
    if (toNum(s['paid_amount']) > 0) {
      items.add({'key': 'sale-payment:${s['id']}', 'ts': '${s['created_at']}', 'label': 'Sale payment', 'sub': 'Via ${s['payment_method']}', 'debit': 0, 'credit': toNum(s['paid_amount'])});
    }
  }
  for (final p in payments) {
    if (p['kind'] == 'sale_partial') continue;
    items.add({
      'key': 'payment:${p['id']}', 'ts': '${p['created_at']}', 'label': p['kind'] == 'refund' ? 'Refund' : 'Payment In', 'sub': p['notes'] ?? 'via ${p['method']}',
      'debit': 0, 'credit': p['kind'] == 'payment_in' ? unallocatedPaymentAmount(p) : toNum(p['amount']),
    });
  }
  // stable sort by ts
  final idx = {for (var i = 0; i < items.length; i++) items[i]: i};
  items.sort((a, b) {
    final c = '${a['ts']}'.compareTo('${b['ts']}');
    return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
  });
  var bal = (opening * 100).round();
  for (final it in items) {
    bal += (toNum(it['debit']) * 100).round() - (toNum(it['credit']) * 100).round();
    it['balance'] = bal / 100;
  }
  return items;
}

// ---------------- Orders ----------------
const _orderStatuses = ['pending', 'backorder', 'confirmed', 'preparing', 'delivered', 'cancelled'];

class OrdersTab extends StatefulWidget {
  final void Function(Map<String, dynamic>) onConvert;
  const OrdersTab({super.key, required this.onConvert});
  @override
  State<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<OrdersTab> {
  String status = 'all';

  String _msg(Map<String, dynamic> o) {
    final items = (o['items'] as List? ?? []).map((it) => '• ${it['name']} × ${num2(it['qty'])} = SAR ${(toNum(it['qty']) * toNum(it['price'])).toStringAsFixed(2)}').join('\n');
    return 'Order #${o['order_number']}\n${o['customer_name'] ?? ''}\n$items\nTotal: SAR ${toNum(o['total']).toStringAsFixed(2)}\nStatus: ${o['status']}';
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          for (final s in ['all', ..._orderStatuses])
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(tr(s == 'all' ? 'All statuses' : s)), selected: status == s, onSelected: (_) => setState(() => status = s))),
        ]),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          key: ValueKey(status),
          load: () async {
            var q = db.from('shop_orders').select().eq('is_deleted', false);
            if (status != 'all') q = q.eq('status', status);
            return rows(await q.order('created_at', ascending: false).limit(200));
          },
          builder: (context, data, reload) {
            if (data.isEmpty) return EmptyState('No orders');
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final o in data)
                Card(
                  child: ListTile(
                    title: Text('#${o['order_number']} · ${o['customer_name'] ?? ''}'),
                    subtitle: Text('${(o['items'] as List? ?? []).length} ${tr('items')} · ${fmtDateTime(o['created_at'])}\n${o['customer_address'] ?? ''}'),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(sar(o['total']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Pill(tr('${o['status']}')),
                    ]),
                    onTap: () => _detail(o, reload),
                  ),
                ),
            ]);
          },
        ),
      ),
    ]);
  }

  void _detail(Map<String, dynamic> o, VoidCallback reload) {
    showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        Text('${tr('Order')} #${o['order_number']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        KV('Customer', '${o['customer_name'] ?? ''}'),
        KV('Mobile', '${o['customer_mobile'] ?? ''}'),
        if (o['customer_address'] != null) KV('Address', '${o['customer_address']}'),
        if (o['notes'] != null) KV('Notes', '${o['notes']}'),
        const Divider(),
        for (final it in (o['items'] as List? ?? [])) KV('${it['name']} × ${num2(it['qty'])}', 'SAR ${(toNum(it['qty']) * toNum(it['price'])).toStringAsFixed(2)}'),
        KV('Total', sar(o['total']), bold: true),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(isExpanded: true, 
          initialValue: o['status']?.toString(),
          decoration: InputDecoration(labelText: tr('Status')),
          items: [for (final s in _orderStatuses) DropdownMenuItem(value: s, child: Text(tr(s)))],
          onChanged: (v) async {
            try {
              await db.from('shop_orders').update({'status': v}).eq('id', o['id']);
              toast('Order updated');
              if (c.mounted) Navigator.pop(c);
              reload();
            } catch (e) {
              toastError(e);
            }
          },
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () {
                Navigator.pop(c);
                widget.onConvert(o);
              },
              icon: const Icon(Icons.arrow_forward),
              label: Text(tr('Convert')),
            ),
          ),
          const SizedBox(width: 8),
          if (o['customer_mobile'] != null)
            OutlinedButton.icon(
              onPressed: () {
                var p = '${o['customer_mobile']}'.replaceAll(RegExp(r'\D'), '');
                if (p.startsWith('05')) p = '966${p.substring(1)}';
                launchUrl(Uri.parse('https://wa.me/$p?text=${Uri.encodeComponent(_msg(o))}'), mode: LaunchMode.externalApplication);
              },
              icon: const Icon(Icons.chat),
              label: const Text('WhatsApp'),
            ),
          if (AppSession.instance.access!.isAdmin)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
              onPressed: () async {
                if (!await confirm(c, 'Delete order?', danger: true)) return;
                try {
                  await softDelete('shop_orders', '${o['id']}');
                  toast('#${o['order_number']} moved to Recycle Bin');
                  if (c.mounted) Navigator.pop(c);
                  reload();
                } catch (e) {
                  showActionError(e);
                }
              },
            ),
        ]),
      ]),
    );
  }
}

// ---------------- Wholesale expenses ----------------
class WholesaleExpenses extends StatefulWidget {
  final SdPerms sd;
  const WholesaleExpenses({super.key, required this.sd});
  @override
  State<WholesaleExpenses> createState() => _WholesaleExpensesState();
}

class _WholesaleExpensesState extends State<WholesaleExpenses> {
  String range = 'month';
  final _k = GlobalKey<AsyncBodyState>();

  (String?, String?) get _span {
    final t = DateTime.parse(riyadhToday());
    switch (range) {
      case 'today':
        return (ymd(t), ymd(t));
      case 'week':
        return (ymd(t.subtract(const Duration(days: 6))), ymd(t));
      case 'month':
        return (ymd(DateTime(t.year, t.month, 1)), ymd(t));
    }
    return (null, null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(heroTag: null, 
        key: const Key('wexp-add'),
        onPressed: () async {
          if (await expenseForm(context, widget.sd)) _k.currentState?.reload();
        },
        icon: const Icon(Icons.add),
        label: Text(tr('Add expense')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 6, children: [
            for (final r in const [['today', 'Today'], ['week', 'This week'], ['month', 'This month'], ['all', 'All']])
              ChoiceChip(label: Text(tr(r[1])), selected: range == r[0], onSelected: (_) => setState(() => range = r[0])),
          ]),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            key: _k,
            load: () async {
              final (f0, f1) = _span;
              var q = db.from('wholesale_expenses').select('id,expense_date,category,category_id,amount,payment_method,paid_from,customer_id,bank_account,notes,reference_no,created_by,created_at,customer:pos_customers!wholesale_expenses_customer_id_fkey(name)').eq('is_deleted', false);
              if (f0 != null) q = q.gte('expense_date', f0);
              if (f1 != null) q = q.lte('expense_date', f1);
              return rows(await q.order('expense_date', ascending: false).order('created_at', ascending: false).limit(1000));
            },
            builder: (context, data, reload) {
              final total = data.fold<double>(0, (s, r) => s + toNum(r['amount']));
              final byCat = <String, double>{};
              for (final r in data) {
                byCat['${r['category']}'] = (byCat['${r['category']}'] ?? 0) + toNum(r['amount']);
              }
              return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 90), children: [
                StatTile('Total expense', total, icon: Icons.receipt_long),
                if (byCat.isNotEmpty)
                  SectionCard(title: 'By category', child: Column(children: [for (final e in byCat.entries) KV(e.key, sar(e.value))])),
                if (data.isEmpty) EmptyState('No expenses'),
                for (final r in data)
                  Card(
                    child: ListTile(
                      title: Text('${r['category']}'),
                      subtitle: Text('${r['expense_date']} · ${_paidText(r)}${r['notes'] != null ? '\n${r['notes']}' : ''}'),
                      trailing: Text(sar(r['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      onTap: () => _detail(r, reload),
                    ),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }

  String _paidText(Map r) {
    const l = {'cash': 'Cash', 'bank': 'Bank', 'customer': 'Customer'};
    final base = tr(l[r['paid_from']] ?? '${r['paid_from']}');
    if (r['paid_from'] == 'customer' && (r['customer'] as Map?)?['name'] != null) return '$base • ${(r['customer'] as Map)['name']}';
    if (r['paid_from'] == 'bank' && r['bank_account'] != null) return '$base • ${r['bank_account']}';
    return base;
  }

  void _detail(Map<String, dynamic> r, VoidCallback reload) {
    showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        KV('Category', '${r['category']}'),
        KV('Expense date', '${r['expense_date']}'),
        KV('Amount', sar(r['amount']), bold: true),
        KV('Paid from', _paidText(r)),
        if (r['reference_no'] != null) KV('Reference', '${r['reference_no']}'),
        if (r['notes'] != null) KV('Notes', '${r['notes']}'),
        KV('Created', fmtDateTime(r['created_at'])),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(c);
                if (await expenseForm(context, widget.sd, initial: r)) reload();
              },
              icon: const Icon(Icons.edit),
              label: Text(tr('Edit')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                if (!await confirm(c, 'Delete this expense?', message: r['paid_from'] == 'customer' ? tr("The customer's due adjustment will be reversed.") : tr('The deduction will be reversed.'), danger: true)) return;
                try {
                  await db.from('wholesale_expenses').update({'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': AppSession.instance.user!.id}).eq('id', r['id']);
                  toast('Expense deleted — balances restored');
                  if (c.mounted) Navigator.pop(c);
                  reload();
                } catch (e) {
                  showActionError(e);
                }
              },
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('Delete')),
            ),
          ),
        ]),
      ]),
    );
  }
}

Future<bool> expenseForm(BuildContext context, SdPerms sd, {Map<String, dynamic>? initial}) async {
  final cats = rows(await db.from('wholesale_expense_categories').select('id,name').eq('is_active', true).order('sort_order'));
  if (initial?['category_id'] != null && !cats.any((c) => c['id'] == initial!['category_id'])) {
    cats.add({'id': initial!['category_id'], 'name': '${initial['category']} (archived)'});
  }
  if (!context.mounted) return false;
  var date = '${initial?['expense_date'] ?? riyadhToday()}';
  String? catId = initial?['category_id']?.toString();
  var paidFrom = '${initial?['paid_from'] ?? 'cash'}';
  Map<String, dynamic>? cust = initial?['customer_id'] == null ? null : {'id': initial!['customer_id'], 'name': (initial['customer'] as Map?)?['name'] ?? ''};
  double? custDue;
  final amount = TextEditingController(text: initial == null ? '' : '${initial['amount']}');
  final bank = TextEditingController(text: '${initial?['bank_account'] ?? ''}');
  final ref = TextEditingController(text: '${initial?['reference_no'] ?? ''}');
  final notes = TextEditingController(text: '${initial?['notes'] ?? ''}');
  Future<void> loadDue(void Function(void Function()) set) async {
    if (cust == null) return;
    final d = await db.rpc('wh_customer_due', params: {'_customer': cust!['id'], '_exclude_expense': initial?['id']});
    set(() => custDue = toNum(d).toDouble());
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, set) {
      if (cust != null && custDue == null) loadDue(set);
      return AlertDialog(
        title: Text(tr(initial == null ? 'Add expense' : 'Edit expense')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            OutlinedButton(
              onPressed: () async {
                final x = await pickDate(d, DateTime.parse(date));
                if (x != null) set(() => date = ymd(x));
              },
              child: Text('${tr('Expense date')}: $date'),
            ),
            DropdownButtonFormField<String>(isExpanded: true, 
              key: const Key('wexp-cat'),
              initialValue: catId,
              decoration: InputDecoration(labelText: tr('Category')),
              items: [for (final c in cats) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}'))],
              onChanged: (v) => set(() => catId = v),
            ),
            TextField(key: const Key('wexp-amount'), controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Amount'))),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final p in const [['cash', 'Cash'], ['bank', 'Bank'], ['customer', 'Customer']])
                ChoiceChip(label: Text(tr(p[1])), selected: paidFrom == p[0], onSelected: (_) => set(() => paidFrom = p[0])),
            ]),
            if (paidFrom == 'bank') TextField(controller: bank, decoration: InputDecoration(labelText: tr('Bank account'))),
            if (paidFrom == 'customer')
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(cust == null ? tr('Select customer') : '${cust!['name']}'),
                subtitle: custDue == null ? null : Text('${tr('Outstanding due')}: ${sar(custDue)}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final c = await pickCustomer(d, allowAdd: false);
                  if (c != null) {
                    set(() {
                      cust = c;
                      custDue = null;
                    });
                  }
                },
              ),
            TextField(controller: ref, decoration: InputDecoration(labelText: tr('Reference no'))),
            TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
          FilledButton(
            key: const Key('wexp-save'),
            onPressed: () async {
              try {
                if (!sd.can('allow_expense')) throw Exception('You do not have permission to add expenses');
                if (initial == null && date.compareTo(riyadhToday()) < 0 && !sd.can('allow_backdated')) throw Exception('Backdated entries are not allowed for your account');
                final cat = cats.where((c) => '${c['id']}' == catId).firstOrNull;
                if (cat == null) throw Exception('Select a category');
                final amt = double.tryParse(amount.text) ?? 0;
                if (!(amt > 0)) throw Exception('Enter an amount greater than 0');
                if (paidFrom == 'customer') {
                  if (cust == null) throw Exception('Select a customer');
                  final due = custDue ?? 0;
                  if (due <= 0) throw Exception('No outstanding due available — this customer currently has no outstanding due to adjust.');
                  if (amt > due) throw Exception("Expense amount cannot exceed the customer's outstanding due (maximum SAR ${due.toStringAsFixed(2)}).");
                }
                String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
                final payload = {
                  'expense_date': date, 'category_id': cat['id'], 'category': '${cat['name']}'.replaceAll(RegExp(r' \(archived\)$'), ''), 'amount': amt,
                  'paid_from': paidFrom, 'payment_method': paidFrom == 'customer' ? 'other' : paidFrom,
                  'customer_id': paidFrom == 'customer' ? cust!['id'] : null,
                  'bank_account': paidFrom == 'bank' ? t(bank) : null,
                  'reference_no': t(ref), 'notes': t(notes),
                };
                if (initial == null) {
                  await db.from('wholesale_expenses').insert({...payload, 'created_by': AppSession.instance.user!.id});
                } else {
                  await db.from('wholesale_expenses').update(payload).eq('id', initial['id']);
                }
                toast(initial == null ? 'Expense saved' : 'Expense updated');
                if (d.mounted) Navigator.pop(d, true);
              } catch (e) {
                showActionError(e);
              }
            },
            child: Text(tr('Save')),
          ),
        ],
      );
    }),
  );
  return ok == true;
}


/// SalesDeliveryDashboard (store-admin.tsx) — quick actions, today's counts, recent entries.
class _SdDashboard extends StatelessWidget {
  final VoidCallback onSale, onPurchase, onProducts;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  final void Function(String) onTab;
  final VoidCallback? onExpenses;
  const _SdDashboard({required this.onSale, required this.onPurchase, required this.onPaymentIn, required this.onTab, required this.onProducts, this.onExpenses});

  Future<(Map<String, int>, List<Map<String, dynamic>>)> _load() async {
    final w = WorkingDate.instance.date;
    final start = DateTime.parse('${w}T00:00:00+03:00').toUtc().toIso8601String(), end = DateTime.parse('${w}T23:59:59+03:00').toUtc().toIso8601String();
    final r = await Future.wait<dynamic>([
      db.from('shop_orders').select('id').eq('status', 'pending').eq('is_deleted', false),
      db.from('shop_sales').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false),
      db.from('shop_purchases').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false),
      db.from('shop_sales').select('id,invoice_number,total,created_at,customer_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('shop_purchases').select('id,total,created_at,party_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('pos_payments').select('id,amount,created_at,kind,notes').eq('kind', 'payment_in').order('created_at', ascending: false).limit(8),
    ]);
    final items = <Map<String, dynamic>>[
      for (final x in rows(r[3])) {'kind': 'Sale', 'title': x['customer_name'] ?? 'Invoice #${x['invoice_number'] ?? ''}', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[4])) {'kind': 'Purchase', 'title': x['party_name'] ?? 'Purchase', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[5])) {'kind': 'Payment In', 'title': x['notes'] ?? 'Payment received', 'amount': toNum(x['amount']), 'at': '${x['created_at']}'},
    ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    return ({'pending': (r[0] as List).length, 'sales': (r[1] as List).length, 'purchases': (r[2] as List).length}, items.take(12).toList());
  }

  @override
  Widget build(BuildContext context) => AsyncBody<(Map<String, int>, List<Map<String, dynamic>>)>(
        load: _load,
        builder: (context, d, reload) {
          final (c, recent) = d;
          Widget tile(IconData i, String l, VoidCallback? f, {int? badge, bool primary = false}) => Card(
                color: primary ? AppColors.primary.withValues(alpha: .06) : null,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: f,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Icon(i, color: primary ? AppColors.primary : AppColors.muted),
                      const SizedBox(width: 8),
                      Expanded(child: Text(tr(l), style: const TextStyle(fontWeight: FontWeight.w600))),
                      if ((badge ?? 0) > 0) Badge(label: Text('$badge')),
                    ]),
                  ),
                ),
              );
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.all(12), children: [
              Text(tr('Quick actions'), style: const TextStyle(fontWeight: FontWeight.w700)),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 3,
                children: [
                  tile(Icons.shopping_bag_outlined, 'New Sale', onSale, primary: true),
                  tile(Icons.local_shipping_outlined, 'Purchase', onPurchase),
                  tile(Icons.account_balance_wallet_outlined, 'Payment In', () => onPaymentIn()),
                  tile(Icons.people_outline, 'Customers', () => onTab('customers')),
                  tile(Icons.shopping_cart_outlined, 'Pending Orders', () => onTab('orders'), badge: c['pending']),
                  tile(Icons.inventory_2_outlined, 'Products', onProducts),
                  if (onExpenses != null) tile(Icons.receipt_outlined, 'Expenses', onExpenses),
                ],
              ),
              const SizedBox(height: 8),
              Text(tr("Today's activity"), style: const TextStyle(fontWeight: FontWeight.w700)),
              Row(children: [
                Expanded(child: StatTile('Sales today', c['sales'], money: false)),
                Expanded(child: StatTile('Purchases today', c['purchases'], money: false)),
                Expanded(child: StatTile('Pending orders', c['pending'], money: false)),
              ]),
              const SizedBox(height: 8),
              Text(tr('Recent entries'), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (recent.isEmpty) EmptyState('No recent activity'),
              for (final r in recent)
                ListTile(
                  dense: true,
                  title: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${tr('${r['kind']}')} · ${fmtDateTime(r['at'])}'),
                  trailing: Text(sar(r['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ]),
          );
        },
      );
}
