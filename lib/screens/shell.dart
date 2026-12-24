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

part 'shell_view.dart';
part 'shell_floating_nav.dart';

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
