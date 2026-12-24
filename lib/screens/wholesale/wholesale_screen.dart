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
part 'wholesale_customers_customers_tab.dart';
part 'wholesale_customers_customer_details.dart';
part 'wholesale_expenses_expense_form.dart';
part 'wholesale_lists_returns_card.dart';
part 'wholesale_dashboard.dart';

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
