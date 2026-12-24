// Permission registry: page > feature > action. Made from the web's src/lib/rba/registry.ts; keep both the same.
class RbaFeature {
  final String key, label;
  final List<String> actions;
  final List<String>? viewOnly;
  const RbaFeature(this.key, this.label, this.actions, [this.viewOnly]);
}

class RbaPage {
  final String key, label;
  final List<RbaFeature> features;
  const RbaPage(this.key, this.label, this.features);
}

class RoleTemplate {
  final String name, description;
  final List<String> keys;
  const RoleTemplate(this.name, this.description, this.keys);
}

const actionLabel = {
  'view': 'View',
  'create': 'Create',
  'edit': 'Edit',
  'delete': 'Delete',
  'share': 'Share',
  'print': 'Print',
  'download': 'Download',
  'upload': 'Upload',
  'import': 'Import',
  'export': 'Export',
  'approve': 'Approve',
  'reject': 'Reject',
  'restore': 'Restore',
  'manage': 'Manage',
  'configure': 'Configure',
  'view_cost': 'View Cost',
  'view_profit': 'View Profit',
  'view_sensitive': 'View Sensitive Data',
  'view_details': 'View Full Details',
  'replace': 'Replace',
  'view_own': 'View Own',
  'view_assigned': 'View Assigned Cashiers',
  'view_all': 'All View',
  'edit_own': 'Edit Own',
  'edit_assigned': 'Edit Assigned Cashiers',
  'edit_all': 'Edit All Shop Entries',
  'delete_own': 'Delete Own',
  'delete_assigned': 'Delete Assigned Cashiers',
  'delete_all': 'Delete All Shop Entries',
  'transactions_view': 'View Transactions',
  'transactions_create': 'Add Transactions',
  'transactions_edit': 'Edit Transactions',
  'categories_manage': 'Manage Categories',
  'folders_manage': 'Manage Shops',
  'final_verify': 'Final Verify Day',
  'verify': 'Verify / Reject',
  'close': 'Close Day',
  'banners_manage': 'Manage Banners',
  'ads_manage': 'Manage Ads',
  'popups_manage': 'Manage Popup Ads',
  'notifications_manage': 'Manage Notifications',
  'categories': 'Category',
  'customer_ledger': 'Customer Ledger',
  'alerts': 'Alert',
  'banner_ads': 'Banner Ads',
  'website_banners': 'Website Banners',
  'website_settings': 'Website Settings',
  'invoice_settings': 'Invoice Settings',
  'suppliers_menu': 'Suppliers',
  'stock_count': 'Stock Count',
  'import_vyapar': 'Import (Vyapar)',
  'status': 'Activate / Deactivate',
  'deactivate': 'Deactivate',
  'view_assigned_purchasers': 'View Assigned Purchasers',
  'view_all_purchasers': 'View All Authorized Purchasers',
  'report_export': 'Export Wholesale Report',
  'customize_tabs': 'Customize Tabs',
};

