// Port of src/hooks/use-user-access.tsx, src/hooks/use-rba.tsx and src/lib/page-access.ts.

const allPages = <String>[
  'summary',
  'shop',
  'reports',
  'daily-closing',
  'ai-insights',
  'employees',
  'company-transactions',
  'settings',
  'store-admin',
  'sales-return',
  'my-expenses',
  'employee-expenses',
  'price-compare',
  'company-vault',
  'purchase-tax',
  'daily-report',
  'invoice-settings',
];

/// pageKey -> Rules By Ahsan "view page" key (`${rbaPage.key}.view`).
const pageViewKey = <String, String>{
  'shop': 'shop.view',
  'store-admin': 'wholesale.view',
  'company-vault': 'important_papers.view',
  'purchase-tax': 'purchase_tax.view',
  'daily-report': 'daily_report.view',
  'price-compare': 'price_compare.view',
  'my-expenses': 'my_wallet.view',
  'reports': 'reports.view',
  'summary': 'summary.view',
  'daily-closing': 'daily_closing.view',
  'employees': 'employees.view',
  'company-transactions': 'company_transactions.view',
  'sales-return': 'sales_return.view',
  'ai-insights': 'ai_insights.view',
  'settings': 'settings.view',
};

const _roleDefaults = <String, List<String>>{
  'super_admin': allPages,
  'admin': allPages,
  'manager': [
    'summary',
    'shop',
    'reports',
    'daily-closing',
    'ai-insights',
    'employees',
    'company-transactions',
    'settings',
    'store-admin',
    'sales-return',
    'my-expenses',
    'employee-expenses',
    'price-compare',
    'company-vault',
    'purchase-tax',
    'daily-report',
  ],
  'accountant': ['reports', 'daily-closing', 'summary', 'price-compare', 'daily-report'],
  'cashier': ['shop', 'price-compare', 'my-expenses', 'daily-report'],
  'purchaser': ['price-compare', 'my-expenses'],
  'verifier': ['price-compare', 'my-expenses'],
  'deliveryman': ['store-admin', 'price-compare', 'my-expenses'],
  'sales_delivery': ['store-admin', 'price-compare', 'my-expenses'],
  'salesman': ['price-compare', 'my-expenses'],
  'staff': ['summary', 'shop', 'reports', 'price-compare', 'my-expenses', 'daily-report'],
  'viewer': [],
};

List<String> computeAllowedPages(List<String> roles, List<String> grants) {
  if (roles.contains('super_admin') || roles.contains('admin')) return allPages;
  final set = <String>{...grants};
  for (final r in roles) {
    set.addAll(_roleDefaults[r] ?? const []);
    if (r != 'viewer') set.add('price-compare');
  }
  return allPages.where(set.contains).toList();
}

class RbaAssignment {
  final String id, roleId, roleName, scope;
  final bool allShops;
  final Set<String> keys;
  final List<String> shopIds, cashierIds;
  RbaAssignment({
    required this.id,
    required this.roleId,
    required this.roleName,
    required this.scope,
    required this.allShops,
    required this.keys,
    required this.shopIds,
    required this.cashierIds,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'roleId': roleId,
        'roleName': roleName,
        'scope': scope,
        'allShops': allShops,
        'keys': keys.toList(),
        'shopIds': shopIds,
        'cashierIds': cashierIds,
      };

  static RbaAssignment fromJson(Map<String, dynamic> j) => RbaAssignment(
        id: '${j['id']}',
        roleId: '${j['roleId']}',
        roleName: '${j['roleName'] ?? ''}',
        scope: '${j['scope'] ?? ''}',
        allShops: j['allShops'] == true,
        keys: {for (final k in (j['keys'] as List? ?? [])) k.toString()},
        shopIds: [for (final s in (j['shopIds'] as List? ?? [])) s.toString()],
        cashierIds: [for (final s in (j['cashierIds'] as List? ?? [])) s.toString()],
      );
}

class RbaSelf {
  final bool enabled;
  final Set<String> keys;
  final List<String> shopIds;
  final bool allShops;
  final List<RbaAssignment> assignments;
  const RbaSelf({this.enabled = false, this.keys = const {}, this.shopIds = const [], this.allShops = false, this.assignments = const []});

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'keys': keys.toList(),
        'shopIds': shopIds,
        'allShops': allShops,
        'assignments': [for (final a in assignments) a.toJson()],
      };

  /// Round-trips through [toJson]; used to keep access on the phone for offline start-ups.
  static RbaSelf fromJson(Map<String, dynamic> j) => RbaSelf(
        enabled: j['enabled'] == true,
        keys: {for (final k in (j['keys'] as List? ?? [])) k.toString()},
        shopIds: [for (final s in (j['shopIds'] as List? ?? [])) s.toString()],
        allShops: j['allShops'] == true,
        assignments: [for (final a in (j['assignments'] as List? ?? [])) RbaAssignment.fromJson((a as Map).cast<String, dynamic>())],
      );

  static RbaSelf parse(dynamic raw) {
    if (raw is! Map || raw['controlled'] != true) return const RbaSelf();
    final list = (raw['assignments'] as List? ?? []).map((a) {
      final scope = (a['shop_scope'] as String?) ?? ((a['all_shops'] == true) ? 'all_view' : 'specific');
      final keys = <String>{
        for (final k in (a['keys'] as List? ?? []).map((e) => e.toString()))
          if (scope != 'hide' || !k.startsWith('shop.')) k,
      };
      return RbaAssignment(
        id: '${a['id']}',
        roleId: '${a['role_id']}',
        roleName: '${a['role_name'] ?? ''}',
        scope: scope,
        allShops: a['all_shops'] == true,
        keys: keys,
        shopIds: (a['shop_ids'] as List? ?? []).map((e) => e.toString()).toList(),
        cashierIds: (a['cashier_ids'] as List? ?? []).map((e) => e.toString()).toList(),
      );
    }).toList();
    final keys = <String>{for (final a in list) ...a.keys};
    final shopAssign = list.where((a) => a.keys.any((k) => k.startsWith('shop.'))).toList();
    return RbaSelf(
      enabled: true,
      keys: keys,
      assignments: list,
      allShops: shopAssign.any((a) => a.allShops),
      shopIds: {for (final a in shopAssign) ...a.shopIds}.toList(),
    );
  }
}

