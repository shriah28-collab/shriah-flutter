// Data helpers for the Shop page (src/routes/_app/shop.tsx + components/shop-delivery.tsx).
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/log.dart';
import '../../core/session.dart';

const shopKinds = ['sale', 'purchase', 'expense', 'withdraw'];

double shopEntryAmount(Map e) {
  switch (e['entry_type']) {
    case 'sale':
      return (toNum(e['pos_sale']) + toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale'])).toDouble();
    case 'purchase':
      return toNum(e['purchase_amount']).toDouble();
    case 'expense':
      return toNum(e['expense_amount']).toDouble();
    case 'withdraw':
      return toNum(e['withdraw_amount']).toDouble();
  }
  return 0;
}

class ShopData {
  List<Map<String, dynamic>> shops = [];
  List<Map<String, dynamic>> cashiers = [];
  List<Map<String, dynamic>> entries = [];
  List<Map<String, dynamic>> deliveries = [];
  Map<String, Map<String, dynamic>> profiles = {};
  Map<String, List<String>> roles = {};

  Map<String, dynamic>? shop(String? id) => shops.where((s) => s['id'] == id).firstOrNull;
  String shopName(String? id) => '${shop(id)?['name'] ?? '—'}';
  String? cashierName(String? id) => cashiers.where((c) => c['id'] == id).firstOrNull?['name']?.toString();

  /// Same fallbacks as the web list: cashier → creator name → Admin / Unknown Cashier.
  String saleCashierLabel(Map e) {
    final c = cashierName(e['cashier_id']?.toString());
    if (c != null) return c;
    final by = e['created_by']?.toString();
    if (by != null) {
      final p = profiles[by];
      final nm = [p?['full_name'], p?['username'], (p?['email'] as String?)?.split('@').first]
          .firstWhere((x) => x != null && '$x'.isNotEmpty, orElse: () => null);
      if (nm != null) return '$nm';
      final r = roles[by] ?? [];
      return (r.contains('admin') || r.contains('super_admin')) ? 'Admin' : 'Unknown Cashier';
    }
    return 'Unknown Cashier';
  }

  static Future<ShopData> load({int? viewDays}) async {
    final d = ShopData();
    // Each query answers on its own: while offline, a table with no copy on the phone
    // contributes "no data" instead of failing the whole page.
    dynamic part(dynamic Function() fn) =>
        fn().then<dynamic>(
          (v) => v,
          onError: (Object e, StackTrace st) {
            logError('shop-data:load', e, st);
            return null;
          },
        );
    final r = await Future.wait<dynamic>([
      part(() => db.from('shops').select().eq('is_deleted', false)),
      part(() => db.from('cashiers').select().eq('is_deleted', false).order('name')),
      part(() => fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).order('txn_date', ascending: false).order('created_at', ascending: false).order('id'))),
      part(() => db.from('shop_deliveries').select().order('entry_date', ascending: false).order('created_at', ascending: false).limit(500)),
      part(() => db.from('profiles').select('id, full_name, username, email')),
      part(() => db.from('user_roles').select('user_id, role')),
    ]);
    d.shops = sortShops(rows(r[0]));
    d.cashiers = rows(r[1]);
    var entries = rows(r[2]);
    if (viewDays != null) {
      final floor = ymd(DateTime.now().toUtc().add(const Duration(hours: 3)).subtract(Duration(days: viewDays)));
      entries = entries.where((e) => '${e['txn_date']}'.compareTo(floor) >= 0).toList();
    }
    d.entries = entries;
    d.deliveries = rows(r[3]);
    d.profiles = {for (final p in rows(r[4])) '${p['id']}': p};
    for (final x in rows(r[5])) {
      d.roles.putIfAbsent('${x['user_id']}', () => []).add('${x['role']}');
    }
    return d;
  }
}

Future<List<Map<String, dynamic>>> deliveryMen(String shopId) async =>
    rows(await db.from('shop_delivery_men').select('id,shop_id,name,active').eq('shop_id', shopId).eq('active', true).order('name'));

/// Shop date range presets, anchored to the working date.
({String from, String to}) rangeBounds(String kind, String workingDate, String customFrom, String customTo) {
  final p = workingDate.split('-').map(int.parse).toList();
  final anchor = DateTime(p[0], p[1], p[2]);
  switch (kind) {
    case 'today':
      return (from: ymd(anchor), to: ymd(anchor));
    case 'yesterday':
      final y = anchor.subtract(const Duration(days: 1));
      return (from: ymd(y), to: ymd(y));
    case 'week':
      return (from: ymd(DateTime(anchor.year, anchor.month, anchor.day - 6)), to: ymd(anchor));
    case 'month':
      return (from: ymd(DateTime(anchor.year, anchor.month, 1)), to: ymd(anchor));
  }
  return (from: customFrom, to: customTo);
}

String rangeLabel(String kind, ({String from, String to}) b) {
  switch (kind) {
    case 'today':
      return 'Today';
    case 'yesterday':
      return 'Yesterday';
    case 'week':
      return 'Last 7 Days';
    case 'month':
      return 'This Month';
  }
  if (b.from.isNotEmpty && b.to.isNotEmpty) return '${b.from} → ${b.to}';
  if (b.from.isNotEmpty) return 'From ${b.from}';
  if (b.to.isNotEmpty) return 'Until ${b.to}';
  return 'Custom';
}

const filterField = {
  'pos_sale': ['pos_sale', 'POS Sale'],
  'cash_sale': ['cash_sale', 'Cash Sale'],
  'bank_sale': ['bank_sale', 'Bank Sale'],
  'credit_sale': ['credit_sale', 'Credit Sale'],
  'purchase': ['purchase_amount', 'Purchase'],
  'expense': ['expense_amount', 'Expense'],
  'withdraw': ['withdraw_amount', 'Withdraw'],
  'difference': ['difference', 'Difference'],
};

bool matchesFilter(Map e, String f) {
  final t = e['entry_type'];
  switch (f) {
    case 'pos_sale':
      return t == 'sale' && toNum(e['pos_sale']) > 0;
    case 'cash_sale':
      return t == 'sale' && toNum(e['cash_sale']) > 0;
    case 'bank_sale':
      return t == 'sale' && toNum(e['bank_sale']) > 0;
    case 'credit_sale':
      return t == 'sale' && toNum(e['credit_sale']) > 0;
    case 'difference':
      return t == 'sale' && toNum(e['difference']) != 0;
    default:
      return t == f;
  }
}