const rbaPages = [
  RbaPage('shop', 'Shop Page', [
    RbaFeature('sale', 'Sale', [
      'view_all',
      'view',
      'view_own',
      'view_assigned',
      'create',
      'edit_own',
      'edit_assigned',
      'edit_all',
      'delete_own',
      'delete_assigned',
      'delete_all',
      'share',
      'print'
    ], [
      'view',
      'view_own'
    ]),
    RbaFeature('withdraw', 'Withdraw', [
      'view_all',
      'view',
      'view_own',
      'view_assigned',
      'create',
      'edit_own',
      'edit_assigned',
      'edit_all',
      'delete_own',
      'delete_assigned',
      'delete_all',
      'share',
      'print'
    ], [
      'view',
      'view_own'
    ]),
    RbaFeature('purchase', 'Purchase', [
      'view_all',
      'view',
      'view_own',
      'view_assigned',
      'create',
      'edit_own',
      'edit_assigned',
      'edit_all',
      'delete_own',
      'delete_assigned',
      'delete_all',
      'share',
      'print'
    ], [
      'view',
      'view_own'
    ]),
    RbaFeature('expense', 'Expense', [
      'view_all',
      'view',
      'view_own',
      'view_assigned',
      'create',
      'edit_own',
      'edit_assigned',
      'edit_all',
      'delete_own',
      'delete_assigned',
      'delete_all',
      'share',
      'print'
    ], [
      'view',
      'view_own'
    ]),
  ]),
  RbaPage('wholesale', 'Wholesale', [
    RbaFeature('dashboard', 'Dashboard', ['view']),
    RbaFeature('sale', 'Sale', ['view', 'view_all', 'create', 'edit', 'delete', 'share', 'print', 'export'], ['view', 'view_all']),
    RbaFeature('purchase', 'Purchase', ['view', 'view_all', 'create', 'edit', 'delete', 'share', 'print', 'export'], ['view', 'view_all']),
    RbaFeature('sale_return', 'Sale Return', ['view', 'create', 'edit', 'delete', 'print', 'share']),
    RbaFeature('customers', 'Customers', ['view', 'create', 'edit', 'delete', 'share', 'export']),
    RbaFeature('orders', 'Orders', ['view', 'edit', 'delete', 'share']),
    RbaFeature('expense', 'W. Expense', ['view', 'view_all', 'create', 'edit', 'delete', 'share', 'print'], ['view', 'view_all']),
    RbaFeature('payment', 'Payment', ['view', 'create', 'edit', 'delete']),
    RbaFeature('website', 'Website', ['view', 'banners_manage', 'ads_manage', 'popups_manage', 'notifications_manage']),
    RbaFeature('products', 'Products', ['view', 'create', 'edit', 'delete', 'view_cost']),
    RbaFeature('suppliers', 'Suppliers', ['view', 'create', 'edit', 'delete']),
    RbaFeature('invoice', 'Invoice', ['print', 'share']),
    RbaFeature('reports', 'Reports', ['view', 'export', 'view_cost', 'view_profit']),
    RbaFeature('more_menu', '3-Dot Menu', [
      'view',
      'categories',
      'customer_ledger',
      'alerts',
      'banner_ads',
      'website_banners',
      'website_settings',
      'invoice_settings',
      'suppliers_menu',
      'stock_count',
      'import_vyapar',
      'report_export',
      'customize_tabs'
    ]),
  ]),
  RbaPage('important_papers', 'Important Papers', [
    RbaFeature('documents', 'Documents', ['view', 'view_own', 'view_details', 'create', 'edit', 'edit_own', 'delete', 'delete_own', 'share', 'download'],
        ['view', 'view_details']),
    RbaFeature('attachment', 'File / Attachment', ['upload', 'replace'], []),
    RbaFeature('', 'Sensitive, transactions & setup',
        ['view_sensitive', 'transactions_view', 'transactions_create', 'transactions_edit', 'categories_manage', 'folders_manage'], []),
  ]),
  RbaPage('purchase_tax', 'Purchase Tax Management', [
    RbaFeature('entry', 'Purchase Entries', ['view', 'create', 'edit', 'delete'], ['view']),
    RbaFeature('verify', 'Verification', ['view', 'verify', 'final_verify'], ['view']),
    RbaFeature('close', 'Day Closing', ['close'], []),
    RbaFeature('suppliers', 'Suppliers', ['view'], ['view']),
  ]),
  RbaPage('daily_report', 'Daily Report', []),
  RbaPage('price_compare', 'Price Compare', [
    RbaFeature('', 'Products & prices', ['create', 'edit', 'delete', 'export']),
  ]),
  RbaPage('my_wallet', 'My Wallet', [
    RbaFeature('entry', 'Expense Entries', ['create', 'edit', 'delete', 'export']),
  ]),
  RbaPage('reports', 'Reports', [
    RbaFeature('', 'Report output', ['export', 'print', 'share']),
  ]),
  RbaPage('summary', 'Home / Summary', [
    RbaFeature('cash_snapshot', 'Cash in Hand Snapshot', ['create', 'delete']),
  ]),
  RbaPage('daily_closing', 'Daily Closing', [
    RbaFeature('', 'Closings', ['create', 'edit', 'export', 'share']),
  ]),
  RbaPage('employees', 'Employees', [
    RbaFeature('records', 'Employee Records', ['create', 'edit', 'export']),
    RbaFeature('entries', 'Salary & Payment Entries', ['create', 'edit']),
    RbaFeature('expenses', 'Employee Expenses', ['create', 'edit', 'delete']),
    RbaFeature('expense_categories', 'Expense Categories', ['create', 'edit', 'delete']),
  ]),
  RbaPage('company_transactions', 'Company Transactions', [
    RbaFeature('', 'Transactions', ['export']),
  ]),
  RbaPage('sales_return', 'Sales Returns', [
    RbaFeature('', 'Returns', ['create', 'edit', 'delete', 'share', 'export']),
  ]),
  RbaPage('ai_insights', 'Ask AI', []),
  RbaPage('settings', 'Settings', []),
];

