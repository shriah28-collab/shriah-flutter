part of 'offline.dart';

class FileReadCache implements ReadCache {
  final Directory dir;
  int _puts = 0;
  FileReadCache(this.dir);

  File _f(String key) => File('${dir.path}/${cacheFileName(key)}.json');

  @override
  Future<CachedResponse?> get(String key) async {
    final f = _f(key);
    if (!await f.exists()) return null;
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (j['key'] != key) return null;
      return CachedResponse((j['status'] as num).toInt(), {for (final e in (j['headers'] as Map).entries) '${e.key}': '${e.value}'},
          base64Decode('${j['body']}'), (j['savedAt'] as num).toInt());
    } catch (e, st) {
      logError('offline:cache-read', e, st);
      return null;
    }
  }

  @override
  Future<void> put(String key, CachedResponse r) async {
    await dir.create(recursive: true);
    final f = _f(key);
    final tmp = File('${f.path}.${newUuid()}.tmp'); // two answers saved at the same moment never share a file
    await tmp.writeAsString(jsonEncode({'key': key, 'status': r.status, 'headers': r.headers, 'body': base64Encode(r.body), 'savedAt': r.savedAt}));
    await tmp.rename(f.path);
    if (++_puts % 25 == 0) await _prune();
  }

  /// Keeps the copy under [_maxCacheTotal]: the oldest saved answers go first.
  Future<void> _prune() async {
    final files = <(File, int, DateTime)>[];
    var total = 0;
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final s = await f.stat();
      files.add((f, s.size, s.modified));
      total += s.size;
    }
    if (total <= _maxCacheTotal) return;
    files.sort((a, b) => a.$3.compareTo(b.$3));
    for (final (f, size, _) in files) {
      if (total <= _maxCacheTotal * 0.8) break;
      await f.delete();
      total -= size;
    }
  }

  @override
  Future<void> clear() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  Future<int> size() async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final f in dir.list()) {
      if (f is File) total += await f.length();
    }
    return total;
  }
}

/* ------------------------------------------------------------------ downloaded tables */

/// Tables kept on the phone by "Download for offline". Tables with a date column keep only the last
/// [offlineDownloadDays] days; offline, list queries are answered from that copy (unbounded lists get
/// the 90-day view, queries asking for older dates are still refused, and exact single-row lookups
/// need a row inside the window).
const offlineDownloadTables = <(String, String?)>[
  ('shops', null),
  ('cashiers', null),
  ('employees', null),
  ('profiles', null),
  ('pos_customers', null),
  ('shop_products_safe', null),
  ('wholesale_expense_categories', null),
  ('price_compare_products', null),
  // Whole tables: a product's price history and a wallet's history are read with no date range.
  ('price_compare_records', null),
  ('shop_entries', 'txn_date'),
  ('shop_sales', 'txn_date'),
  ('pos_payments', 'txn_date'),
  ('wholesale_expenses', 'expense_date'),
  ('employee_expenses', null),
  ('employee_entries', 'txn_date'),
  // Added so Daily Closing, Company Transactions and the Vault open with no internet at all.
  ('warehouse_ledger', 'txn_date'),
  ('transactions', 'txn_date'),
  // Whole table, no date window: the closing screen asks "latest closing before date" with no
  // lower bound, which the 90-day window check would reject offline.
  ('daily_closings', null),
  ('company_transactions', 'txn_date'),
  ('company_opening_balances', null),
  ('vault_documents', null),
  ('vault_categories', null),
  ('vault_actions', null),
  ('vault_transactions', 'txn_date'),
  // The remaining pages: home, shop, daily report, approvals, workspace and payroll reads.
  ('cash_in_hand_snapshots', null),
  ('employee_expense_categories', null),
  ('shop_purchases', 'txn_date'),
  ('shop_deliveries', 'entry_date'),
  ('shop_delivery_men', null),
  ('entry_approvals', null),
  ('monthly_closings', null),
  ('payslips', 'month'),
  // Small reference tables the pages read all the time (role lists, categories, reports,
  // approvals and workspace) — kept whole, so a miss on any one of them can never blank a page.
  ('user_roles', null),
  ('shop_categories', null),
  ('shop_products', null),
  ('parties', null),
  ('categories', null),
  ('app_settings', null),
  ('review_requests', null),
  ('rba_roles', null),
  ('rba_user_roles', null),
  ('invoice_settings', null),
  ('website_settings', null),
  ('sales_returns', null),
  ('sales_return_items', null),
  ('stock_count_sessions', null),
  ('stock_count_items', null),
  ('pos_sale_edits', null),
  ('pos_customer_opening_edits', null),
  ('monthly_snapshots', null),
  ('profit_snapshots', null),
  ('shop_orders', 'created_at'),
  ('shop_notifications', 'created_at'),
  // Price Compare search and import: invoice names, matching rules, voice names, tags, drafts, history, invoice rules.
  ('price_compare_name_aliases', null),
  ('price_compare_match_rules', null),
  ('price_compare_voice_aliases', null),
  ('price_compare_ai_tags', null),
  ('price_compare_import_drafts', null),
  ('price_compare_imports', 'created_at'),
  ('price_compare_invoice_rules', null),
];
const offlineDownloadDays = 90;

