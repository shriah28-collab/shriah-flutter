import 'package:flutter/material.dart';

import '../core/calc.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/topbar.dart';
import '../ui/widgets.dart';
import 'wholesale/wholesale_screen.dart';
import 'pages.dart';

class _Nav {
  final String route, label;
  final IconData icon;
  final String? pageKey;
  final bool adminOnly;
  const _Nav(this.route, this.label, this.icon, {this.pageKey, this.adminOnly = false});
}

// Same order and checks as NAV_GROUPS / BOTTOM_NAV in src/routes/_app.tsx.
const _bottom = [
  _Nav('summary', 'Home', Icons.home_outlined, pageKey: 'summary'),
  _Nav('shop', 'Shop', Icons.storefront_outlined, pageKey: 'shop'),
  _Nav('store-admin', 'Wholesale', Icons.public, pageKey: 'store-admin'),
  _Nav('reports', 'Reports', Icons.bar_chart, pageKey: 'reports'),
];

const _groups = <String, List<_Nav>>{
  '': [
    _Nav('ai-insights', 'ShRiAh AI', Icons.auto_awesome, pageKey: 'ai-insights'),
    _Nav('purchase-tax', 'Purchase Tax Management', Icons.receipt_long, pageKey: 'purchase-tax'),
    _Nav('price-compare', 'Price Compare', Icons.trending_up, pageKey: 'price-compare'),
    _Nav('company-vault', 'Company Vault', Icons.folder_special_outlined, pageKey: 'company-vault'),
    _Nav('company-transactions', 'Company Transactions', Icons.apartment, pageKey: 'company-transactions'),
    _Nav('approvals', 'Review', Icons.fact_check_outlined, adminOnly: true),
    _Nav('employees', 'Employees', Icons.people_outline, pageKey: 'employees'),
    _Nav('daily-closing', 'Daily Closing', Icons.event_available, pageKey: 'daily-closing'),
    _Nav('daily-report', 'Daily Report', Icons.assignment_outlined, pageKey: 'daily-report'),
    _Nav('my-expenses', 'My Wallet', Icons.account_balance_wallet_outlined, pageKey: 'my-expenses'),
  ],
  'Workspace': [
    _Nav('monthly-snapshot', 'Monthly Snapshot', Icons.date_range, pageKey: 'reports'),
    _Nav('profit-summary', 'Profit Summary', Icons.trending_up, pageKey: 'reports'),
    _Nav('monthly-closing', 'Monthly Closing', Icons.lock_outline, pageKey: 'reports'),
  ],
  ' ': [
    _Nav('settings', 'Settings', Icons.settings_outlined),
  ],
};

const _extraLabels = {
  'rules-by-ahsan': 'Rules & Permission', 'shop-management': 'Shop Management', 'activity': 'Business Activity Log', 'payroll': 'Payroll',
  'stock-count': 'Stock Count', 'low-stock': 'Low Stock', 'sales-return': 'Sales Returns', 'products': 'Products', 'invoice-settings': 'Invoice Settings',
  'live-tracking': 'Live Tracking', 'employee-expenses': 'Employee Wallet', 'website-settings': 'Website Settings', 'no-access': 'No access',
};

String routeLabel(String route) {
  for (final n in [..._bottom, ..._groups.values.expand((e) => e)]) {
    if (n.route == route) return n.label;
  }
  return _extraLabels[route] ?? route;
}

void goRoute(BuildContext context, String route) => context.findAncestorStateOfType<ShellState>()?.go(route);

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => ShellState();
}