class UserAccess {
  final String userId;
  final List<String> roles;
  final List<String> grants;
  final List<String> legacyShopIds;
  final String? landingPage;
  final String? globalLanding;
  final RbaSelf rba;

  UserAccess(
      {required this.userId,
      required this.roles,
      required this.grants,
      required this.legacyShopIds,
      required this.landingPage,
      required this.rba,
      this.globalLanding});

  bool get isSuperAdmin => roles.contains('super_admin');
  bool get isAdmin => isSuperAdmin || roles.contains('admin');
  bool get isManager => roles.contains('manager');
  bool get isAccountant => roles.contains('accountant');
  bool get isCashier => roles.contains('cashier');
  bool get isPurchaser => roles.contains('purchaser');
  bool get isVerifier => roles.contains('verifier');
  bool get isDeliveryman => roles.contains('deliveryman');
  bool get isSalesDelivery => roles.contains('sales_delivery');
  bool get isReadOnly => roles.isNotEmpty && roles.every((r) => r == 'viewer');
  bool get rbaActive => rba.enabled && !isAdmin;
  bool get canVerify => isAdmin || isManager || isAccountant || isVerifier;

  List<String> get allowed =>
      rbaActive ? allPages.where((k) => pageViewKey[k] != null && rba.keys.contains(pageViewKey[k])).toList() : computeAllowedPages(roles, grants);

  bool get hasAllShops => rbaActive ? rba.allShops : (isAdmin || isManager);
  List<String> get shopIds => rbaActive ? rba.shopIds : legacyShopIds;

  bool hasPage(String key) => isAdmin || allowed.contains(key);

  bool canAccessShop(String? sid) {
    if (rbaActive) return sid != null && (rba.allShops || shopIds.contains(sid));
    if (hasAllShops) return true;
    if (sid == null) return true;
    return shopIds.contains(sid);
  }

  /// Rules By Ahsan action check (always true when the old system applies).
  bool can(String key) => !rbaActive || rba.keys.contains(key);

  /// Strict: admins, or a Rules By Ahsan user granted `key`.
  bool has(String key) => isAdmin || (rbaActive && rba.keys.contains(key));

  bool canShop(String key, {String? shopId, String? cashierId, bool checkShop = true, bool checkCashier = false}) {
    if (!rbaActive) return true;
    return rba.assignments.any((x) =>
        x.keys.contains(key) &&
        (!checkShop || (shopId != null && (x.allShops || x.shopIds.contains(shopId)))) &&
        (!checkCashier || x.cashierIds.isEmpty || (cashierId != null && x.cashierIds.contains(cashierId))));
  }

  /// Own / assigned-cashier / all check on an existing shop entry.
  bool canShopEntry(String verb, Map e) {
    if (!rbaActive) return true;
    final section = '${e['entry_type']}';
    final shopId = '${e['shop_id']}';
    final cashierId = e['cashier_id']?.toString();
    return rba.assignments.any((x) =>
        (x.allShops || x.shopIds.contains(shopId)) &&
        (x.keys.contains('shop.$section.${verb}_all') ||
            (x.keys.contains('shop.$section.${verb}_own') && e['created_by']?.toString() == userId) ||
            (x.keys.contains('shop.$section.${verb}_assigned') && cashierId != null && (x.cashierIds.isEmpty || x.cashierIds.contains(cashierId)))));
  }

  String get primaryRoute {
    final a = allowed;
    if (landingPage != null && landingPage!.isNotEmpty) {
      final k = landingPage!.replaceAll(RegExp(r'^/+'), '').split('/').first;
      if (hasPage(k)) return k;
    }
    if (globalLanding != null && globalLanding!.isNotEmpty && hasPage(globalLanding!)) return globalLanding!;
    if (isCashier && a.contains('shop')) return 'shop';
    if ((isDeliveryman || isSalesDelivery) && a.contains('store-admin')) return 'store-admin';
    if ((isAdmin || isManager) && a.contains('summary')) return 'summary';
    if (a.contains('summary')) return 'summary';
    return a.isNotEmpty ? a.first : 'no-access';
  }

  /// Keeps this access on the phone so the app can open with no internet at all.
  Map<String, dynamic> toJson() => {
        'userId': userId,
        'roles': roles,
        'grants': grants,
        'legacyShopIds': legacyShopIds,
        'landingPage': landingPage,
        'globalLanding': globalLanding,
        'rba': rba.toJson(),
      };

  factory UserAccess.fromJson(Map<String, dynamic> j) => UserAccess(
        userId: '${j['userId']}',
        roles: [for (final r in (j['roles'] as List? ?? [])) r.toString()],
        grants: [for (final g in (j['grants'] as List? ?? [])) g.toString()],
        legacyShopIds: [for (final s in (j['legacyShopIds'] as List? ?? [])) s.toString()],
        landingPage: j['landingPage']?.toString(),
        globalLanding: j['globalLanding']?.toString(),
        rba: j['rba'] is Map ? RbaSelf.fromJson((j['rba'] as Map).cast<String, dynamic>()) : const RbaSelf(),
      );
}
