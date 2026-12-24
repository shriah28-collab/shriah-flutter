import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/app_update.dart';
import '../core/calc.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/offline.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/topbar.dart';
import '../ui/widgets.dart';
import 'wholesale/wholesale_screen.dart';
import 'pages.dart';
import '../ui/offline_bar.dart';
import 'settings_sections.dart' show syncUiPrefs;
import 'package:geolocator/geolocator.dart';
import '../core/location_tracker.dart';
import '../ui/kept_pages.dart';
import '../ui/unsaved.dart';
import '../core/rules.dart';
import 'shop/shop_screen.dart';
import 'wholesale/pos_screen.dart';

class _Nav {
  final String route, label;
  final IconData icon;
  final String? pageKey;
  final bool adminOnly;
  const _Nav(this.route, this.label, this.icon, {this.pageKey, this.adminOnly = false});
}

// Same order and checks as NAV_GROUPS / BOTTOM_NAV in src/routes/_app.tsx.
const _bottom = [
  _Nav('summary', 'Home', Lucide.house, pageKey: 'summary'),
  _Nav('shop', 'Shop', Lucide.store, pageKey: 'shop'),
  _Nav('store-admin', 'WholeSale', Lucide.globe, pageKey: 'store-admin'),
  _Nav('reports', 'Reports', Lucide.fileText, pageKey: 'reports'),
];

const _groups = <String, List<_Nav>>{
  '': [
    _Nav('ai-insights', 'ShRiAh AI', Lucide.sparkles, pageKey: 'ai-insights'),
    _Nav('purchase-tax', 'Purchase Tax Management', Lucide.receipt, pageKey: 'purchase-tax'),
    _Nav('price-compare', 'Price Compare', Lucide.trendingUp, pageKey: 'price-compare'),
    _Nav('company-vault', 'Company Vault', Lucide.folderHeart, pageKey: 'company-vault'),
    _Nav('company-transactions', 'Company Transactions', Lucide.building2, pageKey: 'company-transactions'),
    _Nav('ahsan-account', 'Ahsan Account', Lucide.wallet, adminOnly: true),
    _Nav('approvals', 'Review', Lucide.clipboardCheck, adminOnly: true),
    _Nav('employees', 'Employees', Lucide.users, pageKey: 'employees'),
    _Nav('live-tracking', 'Live Tracking', Lucide.mapPin, adminOnly: true),
    _Nav('daily-closing', 'Daily Closing', Lucide.calendarCheck, pageKey: 'daily-closing'),
    _Nav('daily-report', 'Daily Report', Lucide.clipboardList, pageKey: 'daily-report'),
    _Nav('my-expenses', 'My Wallet', Lucide.wallet, pageKey: 'my-expenses'),
  ],
  'Workspace': [
    _Nav('monthly-snapshot', 'Monthly Snapshot', Lucide.calendarRange, pageKey: 'reports'),
    _Nav('profit-summary', 'Profit Summary', Lucide.trendingUp, pageKey: 'reports'),
    _Nav('monthly-closing', 'Monthly Closing', Lucide.lock, pageKey: 'reports'),
  ],
  ' ': [
    _Nav('settings', 'Settings', Lucide.settings),
  ],
};

