import 'package:flutter/material.dart';

import '../core/calc.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/topbar.dart';
import '../ui/widgets.dart';
import 'wholesale/wholesale_screen.dart';
import 'pages.dart';
import 'settings_sections.dart' show syncUiPrefs;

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
  _Nav('store-admin', 'WholeSale', Icons.language, pageKey: 'store-admin'),
  _Nav('reports', 'Reports', Icons.description_outlined, pageKey: 'reports'),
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
    syncUiPrefs();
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
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(57),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 57,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                child: Stack(alignment: Alignment.center, children: [
                  Row(children: [
                    HeaderButton(key: const Key('menu'), icon: Icons.menu, tooltip: tr('Menu'), onTap: () => _scaffold.currentState?.openDrawer()),
                    const SizedBox(width: 5),
                    const WorkingDateChip(),
                    const Spacer(),
                    HeaderButton(key: const Key('search'), icon: Icons.auto_awesome_outlined, tooltip: tr('Search anything'), shadow: true, onTap: () => GlobalSearch.open(context, _searchPages, go)),
                    const SizedBox(width: 4),
                    NotificationBell(onGo: go),
                  ]),
                  GestureDetector(
                    onTap: () => go(a.primaryRoute),
                    child: Semantics(label: tr(routeLabel(_route)), child: Image.asset('assets/logo.png', width: 36, height: 38, fit: BoxFit.contain)),
                  ),
                ]),
              ),
            ),
          ),
        ),
        drawer: _drawer(a.isAdmin),
        body: allowed
            ? KeyedSubtree(key: ValueKey('$_route-$_refresh'), child: buildScreen(context, _route))
            : EmptyState("You don't have permission to access this page.", icon: Icons.lock_outline),
        bottomNavigationBar: bottom.length < 2 ? null : FloatingNav(items: [for (final n in bottom) (icon: n.icon, label: tr(n.label), key: 'nav-b-${n.route}')], index: idx, onTap: (i) => go(bottom[i].route)),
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
                Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: Text(tr(g.key), style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600))),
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


/// Square header button (rounded-xl, card background, 1px border) — mobile header in _app.tsx.
class HeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool shadow;
  final Widget? badge;
  const HeaderButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.shadow = false, this.badge});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            width: 38,
            height: 41,
            decoration: BoxDecoration(
              color: shadow || badge == null ? AppColors.card : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: shadow || badge == null ? AppColors.border : Colors.transparent),
              boxShadow: shadow ? softShadow() : null,
            ),
            child: badge == null ? Icon(icon, size: 19, color: AppColors.foreground) : Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [Icon(icon, size: 20, color: AppColors.foreground), Positioned(right: 4, top: 4, child: badge!)]),
          ),
        ),
      );
}

/// Floating bottom bar (rounded card, gradient icon tile for the active tab).
class FloatingNav extends StatelessWidget {
  final List<({IconData icon, String label, String key})> items;
  final int index;
  final ValueChanged<int> onTap;
  const FloatingNav({super.key, required this.items, required this.index, required this.onTap});
  @override
  Widget build(BuildContext context) => Container(
        color: AppColors.background,
        child: SafeArea(
          top: false,
          child: Container(
            height: 75,
            margin: const EdgeInsets.fromLTRB(11, 4, 11, 10),
            decoration: BoxDecoration(
              color: AppColors.card.withValues(alpha: .98),
              borderRadius: BorderRadius.circular(22.5),
              border: Border.all(color: AppColors.border),
              boxShadow: [
                BoxShadow(color: (UiPrefs.instance.aurora ? const Color(0xFF3C1EA0) : Colors.black).withValues(alpha: UiPrefs.instance.aurora ? .3 : .12), blurRadius: 32, spreadRadius: -12, offset: const Offset(0, 12)),
                const BoxShadow(color: Color(0x0F140A3C), blurRadius: 6, offset: Offset(0, 2)),
              ],
            ),
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: InkWell(
                    key: Key(items[i].key),
                    borderRadius: BorderRadius.circular(22),
                    onTap: () => onTap(i),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 37,
                        height: 37,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: i == index ? primaryGradient() : null,
                          boxShadow: i == index ? [BoxShadow(color: AppColors.primary.withValues(alpha: .45), blurRadius: 30, spreadRadius: -10, offset: const Offset(0, 10))] : null,
                        ),
                        child: Icon(items[i].icon, size: 21, color: i == index ? Colors.white : AppColors.muted),
                      ),
                      const SizedBox(height: 3),
                      Text(items[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: i == index ? AppColors.primary : AppColors.muted)),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      );
}