/// Ready-made roles with the exact keys the web gives them.
const roleTemplates = [
  RoleTemplate('Basic', 'Everyone gets this automatically: Price Compare and My Wallet.', [
    'price_compare.view',
    'price_compare.create',
    'price_compare.edit',
    'price_compare.delete',
    'price_compare.export',
    'my_wallet.view',
    'my_wallet.entry.create',
    'my_wallet.entry.edit',
    'my_wallet.entry.delete',
    'my_wallet.entry.export'
  ]),
  RoleTemplate('Cashier', 'Adds shop entries (sale, withdraw, purchase, expense) for the shops you choose.', [
    'shop.view',
    'shop.sale.view',
    'shop.sale.view_own',
    'shop.sale.create',
    'shop.sale.edit_own',
    'shop.sale.share',
    'shop.sale.print',
    'shop.withdraw.view',
    'shop.withdraw.view_own',
    'shop.withdraw.create',
    'shop.withdraw.edit_own',
    'shop.withdraw.share',
    'shop.withdraw.print',
    'shop.purchase.view',
    'shop.purchase.view_own',
    'shop.purchase.create',
    'shop.purchase.edit_own',
    'shop.purchase.share',
    'shop.purchase.print',
    'shop.expense.view',
    'shop.expense.view_own',
    'shop.expense.create',
    'shop.expense.edit_own',
    'shop.expense.share',
    'shop.expense.print'
  ]),
  RoleTemplate('Purchaser', 'Adds purchase entries in Purchase Tax Management for the chosen shops. Cannot verify.',
      ['purchase_tax.view', 'purchase_tax.entry.view', 'purchase_tax.entry.create', 'purchase_tax.entry.edit', 'purchase_tax.suppliers.view']),
  RoleTemplate('Verifier', 'Verifies or rejects purchase entries, does final verification and closes the day. Cannot add entries.', [
    'purchase_tax.view',
    'purchase_tax.entry.view',
    'purchase_tax.verify.view',
    'purchase_tax.verify.verify',
    'purchase_tax.verify.final_verify',
    'purchase_tax.close.close',
    'purchase_tax.suppliers.view'
  ]),
  RoleTemplate('Wholesaler', 'Full access to the Wholesale page: sale, purchase and everything inside it.', [
    'wholesale.view',
    'wholesale.dashboard.view',
    'wholesale.sale.view',
    'wholesale.sale.view_all',
    'wholesale.sale.create',
    'wholesale.sale.edit',
    'wholesale.sale.delete',
    'wholesale.sale.share',
    'wholesale.sale.print',
    'wholesale.sale.export',
    'wholesale.purchase.view',
    'wholesale.purchase.view_all',
    'wholesale.purchase.create',
    'wholesale.purchase.edit',
    'wholesale.purchase.delete',
    'wholesale.purchase.share',
    'wholesale.purchase.print',
    'wholesale.purchase.export',
    'wholesale.sale_return.view',
    'wholesale.sale_return.create',
    'wholesale.sale_return.edit',
    'wholesale.sale_return.delete',
    'wholesale.sale_return.print',
    'wholesale.sale_return.share',
    'wholesale.customers.view',
    'wholesale.customers.create',
    'wholesale.customers.edit',
    'wholesale.customers.delete',
    'wholesale.customers.share',
    'wholesale.customers.export',
    'wholesale.orders.view',
    'wholesale.orders.edit',
    'wholesale.orders.delete',
    'wholesale.orders.share',
    'wholesale.expense.view',
    'wholesale.expense.view_all',
    'wholesale.expense.create',
    'wholesale.expense.edit',
    'wholesale.expense.delete',
    'wholesale.expense.share',
    'wholesale.expense.print',
    'wholesale.payment.view',
    'wholesale.payment.create',
    'wholesale.payment.edit',
    'wholesale.payment.delete',
    'wholesale.website.view',
    'wholesale.website.banners_manage',
    'wholesale.website.ads_manage',
    'wholesale.website.popups_manage',
    'wholesale.website.notifications_manage',
    'wholesale.products.view',
    'wholesale.products.create',
    'wholesale.products.edit',
    'wholesale.products.delete',
    'wholesale.products.view_cost',
    'wholesale.suppliers.view',
    'wholesale.suppliers.create',
    'wholesale.suppliers.edit',
    'wholesale.suppliers.delete',
    'wholesale.invoice.print',
    'wholesale.invoice.share',
    'wholesale.reports.view',
    'wholesale.reports.export',
    'wholesale.reports.view_cost',
    'wholesale.reports.view_profit',
    'wholesale.more_menu.view',
    'wholesale.more_menu.categories',
    'wholesale.more_menu.customer_ledger',
    'wholesale.more_menu.alerts',
    'wholesale.more_menu.banner_ads',
    'wholesale.more_menu.website_banners',
    'wholesale.more_menu.website_settings',
    'wholesale.more_menu.invoice_settings',
    'wholesale.more_menu.suppliers_menu',
    'wholesale.more_menu.stock_count',
    'wholesale.more_menu.import_vyapar',
    'wholesale.more_menu.report_export',
    'wholesale.more_menu.customize_tabs'
  ]),
  RoleTemplate('Vault Man', 'Company Vault documents and files for the chosen shops. No transactions or setup.', [
    'important_papers.view',
    'important_papers.documents.view',
    'important_papers.documents.view_own',
    'important_papers.documents.view_details',
    'important_papers.documents.create',
    'important_papers.documents.edit',
    'important_papers.documents.edit_own',
    'important_papers.documents.delete',
    'important_papers.documents.delete_own',
    'important_papers.documents.share',
    'important_papers.documents.download',
    'important_papers.attachment.upload',
    'important_papers.attachment.replace',
    'important_papers.view_sensitive'
  ]),
  RoleTemplate('Auditor', 'Daily Report only, view only, for the chosen shops.',
      ['daily_report.view', 'shop.sale.view_all', 'shop.withdraw.view_all', 'shop.purchase.view_all', 'shop.expense.view_all']),
];