const _extraLabels = {
  'rules-by-ahsan': 'Rules & Permission',
  'shop-management': 'Shop Management',
  'activity': 'Business Activity Log',
  'payroll': 'Payroll',
  'stock-count': 'Stock Count',
  'low-stock': 'Low Stock',
  'sales-return': 'Sales Returns',
  'products': 'Products',
  'invoice-settings': 'Invoice Settings',
  'live-tracking': 'Live Tracking',
  'employee-expenses': 'Employee Wallet',
  'website-settings': 'Website Settings',
  'no-access': 'No access',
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
    _seenLook = _lookNow();
    _look.addListener(_lookChanged);
    OrderNotifications.instance.start();
    syncUiPrefs();
    syncForOffline(); // keep the offline copies fresh in the background (ui/offline_bar.dart)
    OfflineQueue.instance.addListener(syncForOffline); // re-sync the moment the connection returns
    LocationTracker.instance.addListener(_trk);
    LocationTracker.instance.start();
    _pingActive();
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) offerUpdate(context);
    });
  }

  // "Last activity" for Login & Security (same as web _app.tsx): mark this user active when they use the app, at most once a minute.
  DateTime _lastPing = DateTime(2000);
  void _pingActive() {
    if (DateTime.now().difference(_lastPing).inSeconds < 60) return;
    _lastPing = DateTime.now();
    db.rpc('touch_last_active').then((_) {}, onError: (Object e, StackTrace st) => logError('touch_last_active', e, st));
  }

  bool _skipLoc = false;
  void _trk() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WorkingDate.instance.removeListener(_dateChanged);
    _look.removeListener(_lookChanged);
    LocationTracker.instance.removeListener(_trk);
    OfflineQueue.instance.removeListener(syncForOffline);
    super.dispose();
  }

  void _dateChanged() => safeSet(() => _refresh++);

  /// Another language or colour theme: the kept pages are built new, or they would stay in the old one.
  final _look = Listenable.merge([I18n.instance, UiPrefs.instance]);
  String _lookNow() => '${I18n.instance.lang}|${UiPrefs.instance.ui}|${UiPrefs.instance.palette}';
  String _seenLook = '';
  void _lookChanged() {
    final now = _lookNow();
    if (now == _seenLook) return;
    _seenLook = now;
    _dateChanged();
  }

  /// Forms on a main page that is not kept (Daily Closing, Payroll, settings): ask before leaving them.
  final _guard = GlobalKey<UnsavedGuardState>();
  Future<bool> _mayLeave() async {
    final ok = KeptPages.keep.contains(_route) || await (_guard.currentState?.leave() ?? Future.value(true));
    if (ok) _guard.currentState?.forget();
    return ok;
  }

  Future<void> go(String route) async {
    if (!await _mayLeave() || !mounted) return;
    final i = route.indexOf(':');
    if (i > 0) {
      if (route.startsWith('store-admin')) WholesaleScreen.initialTab = route.substring(i + 1);
      route = route.substring(0, i);
    }
    safeSet(() {
      if (_route == route || i > 0) {
        _refresh++; // the same page again, or one that must open on another tab: built new
      }
      if (_route != route) _history.leave(_route, to: route);
      _route = route;
    });
    _scaffold.currentState?.closeDrawer();
  }

  /// The entries this user may make, from any page in two taps.
  List<(String, IconData, String)> get _quick {
    final a = AppSession.instance.access!, sale = a.hasPage('store-admin');
    return [
      if (sale) ('sale', Lucide.shoppingBag, 'New sale'),
      if (a.hasPage('shop')) ('shop', Lucide.store, 'Shop entry'),
      if (sale) ('pay', Lucide.arrowDownLeft, 'Payment In'),
      if (sale && a.can('wholesale.expense.view')) ('expense', Lucide.wallet, 'W. Expense'),
    ];
  }

  Future<void> _add() async {
    final what = await pickOne(context, _quick, title: 'New entry');
    if (what == null || !mounted) return;
    if (what == 'shop') {
      ShopScreen.openNew = true;
      return go('shop');
    }
    final sd = await salesDeliveryPerms();
    if (!mounted) return;
    var done = false;
    switch (what) {
      case 'sale':
        done = await openPos(context, 'sale');
      case 'pay':
        done = await paymentInDialog(context, sd);
      case 'expense':
        await openPage(context, 'W. Expense', (_) => WholesaleExpenses(sd: sd));
        done = true;
    }
    if (done && mounted && !(_guard.currentState?.dirty ?? false))
      setState(() => _refresh++); // the page behind shows it at once, unless something is typed there
  }

  final _history = PageHistory();

  /// Back: the page before this one, then the first page, then out of the app.
  Future<void> _back() async {
    if (!await _mayLeave() || !mounted) return;
    final home = AppSession.instance.access!.primaryRoute;
    setState(() => _route = _history.back() ?? home);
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
    final allowed = _route == 'no-access'
        ? false
        : (() {
            for (final n in [..._bottom, ..._groups.values.expand((e) => e)]) {
              if (n.route == _route) return _ok(n);
            }
            return true;
          })();

    return Listener(
      onPointerDown: (_) => _pingActive(),
      child: PopScope(
        canPop: _history.isEmpty && _route == a.primaryRoute,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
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
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Stack(alignment: Alignment.center, children: [
                    Row(children: [
                      HeaderButton(key: const Key('menu'), icon: Lucide.menu, tooltip: tr('Menu'), onTap: () => _scaffold.currentState?.openDrawer()),
                      const WorkingDateChip(),
                      const Spacer(),
                      HeaderButton(
                          key: const Key('search'),
                          icon: Lucide.sparkles,
                          tooltip: tr('Search anything'),
                          shadow: true,
                          onTap: () => GlobalSearch.open(context, _searchPages, go)),
                      NotificationBell(onGo: go),
                    ]),
                    GestureDetector(
                      onTap: () => go(a.primaryRoute),
                      child: Semantics(label: tr(routeLabel(_route)), child: Image.asset('assets/logo_clear.png', width: 36, height: 38, fit: BoxFit.contain)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          drawer: _drawer(a.isAdmin),
          body: LocationTracker.instance.enabled && !LocationTracker.instance.permitted && !_skipLoc
              ? _locationGate(a.isAdmin)
              : allowed
                  ? _withBackgroundHint(UnsavedGuard(key: _guard, route: false, child: KeptPages(route: _route, refresh: _refresh, build: buildScreen)))
                  : EmptyState("You don't have permission to access this page.", icon: Lucide.lock),
          bottomNavigationBar: bottom.length < 2
              ? null
              : FloatingNav(
                  items: [for (final n in bottom) (icon: n.icon, label: tr(n.label), key: 'nav-b-${n.route}')],
                  index: idx,
                  onTap: (i) => go(bottom[i].route),
                  onAdd: _quick.isEmpty ? null : _add),
        ),
      ),
    );
  }

  bool _hideBgHint = false;

  /// Tracking is on but may stop when the phone is locked: location is "only while using
  /// the app" or battery optimisation can kill it. One tap fixes each.
  Widget _withBackgroundHint(Widget body) {
    final t = LocationTracker.instance;
    if (_hideBgHint || !t.enabled || !t.permitted || (t.background && t.batteryUnrestricted)) return body;
    return Column(children: [
      Container(
        key: const Key('loc-bg-hint'),
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          const Icon(Lucide.mapPinOff, color: AppColors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr(!t.background
                  ? 'Location stops when the phone is locked. Tap Fix and choose "Allow all the time".'
                  : 'Battery saver may stop location when the phone is locked. Tap Fix and allow.'),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          TextButton(
            key: const Key('loc-bg-fix'),
            onPressed: () async {
              if (!t.background) {
                await t.requestPermission();
                // Android shows "Allow all the time" only once; after that it lives in app settings.
                if (!t.background) await Geolocator.openAppSettings();
              } else {
                await t.requestBatteryUnrestricted();
              }
            },
            child: Text(tr('Fix')),
          ),
          IconButton(
              tooltip: tr('Close'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Lucide.x, size: 18),
              onPressed: () => setState(() => _hideBgHint = true)),
        ]),
      ),
      Expanded(child: body),
    ]);
  }

  Widget _locationGate(bool admin) => Center(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Panel(
            padding: const EdgeInsets.all(22),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), shape: BoxShape.circle),
                  child: Icon(Lucide.mapPin, color: AppColors.primary, size: 28)),
              const SizedBox(height: 12),
              Text(tr('Location permission required'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(tr('Your location is being tracked for work. Please allow location access to continue using the app.'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
              if (LocationTracker.instance.permission == LocationPermission.deniedForever) ...[
                const SizedBox(height: 10),
                Text(tr('Location is blocked. Open phone Settings → this app → Location → Allow, then come back.'),
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: GradientButton(tr('Allow location'), key: const Key('loc-allow'), height: 44, onPressed: () async {
                  if (LocationTracker.instance.permission == LocationPermission.deniedForever) {
                    await Geolocator.openAppSettings();
                  } else {
                    await LocationTracker.instance.requestPermission();
                  }
                }),
              ),
              if (admin) TextButton(key: const Key('loc-skip'), onPressed: () => setState(() => _skipLoc = true), child: Text(tr('Skip for now'))),
            ]),
          ),
        ),
      );

  static const _tint = {
    'ai-insights': Color(0xFFF59E0B),
    'purchase-tax': AppColors.danger,
    'price-compare': Color(0xFFF97316),
    'company-vault': Color(0xFFF59E0B),
    'company-transactions': Color(0xFF0EA5E9),
    'ahsan-account': Color(0xFF14B8A6),
    'approvals': Color(0xFF10B981),
    'employees': Color(0xFF6366F1),
    'daily-closing': Color(0xFFF97316),
    'daily-report': Color(0xFF0EA5E9),
    'my-expenses': Color(0xFF8B5CF6),
    'monthly-snapshot': Color(0xFF14B8A6),
    'profit-summary': AppColors.success,
    'monthly-closing': Color(0xFF64748B),
    'settings': AppColors.danger,
    'summary': Color(0xFF14B8A6),
    'shop': Color(0xFF0EA5E9),
    'store-admin': Color(0xFF6366F1),
    'reports': Color(0xFF8B5CF6),
  };
  bool _wsOpen = false;

  Widget _drawer(bool isAdmin) {
    final s = AppSession.instance;
    final bottomRoutes = _bottom.where(_ok).length >= 2 ? _bottom.map((n) => n.route).toSet() : <String>{};
    return Drawer(
      backgroundColor: Colors.transparent,
      elevation: 0,
      width: 300,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
          child: Container(
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(24), boxShadow: softShadow()),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(10, 14, 10, 10), children: [
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                          padding: const EdgeInsets.only(left: 8, bottom: 6),
                          child: Image.asset('assets/logo_clear.png', width: 56, height: 56, fit: BoxFit.contain))),
                  for (final n in _bottom.where(_ok).where((n) => !bottomRoutes.contains(n.route))) _tile(n),
                  for (final g in _groups.entries)
                    if (g.value.any(_ok)) ...[
                      if (g.key == 'Workspace') ...[
                        InkWell(
                          key: const Key('nav-group-workspace'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _wsOpen = !_wsOpen),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                            child: Row(children: [
                              Expanded(child: Text(tr('Workspace'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                              Icon(_wsOpen ? Lucide.chevronDown : Lucide.chevronRight, size: 18),
                            ]),
                          ),
                        ),
                        if (_wsOpen || g.value.any((n) => n.route == _route))
                          for (final n in g.value.where(_ok)) _tile(n),
                      ] else
                        for (final n in g.value.where(_ok)) _tile(n),
                    ],
                ]),
              ),
              Divider(height: 1, color: AppColors.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(tr('Signed in as'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  Text(s.user?.email ?? s.displayName,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('sign-out'),
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                    onPressed: () async {
                      await OrderNotifications.instance.stop();
                      await s.signOut();
                      toast('Signed out');
                    },
                    icon: const Icon(Lucide.logOut, size: 16),
                    label: Text(tr('Sign out')),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tile(_Nav n) {
    final c = _tint[n.route] ?? AppColors.primary;
    final sel = n.route == _route;
    return InkWell(
      key: Key('nav-${n.route}'),
      borderRadius: BorderRadius.circular(16),
      onTap: () => go(n.route),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(color: sel ? AppColors.primary.withValues(alpha: .08) : null, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: c.withValues(alpha: .15), shape: BoxShape.circle),
              child: Icon(n.icon, size: 17, color: c)),
          const SizedBox(width: 12),
          Expanded(child: Text(tr(n.label), style: TextStyle(fontSize: 15, fontWeight: sel ? FontWeight.w600 : FontWeight.w500))),
          Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
        ]),
      ),
    );
  }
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
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                  child: Container(
                width: 38,
                height: 41,
                decoration: BoxDecoration(
                  color: shadow || badge == null ? AppColors.card : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: shadow || badge == null ? AppColors.border : Colors.transparent),
                  boxShadow: shadow ? softShadow() : null,
                ),
                child: badge == null
                    ? Icon(icon, size: 19, color: AppColors.foreground)
                    : Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [Icon(icon, size: 20, color: AppColors.foreground), Positioned(right: 4, top: 4, child: badge!)]),
              ))),
        ),
      );
}