class Snapshot {
  final String table;
  final List<Map<String, dynamic>> rows;
  final int savedAt;
  final String? dateCol, since;
  Snapshot(this.table, this.rows, this.savedAt, {this.dateCol, this.since});

  Map<String, dynamic> toJson() => {'table': table, 'rows': rows, 'savedAt': savedAt, 'dateCol': dateCol, 'since': since};
  factory Snapshot.fromJson(Map<String, dynamic> j) => Snapshot(
        '${j['table']}',
        [for (final r in j['rows'] as List) Map<String, dynamic>.from(r as Map)],
        (j['savedAt'] as num).toInt(),
        dateCol: j['dateCol'] as String?,
        since: j['since'] as String?,
      );
}

abstract class SnapshotStore {
  Future<Map<String, Snapshot>> load(String owner);
  Future<void> save(String owner, Snapshot s);
  Future<void> clear();
  Future<int> size();
}

class MemorySnapshotStore implements SnapshotStore {
  final _m = <String, Map<String, Snapshot>>{};
  @override
  Future<Map<String, Snapshot>> load(String owner) async => {...?_m[owner]};
  @override
  Future<void> save(String owner, Snapshot s) async => (_m[owner] ??= {})[s.table] = s;
  @override
  Future<void> clear() async => _m.clear();
  @override
  Future<int> size() async => _m.length;
}

/// Longer texts are read and written beside the screen's own thread, so scrolling never stops for them.
const _bigText = 200000;
Map<String, dynamic> _decode(String text) => jsonDecode(text) as Map<String, dynamic>;

/// One JSON file per table, in a folder per account.
class FileSnapshotStore implements SnapshotStore {
  final Directory dir;
  FileSnapshotStore(this.dir);

  @override
  Future<Map<String, Snapshot>> load(String owner) async {
    final d = Directory('${dir.path}/$owner');
    final out = <String, Snapshot>{};
    if (!await d.exists()) return out;
    await for (final f in d.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final text = await f.readAsString();
        final s = Snapshot.fromJson(text.length < _bigText ? jsonDecode(text) as Map<String, dynamic> : await compute(_decode, text));
        out[s.table] = s;
      } catch (e, st) {
        logError('offline:snapshot-read', e, st);
      }
    }
    return out;
  }

  @override
  Future<void> save(String owner, Snapshot s) async {
    final d = Directory('${dir.path}/$owner');
    await d.create(recursive: true);
    final f = File('${d.path}/${s.table}.json');
    final tmp = File('${f.path}.tmp');
    final j = s.toJson();
    await tmp.writeAsString(s.rows.length < 300 ? jsonEncode(j) : await compute(jsonEncode, j), flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> clear() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  Future<int> size() async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final f in dir.list(recursive: true)) {
      if (f is File) total += await f.length();
    }
    return total;
  }
}

/// [partial]: the list was asked without dates, but the phone keeps only the last [offlineDownloadDays] days.
typedef LocalAnswer = ({int status, Map<String, String> headers, Uint8List body, int savedAt, bool partial});

/// Zone key set by `fetchAllRows(complete: true)`: the rows are added up, so a partial copy is no answer.
const needAllRows = #needAllRows;

String _dateOnly(String v) => v.length >= 10 ? v.substring(0, 10) : v;

bool _wantsObject(Map<String, String> headers) => RegExp(r'vnd\.pgrst\.object', caseSensitive: false).hasMatch(_header(headers, 'accept') ?? '');

/* ------------------------------------------------------------------ the queue */

class FlushResult {
  final int sent, failed;
  const FlushResult(this.sent, this.failed);
}