class ShellState extends State<Shell> {
  late String _route;
  int _refresh = 0;
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _route = AppSession.instance.access?.primaryRoute ?? 'summary';
    WorkingDate.instance.addListener(_dateChanged);
    OrderNotifications.instance.start();
  }

  @override
  void dispose() {
    WorkingDate.instance.removeListener(_dateChanged);
    super.dispose();
  }

  void _dateChanged() => safeSet(() => _refresh++);

  void go(String route) {
    final i = route.indexOf(':');
    if (i > 0) {
      if (route.startsWith('store-admin')) WholesaleScreen.initialTab = route.substring(i + 1);
      route = route.substring(0, i);
    }
    setState(() {
      if (_route == route) _refresh++;
      _route = route;
    });
    _scaffold.currentState?.closeDrawer();
  }

  List<({String route, String label, IconData icon})> get _searchPages => [
        for (final n in [..._bottom, ..._groups.values.expand((e) => e)].where(_ok)) (route: n.route, label: n.label, icon: n.icon),
      ];

  bool _ok(_Nav n) {
    final a = AppSession.instance.access!;
    if (n.adminOnly && !a.isAdmin) return false;
    return n.pageKey == null || a.hasPage(n.pageKey!);
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    final bottom = _bottom.where(_ok).toList();
    final idx = bottom.indexWhere((n) => n.route == _route);
    final allowed = _route == 'no-access' ? false : (() {
      for (final n in [..._bottom, ..._groups.values.expand((e) => e)]) {
        if (n.route == _route) return _ok(n);
      }
      return true;
    })();

    return PopScope(
      canPop: _route == a.primaryRoute,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) go(a.primaryRoute);
      },
      child: Scaffold(
        key: _scaffold,
        appBar: AppBar(
          title: Text(tr(routeLabel(_route)), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
          titleSpacing: 0,
          actions: [
            const WorkingDateChip(),
            IconButton(key: const Key('search'), visualDensity: VisualDensity.compact, tooltip: tr('Search anything'), icon: const Icon(Icons.search), onPressed: () => GlobalSearch.open(context, _searchPages, go)),
            IconButton(visualDensity: VisualDensity.compact, tooltip: tr('Refresh'), icon: const Icon(Icons.refresh), onPressed: () => setState(() => _refresh++)),
            NotificationBell(onGo: go),
          ],
        ),
        drawer: _drawer(a.isAdmin),
        body: allowed
            ? KeyedSubtree(key: ValueKey('$_route-$_refresh'), child: buildScreen(context, _route))
            : EmptyState("You don't have permission to access this page.", icon: Icons.lock_outline),
        bottomNavigationBar: bottom.length < 2
            ? null
            : NavigationBar(
                selectedIndex: idx < 0 ? 0 : idx,
                indicatorColor: AppColors.primary.withValues(alpha: 0.15),
                onDestinationSelected: (i) => go(bottom[i].route),
                destinations: [for (final n in bottom) NavigationDestination(icon: Icon(n.icon), label: tr(n.label))],
              ),
      ),
    );
  }

  Widget _drawer(bool isAdmin) {
    final s = AppSession.instance;
    return Drawer(
      child: SafeArea(
        child: ListView(children: [
          ListTile(
            leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/logo.png', width: 40, height: 40)),
            title: const Text('ShRiAh', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(tr('GROUP ERP')),
          ),
          const Divider(),
          for (final n in _bottom.where(_ok)) _tile(n),
          for (final g in _groups.entries) ...[
            if (g.value.any(_ok)) ...[
              if (g.key.trim().isNotEmpty)
                Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text(tr(g.key), style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600))),
              for (final n in g.value.where(_ok)) _tile(n),
            ],
          ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(s.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(s.user?.email ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          ListTile(
            key: const Key('sign-out'),
            leading: const Icon(Icons.logout, color: AppColors.danger),
            title: Text(tr('Sign out'), style: const TextStyle(color: AppColors.danger)),
            onTap: () async {
              await OrderNotifications.instance.stop();
              await s.signOut();
              toast('Signed out');
            },
          ),
        ]),
      ),
    );
  }

  Widget _tile(_Nav n) => ListTile(
        key: Key('nav-${n.route}'),
        dense: true,
        selected: n.route == _route,
        selectedTileColor: AppColors.primary.withValues(alpha: 0.08),
        leading: Icon(n.icon, size: 20),
        title: Text(tr(n.label)),
        onTap: () => go(n.route),
      );
}
