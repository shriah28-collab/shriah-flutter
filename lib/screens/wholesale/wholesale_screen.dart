// Port of src/routes/_app/store-admin.tsx (Wholesale): dashboard, sales, purchases, customers, payments, orders, expenses.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/lucide.dart';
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
import 'products_screen.dart';
import 'sales_return_screen.dart';
import 'stock_count_screen.dart';
import 'invoice_settings_screen.dart';
import 'website_screen.dart';
import 'sale_detail.dart';
import 'share_pictures.dart';
import '../settings_screen.dart' show RecycleBinScreen;
import '../../core/log.dart';
import 'wh_data.dart';
import 'wh_tools.dart';
import '../../logic/profit.dart';
import '../../ui/offline_bar.dart';
import '../../core/num_input.dart';
import '../../logic/payments.dart';
import '../../ui/load_state.dart';
import '../../ui/kept_pages.dart';
import '../../data/books.dart';

part 'wholesale_lists.dart';
part 'wholesale_customers.dart';
part 'wholesale_customer_statement.dart';
part 'wholesale_orders.dart';
part 'wholesale_expenses.dart';

const _tabIcons = {
  'dashboard': Lucide.layoutGrid,
  'sales': Lucide.shoppingBag,
  'purchases': Lucide.truck,
  'customers': Lucide.users,
  'payments': Lucide.wallet,
  'orders': Lucide.shoppingCart,
  'wexpense': Lucide.receipt,
  'website': Lucide.globe,
};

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

  static void goTab(BuildContext context, String key) {
    final st = context.findAncestorStateOfType<_WholesaleScreenState>();
    final i = st?._visibleTabs.indexWhere((t) => t[0] == key) ?? -1;
    if (i >= 0) DefaultTabController.of(context).animateTo(i);
  }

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
    WhTabPrefs.load().then((_) => mounted ? setState(() {}) : null);
  }

  void bump() => setState(() => _v++);
  List<List<String>> _visibleTabs = [];
  BuildContext? _inner; // below the tab controller

  @override
  Widget build(BuildContext context) {
    if (sd == null) return const Loading();
    final a = AppSession.instance.access!;
    final tabs = (WhTabPrefs.cached ?? WhTabPrefs([], {}, {})).apply(_tabs).where((t) {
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
      key: ValueKey(tabs.map((t) => '${t[0]}:${t[1]}').join(',')),
      length: tabs.length,
      initialIndex: start < 0 ? 0 : start,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 2),
          child: Row(children: [
            Expanded(
              child: FadeEnd(
                  child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerHeight: 0,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(color: const Color(0x2610B981), borderRadius: BorderRadius.circular(99)),
                labelPadding: const EdgeInsets.symmetric(horizontal: 12),
                labelColor: AppColors.success,
                unselectedLabelColor: AppColors.muted,
                labelStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 12, fontWeight: FontWeight.w500),
                unselectedLabelStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 12, fontWeight: FontWeight.w500),
                splashBorderRadius: BorderRadius.circular(99),
                tabs: [
                  for (final t in tabs)
                    Tab(
                      key: Key('wh-tab-${t[0]}'),
                      height: 34,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(_tabIcons[t[0]], size: 15), const SizedBox(width: 5), Text(tr(t[1]))]),
                    ),
                ],
              )),
            ),
            if (!a.isSalesDelivery) _moreMenu(context),
          ]),
        ),
        Expanded(
          child: TabBarView(children: [
            for (final t in tabs)
              KeyedSubtree(
                key: ValueKey('${t[0]}-$_v'),
                child: Builder(builder: (c) {
                  _inner = c;
                  return _tab(t[0]);
                }),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _moreMenu(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.can('wholesale.more_menu.view')) return const SizedBox();
    // (permission, key, icon, label, action); null = separator. Same items and order as the web menu.
    final items = <(String, String, IconData, String, VoidCallback)?>[
      ('categories', 'qa-categories', Lucide.tag, 'Category', () => openPage(context, 'Categories', (_) => const CategoriesScreen())),
      ('customer_ledger', 'qa-ledger', Lucide.users, 'Customer Ledger', () => WholesaleScreen.goTab(context, 'customers')),
      ('alerts', 'qa-alerts', Lucide.bell, 'Alert', () => openPage(context, 'Alert', (_) => const WebsiteScreen(part: 'notifications', only: true))),
      ('banner_ads', 'qa-ads', Lucide.image, 'Banner Ads', () => openPage(context, 'Banner Ads', (_) => const WebsiteScreen(part: 'ads', only: true))),
      (
        'website_banners',
        'qa-banners',
        Lucide.image,
        'Website Banners',
        () => openPage(context, 'Website Banners', (_) => const WebsiteScreen(part: 'banners', only: true))
      ),
      if (a.isAdmin || a.rbaActive) ('website_settings', 'qa-website', Lucide.settings2, 'Website Settings', () => openWebsiteSettings(context)),
      if (a.isAdmin || a.hasPage('invoice-settings'))
        (
          'invoice_settings',
          'qa-invoice',
          Lucide.settings2,
          'Invoice Settings',
          () => openPage(context, 'Invoice Settings', (_) => const InvoiceSettingsScreen())
        ),
      ('suppliers_menu', 'qa-suppliers', Lucide.truck, 'Suppliers', () => openPage(context, 'Suppliers', (_) => const SuppliersScreen())),
      ('stock_count', 'qa-stockcount', Lucide.clipboardList, 'Stock Count', () => openPage(context, 'Stock Count', (_) => const StockCountScreen())),
      if (a.isAdmin)
        (
          'import_vyapar',
          'qa-vyapar',
          Lucide.fileSpreadsheet,
          'Import (Vyapar)',
          () => launchUrl(Uri.parse('https://shriah.shop/store-admin'), mode: LaunchMode.externalApplication)
        ),
      null,
      ('report_export', 'qa-report', Lucide.fileText, 'Export Wholesale Report', () => showWholesaleReportExport(context)),
      (
        'customize_tabs',
        'qa-tabs',
        Lucide.settings2,
        'Customize Tabs',
        () async {
          if (await showTabsCustomizer(context, _tabs.where((t) => a.can(t[2])).toList())) bump();
        }
      ),
    ].where((x) => x == null || a.can('wholesale.more_menu.${x.$1}')).toList();
    return PopupMenuButton<int>(
      key: const Key('wh-more'),
      tooltip: tr('More actions'),
      icon: Icon(Lucide.ellipsisVertical, size: 17, color: AppColors.muted),
      onSelected: (i) => items[i]!.$5(),
      itemBuilder: (_) => [
        for (final (i, x) in items.indexed)
          if (x == null)
            const PopupMenuDivider()
          else
            PopupMenuItem(
                value: i,
                height: 42,
                key: Key(x.$2),
                child: Row(
                    children: [Icon(x.$3, size: 17, color: AppColors.muted), const SizedBox(width: 10), Text(tr(x.$4), style: const TextStyle(fontSize: 14))])),
      ],
    );
  }

  Future<void> _newSale([Map<String, dynamic>? initial]) async {
    if (!await openPos(context, 'sale', initial: initial)) return;
    bump();
    // Like the web: a finished sale leads back to the dashboard.
    final i = _visibleTabs.indexWhere((t) => t[0] == 'dashboard'), inner = _inner;
    if (i >= 0 && inner != null && inner.mounted) DefaultTabController.of(inner).animateTo(i);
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
        return CustomersTab(sd: sd!);
      case 'payments':
        return PaymentsTab(sd: sd!, onPaymentIn: _paymentIn);
      case 'orders':
        return OrdersTab(
          onConvert: (o) => _newSale({
            'partyName': o['customer_name'],
            'partyMobile': o['customer_mobile'],
            'orderId': o['id'],
            'notes': o['notes'] ?? '',
            'items': [
              for (final it in (o['items'] as List? ?? []))
                {
                  'product_id': it['id'] ?? it['product_id'] ?? '',
                  'name': it['name'],
                  'qty': toNum(it['qty']) == 0 ? 1 : toNum(it['qty']),
                  'price': toNum(it['price'])
                },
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
/// WholesaleDashboard (components/wholesale-dashboard.tsx): value card, net profit card, recent entries.
class _Dashboard extends StatefulWidget {
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onSale;
  final Future<void> Function() onPurchase;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  final VoidCallback reload;
  const _Dashboard({required this.sd, required this.onSale, required this.onPurchase, required this.onPaymentIn, required this.reload});
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> with ReloadOnShow {
  @override
  void onShown() => _load();

  WholesaleFinancials? fin;
  Map<String, ProfitBucket>? profit;
  List<String> failed = const [];
  String period = 'monthly';
  bool busy = false;
  int recentKey = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => busy = true);
    final p = LoadParts();
    final f = p.get('Wholesale value', fetchWholesaleFinancials), g = p.get('Net Profit', _profit);
    final a = await f, b = await g;
    safeSet(() {
      fin = a;
      profit = b;
      failed = p.failed;
      busy = false;
    });
  }

  Future<Map<String, ProfitBucket>> _profit() async {
    final w = WorkingDate.instance.date, today = riyadhToday();
    final p = await fetchProfit('2000-01-01', w.compareTo(today) > 0 ? w : today);
    return profitBuckets(p.days, p.expenses, w);
  }

  String _f(num v) => sar(v);

  @override
  Widget build(BuildContext context) {
    final d = fin;
    final b = profit?[period];
    const labels = {'daily': 'Daily', 'monthly': 'Monthly', 'all': 'All Time'};
    Widget metric(IconData i, String l, String v, Color c, VoidCallback? tap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: tap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(i, size: 12, color: AppColors.muted),
                  const SizedBox(width: 4),
                  Flexible(
                      child: Text(tr(l).toUpperCase(),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w500, color: AppColors.muted)))
                ]),
                const SizedBox(height: 2),
                Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c)),
              ]),
            ),
          ),
        );
    return RefreshIndicator(
      onRefresh: () async {
        await _load();
        safeSet(() => recentKey++);
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
        MissingParts(failed, _load),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(top: Radius.circular(UiPrefs.instance.radius - 2)),
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.primary.withValues(alpha: .1), AppColors.primary.withValues(alpha: .03), Colors.transparent]),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: InkWell(
                    onTap: d == null
                        ? null
                        : () => _info('Wholesale value', 'Wholesale Value = Current Stock + Receivable − Customer advances', [
                              ['Current Stock', _f(d.currentStock)],
                              ['Receivable', _f(d.receivable)],
                              ['Customer advances (we owe)', _f(-d.customerAdvance)],
                              ['Total', _f(d.warehouseValue)]
                            ]),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Wholesale value').toUpperCase(),
                          style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w600, color: AppColors.primary.withValues(alpha: .85))),
                      const SizedBox(height: 2),
                      Text(d == null ? '—' : _f(d.warehouseValue),
                          key: const Key('wh-value'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -.4)),
                      const SizedBox(height: 2),
                      Text(
                          d != null && d.customerAdvance > 0
                              ? '${tr('Stock + Receivable')} − ${tr('advances')} ${_f(d.customerAdvance)}'
                              : tr('Stock + Receivable'),
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: () async {
                    await _load();
                    safeSet(() => recentKey++);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(color: AppColors.background.withValues(alpha: .7), borderRadius: BorderRadius.circular(99)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      busy
                          ? SizedBox(width: 11, height: 11, child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.primary))
                          : Icon(Lucide.refreshCw, size: 13, color: AppColors.muted),
                      const SizedBox(width: 4),
                      Text(tr('Refresh'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                    ]),
                  ),
                ),
              ]),
            ),
            Divider(height: 1, color: AppColors.border.withValues(alpha: .4)),
            Padding(
              padding: const EdgeInsets.all(6),
              child: Row(children: [
                metric(Lucide.box, 'Stock', d == null ? '—' : _f(d.currentStock), AppColors.foreground,
                    () => openPage(context, 'Products', (_) => const ProductsScreen())),
                metric(Lucide.arrowDownLeft, 'Receivable', d == null ? '—' : _f(d.receivable),
                    d != null && d.receivable > 0 ? AppColors.danger : AppColors.foreground, () => WholesaleScreen.goTab(context, 'customers')),
                metric(
                    Lucide.coins,
                    'Converted',
                    d == null ? '—' : _f(d.convertedToCash),
                    d != null && d.convertedToCash >= 0 ? AppColors.success : AppColors.danger,
                    d == null
                        ? null
                        : () => _info('Converted to cash', 'Converted = Opening Balance − Wholesale Value', [
                              ['Opening balance', _f(d.openingBalance)],
                              ['Wholesale value', _f(-d.warehouseValue)],
                              ['Converted', _f(d.convertedToCash)]
                            ])),
              ]),
            ),
            if (d != null && d.wholesaleExpenses > 0) ...[
              Divider(height: 1, color: AppColors.border.withValues(alpha: .4)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 10, runSpacing: 4, children: [
                  Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                    TextSpan(text: '${tr('Wholesale expenses')} '),
                    TextSpan(text: _f(d.wholesaleExpenses), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground))
                  ])),
                  Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                    TextSpan(text: '${tr('Net after expense')} '),
                    TextSpan(
                        text: _f(d.netAfterExpenses),
                        style: TextStyle(fontWeight: FontWeight.w700, color: d.netAfterExpenses >= 0 ? AppColors.success : AppColors.danger))
                  ])),
                ]),
              ),
            ],
          ]),
        ),
        Panel(
          padding: const EdgeInsets.all(12),
          onTap: () => _profitDetails(),
          child: Column(children: [
            Row(children: [
              Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: tone(b).withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                  child: Icon(loss(b) ? Lucide.trendingDown : Lucide.trendingUp, size: 17, color: tone(b))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${tr(b != null && b.net == null ? 'Gross profit' : 'Net Profit')} · ${tr(labels[period]!)}'.toUpperCase(),
                      style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  Text(b == null ? '—' : _f(b.net ?? b.gross),
                      key: const Key('wh-profit'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: tone(b))),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .6), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('Change'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  Icon(Lucide.chevronRight, size: 13, color: AppColors.muted)
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            Divider(height: 1, color: AppColors.border.withValues(alpha: .4)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final x in [
                ['Sales', b == null ? '—' : _f(b.revenue)],
                ['Gross', b == null ? '—' : _f(b.gross)],
                if (b == null || b.expense != null) ['W. Exp', b == null ? '—' : _f(b.expense!)]
              ])
                Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                  TextSpan(text: '${tr(x[0])}: '),
                  TextSpan(text: x[1], style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground))
                ])),
            ]),
          ]),
        ),
        const SizedBox(height: 6),
        RecentEntries(key: ValueKey('recent-$recentKey')),
      ]),
    );
  }

  /// A loss is red and points down.
  static bool loss(ProfitBucket? b) => b != null && (b.net ?? b.gross) < 0;
  static Color tone(ProfitBucket? b) => b == null
      ? AppColors.muted
      : loss(b)
          ? AppColors.danger
          : AppColors.success;

  void _info(String title, String formula, List<List<String>> rowsL) => showSheet(
        context,
        (c) => ListView(shrinkWrap: true, padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + MediaQuery.paddingOf(c).bottom), children: [
          SheetTitle(tr(title)),
          const SizedBox(height: 8),
          Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
              child: Text(formula, style: const TextStyle(fontSize: 12))),
          const SizedBox(height: 8),
          for (final r in rowsL) KV(r[0], r[1], bold: r == rowsL.last),
        ]),
      );

  void _profitDetails() => showSheet(
        context,
        (c) => StatefulBuilder(
          builder: (c, set) {
            final b = profit?[period];
            const labels = {'daily': 'Daily', 'monthly': 'Monthly', 'all': 'All Time'};
            return ListView(shrinkWrap: true, padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + MediaQuery.paddingOf(c).bottom), children: [
              SheetTitle(tr('Profit details')),
              const SizedBox(height: 10),
              SegmentTabs(
                items: const [
                  ['daily', 'Daily'],
                  ['monthly', 'Monthly'],
                  ['all', 'All Time']
                ],
                value: period,
                onChanged: (v) {
                  set(() => period = v);
                  setState(() {});
                },
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(colors: [tone(b).withValues(alpha: .15), tone(b).withValues(alpha: .05)])),
                child: Column(children: [
                  Text('${tr(b != null && b.net == null ? 'Gross profit' : 'Net profit')} · ${tr(labels[period]!)}'.toUpperCase(),
                      style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w600, color: tone(b))),
                  const SizedBox(height: 4),
                  Text(b == null ? '—' : _f(b.net ?? b.gross), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: tone(b))),
                  Text(tr(b != null && b.net == null ? 'Expenses are not shown to your account' : 'Gross profit − Wholesale expense'),
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              const SizedBox(height: 10),
              if (b != null) ...[
                KV('Total sales', _f(b.revenue)),
                KV('Total purchase cost', _f(b.cost)),
                KV('Gross profit', _f(b.gross)),
                if (b.expense != null) KV('Wholesale expense', _f(b.expense!)),
                if (b.net != null) KV('Net profit', _f(b.net!), bold: true, color: tone(b)),
              ],
            ]);
          },
        ),
      );
}

/// Merged recent sales / purchases / payments (10 per page).
class RecentEntries extends StatefulWidget {
  const RecentEntries({super.key});
  @override
  State<RecentEntries> createState() => _RecentEntriesState();
}