String pageViewKey(RbaPage p) => '${p.key}.view';
String featureKey(RbaPage p, RbaFeature f, String a) => f.key.isEmpty ? '${p.key}.$a' : '${p.key}.${f.key}.$a';
List<String> featureKeys(RbaPage p, RbaFeature f) => [for (final a in f.actions) featureKey(p, f, a)];
List<String> pageKeys(RbaPage p) => [pageViewKey(p), for (final f in p.features) ...featureKeys(p, f)];
final allKeys = {for (final p in rbaPages) ...pageKeys(p)};

bool isShopKey(String k) => k.startsWith('shop.');
bool isPaperKey(String k) => k.startsWith('important_papers.documents.') || k.startsWith('important_papers.attachment.') || k.startsWith('purchase_tax.');

/// Rows for the rba_permissions table.
List<Map<String, dynamic>> registryRows() => [
      for (final p in rbaPages) ...[
        {'permission_key': pageViewKey(p), 'module': p.key, 'section': null, 'feature': null, 'action': 'view', 'description': '${p.label} · View page'},
        for (final f in p.features)
          for (final a in f.actions)
            {
              'permission_key': featureKey(p, f, a),
              'module': p.key,
              'section': f.key.isEmpty ? null : f.key,
              'feature': f.label,
              'action': a,
              'description': '${p.label} · ${f.label} · ${actionLabel[a] ?? a}'
            },
      ],
    ];

// ---- levels: a simple view of the keys ----
const levels = [('none', 'No access'), ('view', 'View only'), ('entry', 'View & entry'), ('full', 'Full control')];
const _entryActions = {'create', 'edit', 'edit_own', 'print', 'share', 'upload', 'replace', 'download', 'view_details', 'verify'};
bool _isView(String a) => a == 'view' || (a.startsWith('view_') && !const {'view_cost', 'view_profit', 'view_sensitive'}.contains(a));

Set<String> levelKeys(RbaPage p, RbaFeature f, String level) {
  if (level == 'none') return {};
  final view = f.viewOnly ?? f.actions.where(_isView).toList();
  final acts = level == 'full'
      ? f.actions
      : level == 'view'
          ? view
          : [...view, ...f.actions.where(_entryActions.contains)];
  return {for (final a in acts) featureKey(p, f, a)};
}

bool _matches(RbaPage p, RbaFeature f, Set<String> keys, String level) {
  final want = levelKeys(p, f, level), have = featureKeys(p, f).where(keys.contains).toSet();
  return want.length == have.length && want.every(keys.contains);
}

const _presets = ['view', 'entry', 'full'];

String featureLevel(RbaPage p, RbaFeature f, Set<String> keys) {
  if (!featureKeys(p, f).any(keys.contains)) return 'none';
  return _presets.where((l) => _matches(p, f, keys, l)).firstOrNull ?? 'custom';
}

String pageLevel(RbaPage p, Set<String> keys) {
  final view = keys.contains(pageViewKey(p));
  if (p.features.isEmpty) return view ? 'full' : 'none';
  if (!p.features.any((f) => featureKeys(p, f).any(keys.contains))) return view ? 'view' : 'none';
  return _presets.where((l) => p.features.every((f) => _matches(p, f, keys, l))).firstOrNull ?? 'custom';
}

Set<String> setPageLevel(RbaPage p, Set<String> keys, String level) {
  final n = {...keys}..removeAll(pageKeys(p));
  if (level == 'none') return n;
  n.add(pageViewKey(p));
  for (final f in p.features) {
    n.addAll(levelKeys(p, f, level));
  }
  return n;
}

Set<String> setFeatureLevel(RbaPage p, RbaFeature f, Set<String> keys, String level) {
  final n = {...keys}
    ..removeAll(featureKeys(p, f))
    ..addAll(levelKeys(p, f, level));
  if (level != 'none') {
    n.add(pageViewKey(p));
  } else if (!p.features.any((x) => featureKeys(p, x).any(n.contains))) {
    n.remove(pageViewKey(p));
  }
  return n;
}