/// Floating bottom bar (rounded card, gradient icon tile for the active tab).
class FloatingNav extends StatelessWidget {
  final List<({IconData icon, String label, String key})> items;
  final int index;
  final ValueChanged<int> onTap;

  /// The big + in the middle: every new entry from any page.
  final VoidCallback? onAdd;
  const FloatingNav({super.key, required this.items, required this.index, required this.onTap, this.onAdd});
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
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border),
              boxShadow: [
                BoxShadow(
                    color: (UiPrefs.instance.aurora ? const Color(0xFF3C1EA0) : Colors.black).withValues(alpha: UiPrefs.instance.aurora ? .3 : .12),
                    blurRadius: 32,
                    spreadRadius: -12,
                    offset: const Offset(0, 12)),
                const BoxShadow(color: Color(0x0F140A3C), blurRadius: 6, offset: Offset(0, 2)),
              ],
            ),
            child: Row(children: [
              for (var i = 0; i < items.length; i++) ...[
                if (onAdd != null && i == items.length ~/ 2)
                  Semantics(
                    button: true,
                    label: tr('New entry'),
                    child: InkWell(
                      key: const Key('nav-add'),
                      customBorder: const CircleBorder(),
                      onTap: onAdd,
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(shape: BoxShape.circle, gradient: primaryGradient()),
                        child: const Icon(Lucide.plus, size: 26, color: Colors.white),
                      ),
                    ),
                  ),
                Expanded(
                  child: InkWell(
                    key: Key(items[i].key),
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => onTap(i),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: 37,
                        height: 37,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: i == index ? primaryGradient() : null,
                          boxShadow: i == index
                              ? [BoxShadow(color: AppColors.primary.withValues(alpha: .45), blurRadius: 30, spreadRadius: -10, offset: const Offset(0, 10))]
                              : null,
                        ),
                        child: Icon(items[i].icon, size: 21, color: i == index ? Colors.white : AppColors.muted),
                      ),
                      const SizedBox(height: 3),
                      FitText(items[i].label,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i == index ? AppColors.primary : AppColors.muted)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
      );
}
