// Port of the web app's offline entry (src/lib/offline-queue.ts + offline-cache.ts).
//
// Every Supabase request goes through [OfflineClient]:
//  - Writes (insert / edit) to [offlineTables] and uploads to [offlineBuckets] are saved on the phone
//    when there is no internet and answered with a normal-looking success, so every form keeps working.
//    They are sent to the server in the original order when the internet returns.
//  - Reads (lists, look-ups and a few read-only functions) keep a copy on the phone. When the phone is
//    offline the last copy is returned, so pages and pick lists still open.
//  - "Download for offline" keeps whole tables on the phone ([offlineDownloadTables]); offline, list
//    queries are answered from them with [LocalQuery], so a page works even if it was never opened online.
//  - Entries that still wait to be sent are put into every list the app loads, marked [offlineRowKey].
//
// Safety rules (same as the web):
//  - Inserts get an `id` made on the phone before the first try, so sending again can never create a
//    duplicate. A "duplicate id" answer means the first try already arrived and counts as sent.
//  - Items the server rejects (permission, validation, closed month) are kept as "failed" with the
//    server's message and shown to the user; nothing is silently dropped.
//  - Each item belongs to the account that saved it and is only ever sent with that account.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'log.dart';
import 'offline_query.dart';

const offlineTables = {
  'shop_entries',
  'entry_warning_log',
  'shop_sales',
  'pos_payments',
  'pos_customers',
  'wholesale_expenses',
  'employee_expenses',
  'employee_entries',
  'price_compare_products',
  'price_compare_records',
  // Offline start-up: these forms keep working without internet too (queued like the rest).
  'daily_closings',
  'company_transactions',
  'company_opening_balances',
  'vault_documents',
  'vault_categories',
  'vault_actions',
  'vault_transactions',
};
const offlineBuckets = {'attachments', 'shop-product-images'};

/// Read-only database functions whose answers are kept for offline use (start-up access, pick lists, balances).
const cachedRpcs = {
  'my_access_basics',
  'rba_access_of',
  'er_my_rules',
  'er_page_users',
  'company_directory',
  'employee_advance_balance',
  'wh_customer_due',
  'shop_credit_balance',
  'pos_customer_balance',
  'price_compare_company_names',
  'pt_list_shops',
  'get_company_opening', // the wholesale value calculation must not fail on an offline open
};

const _tableLabel = {
  'shop_entries': 'Shop entry',
  'entry_warning_log': 'Entry warning',
  'shop_sales': 'Wholesale sale',
  'pos_payments': 'Customer payment',
  'pos_customers': 'Customer',
  'wholesale_expenses': 'Wholesale expense',
  'employee_expenses': 'Employee expense',
  'employee_entries': 'Employee entry',
  'price_compare_products': 'Price Compare product',
  'price_compare_records': 'Price Compare price',
  'daily_closings': 'Daily closing',
  'company_transactions': 'Company transaction',
  'company_opening_balances': 'Company opening balance',
  'vault_documents': 'Vault document',
  'vault_categories': 'Vault category',
  'vault_actions': 'Vault action',
  'vault_transactions': 'Vault transaction',
};

const _maxCachedBody = 1500000;
const _maxCacheTotal = 20000000;

/* ------------------------------------------------------------------ pure helpers */

enum ReqKind { rest, storage, read }

class Classified {
  final ReqKind kind;
  final String name;
  const Classified(this.kind, this.name);
}

Classified? classifyRequest(Uri u, String method, Uri base) {
  if (u.scheme != base.scheme || u.host != base.host || u.port != base.port) return null;
  final m = method.toUpperCase();
  final rpc = RegExp(r'^/rest/v1/rpc/([a-z0-9_]+)$').firstMatch(u.path);
  if (rpc != null) return m == 'POST' && cachedRpcs.contains(rpc.group(1)) ? Classified(ReqKind.read, rpc.group(1)!) : null;
  final rest = RegExp(r'^/rest/v1/([a-z0-9_]+)$').firstMatch(u.path);
  if (rest != null) {
    final t = rest.group(1)!;
    if (m == 'GET') return Classified(ReqKind.read, t);
    if ((m == 'POST' || m == 'PATCH') && offlineTables.contains(t)) return Classified(ReqKind.rest, t);
    return null;
  }
  final st = RegExp(r'^/storage/v1/object/([a-z0-9_-]+)/.+').firstMatch(u.path);
  if (st != null && offlineBuckets.contains(st.group(1)) && (m == 'POST' || m == 'PUT')) return Classified(ReqKind.storage, st.group(1)!);
  return null;
}

bool isNetworkError(Object e) =>
    e is SocketException || e is http.ClientException || e is HandshakeException || e is TimeoutException || e is HttpException;

/// The `sub` (user id) of a Supabase access token. The token is not verified here; the server does that.
String? tokenOwner(String? token) {
  if (token == null) return null;
  final parts = token.replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '').split('.');
  if (parts.length < 2 || parts[1].isEmpty) return null;
  try {
    final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    final sub = claims is Map ? claims['sub'] : null;
    return sub is String && sub.isNotEmpty ? sub : null;
  } catch (_) {
    return null; // not a JWT (e.g. the public key): no owner
  }
}

final _rnd = Random.secure();
String newUuid() {
  final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Gives every inserted row an `id` (kept if the form already set one). Returns null if the body is not JSON rows.
String? addInsertIds(String body) {
  try {
    final parsed = jsonDecode(body);
    final list = parsed is List ? parsed : [parsed];
    if (!list.every((r) => r is Map)) return null;
    final withIds = [for (final r in list) (r as Map)['id'] == null ? {...r, 'id': newUuid()} : r];
    return jsonEncode(parsed is List ? withIds : withIds.first);
  } catch (_) {
    return null;
  }
}

String summarizeRow(String? body) {
  dynamic row;
  try {
    final p = jsonDecode(body ?? 'null');
    row = p is List ? (p.isEmpty ? null : p.first) : p;
  } catch (_) {
    return '';
  }
  if (row is! Map) return '';
  bool has(Object? v) => v != null && v != '' && v != 0 && v != '0';
  final amount = ['pos_sale', 'cash_sale', 'purchase_amount', 'expense_amount', 'withdraw_amount', 'amount', 'total', 'total_amount', 'net_amount', 'price']
      .map((k) => row[k])
      .firstWhere(has, orElse: () => null);
  final date = row['txn_date'] ?? row['entry_date'] ?? row['expense_date'] ?? row['date'];
  final name = row['customer_name'] ?? row['name'] ?? row['product_name'];
  final notes = row['notes']?.toString();
  return [
    if (has(date)) '$date',
    if (has(row['entry_type'])) '${row['entry_type']}',
    if (has(name)) '$name',
    if (amount != null) 'SAR $amount',
    if (notes != null && notes.isNotEmpty) notes.length > 40 ? notes.substring(0, 40) : notes,
  ].join(' · ');
}

/// Short, stable file name for a cache key.
String cacheFileName(String key) {
  var a = 0x811c9dc5, b = 0x050c5d1f;
  for (final c in key.codeUnits) {
    a = ((a ^ c) * 0x01000193) & 0xffffffff;
    b = ((b ^ c) * 0x01000193 + 0x9e3779b1) & 0xffffffff;
  }
  return '${a.toRadixString(16).padLeft(8, '0')}${b.toRadixString(16).padLeft(8, '0')}${key.length.toRadixString(16)}';
}

String _errorText(int status, String body) {
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      final s = [j['message'] ?? j['error'] ?? j['msg'], j['hint'], j['details']].where((v) => v != null && '$v'.isNotEmpty).join(' — ');
      if (s.isNotEmpty) return s;
    }
  } catch (_) {
    // not JSON: fall through to the status code
  }
  return 'HTTP $status';
}

/* ------------------------------------------------------------------ queued item */

class QueuedItem {
  int seq;
  final String ownerId;
  final int createdAt;
  final ReqKind kind;
  final String method, url, label, summary;
  final Map<String, String> headers;
  final String? body;
  String status; // pending | failed
  String? error;
  int attempts;

  QueuedItem({
    this.seq = 0,
    required this.ownerId,
    required this.createdAt,
    required this.kind,
    required this.method,
    required this.url,
    required this.headers,
    this.body,
    required this.label,
    required this.summary,
    this.status = 'pending',
    this.error,
    this.attempts = 0,
  });

  bool get pending => status == 'pending';

  Map<String, dynamic> toJson() => {
        'seq': seq, 'ownerId': ownerId, 'createdAt': createdAt, 'kind': kind.name, 'method': method, 'url': url,
        'headers': headers, 'body': body, 'label': label, 'summary': summary, 'status': status, 'error': error, 'attempts': attempts,
      };

  factory QueuedItem.fromJson(Map<String, dynamic> j) => QueuedItem(
        seq: (j['seq'] as num).toInt(),
        ownerId: '${j['ownerId']}',
        createdAt: (j['createdAt'] as num).toInt(),
        kind: ReqKind.values.byName('${j['kind']}'),
        method: '${j['method']}',
        url: '${j['url']}',
        headers: {for (final e in (j['headers'] as Map).entries) '${e.key}': '${e.value}'},
        body: j['body'] as String?,
        label: '${j['label']}',
        summary: '${j['summary'] ?? ''}',
        status: '${j['status']}',
        error: j['error'] as String?,
        attempts: (j['attempts'] as num?)?.toInt() ?? 0,
      );
}

/* ------------------------------------------------------------------ storage on the phone */

abstract class QueueStore {
  Future<int> add(QueuedItem item, Uint8List? raw);
  Future<List<QueuedItem>> all();
  Future<void> update(QueuedItem item);
  Future<void> remove(int seq);
  Future<Uint8List?> raw(int seq);
}

class MemoryQueueStore implements QueueStore {
  int _n = 0;
  final _items = <int, QueuedItem>{};
  final _raw = <int, Uint8List>{};
  @override
  Future<int> add(QueuedItem item, Uint8List? raw) async {
    item.seq = ++_n;
    _items[item.seq] = item;
    if (raw != null) _raw[item.seq] = raw;
    return item.seq;
  }

  @override
  Future<List<QueuedItem>> all() async => _items.values.toList()..sort((a, b) => a.seq.compareTo(b.seq));
  @override
  Future<void> update(QueuedItem item) async => _items[item.seq] = item;
  @override
  Future<void> remove(int seq) async {
    _items.remove(seq);
    _raw.remove(seq);
  }

  @override
  Future<Uint8List?> raw(int seq) async => _raw[seq];
}

/// One JSON file per waiting entry (+ a .bin file for an upload) in the app's private folder.
class FileQueueStore implements QueueStore {
  final Directory dir;
  int? _next;
  FileQueueStore(this.dir);

  File _json(int seq) => File('${dir.path}/${seq.toString().padLeft(8, '0')}.json');
  File _bin(int seq) => File('${dir.path}/${seq.toString().padLeft(8, '0')}.bin');

  Future<void> _write(File f, List<int> bytes) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<int> add(QueuedItem item, Uint8List? raw) async {
    await dir.create(recursive: true);
    if (_next == null) {
      final items = await all();
      _next = items.isEmpty ? 1 : items.last.seq + 1;
    }
    item.seq = _next!;
    _next = _next! + 1;
    if (raw != null) await _write(_bin(item.seq), raw);
    await _write(_json(item.seq), utf8.encode(jsonEncode(item.toJson())));
    return item.seq;
  }

  @override
  Future<List<QueuedItem>> all() async {
    if (!await dir.exists()) return [];
    final out = <QueuedItem>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        out.add(QueuedItem.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>));
      } catch (e, st) {
        logError('offline:read-item', e, st);
      }
    }
    return out..sort((a, b) => a.seq.compareTo(b.seq));
  }

  @override
  Future<void> update(QueuedItem item) => _write(_json(item.seq), utf8.encode(jsonEncode(item.toJson())));

  @override
  Future<void> remove(int seq) async {
    for (final f in [_json(seq), _bin(seq)]) {
      if (await f.exists()) await f.delete();
    }
  }

  @override
  Future<Uint8List?> raw(int seq) async {
    final f = _bin(seq);
    return await f.exists() ? f.readAsBytes() : null;
  }
}

class CachedResponse {
  final int status, savedAt;
  final Map<String, String> headers;
  final Uint8List body;
  const CachedResponse(this.status, this.headers, this.body, this.savedAt);
}

abstract class ReadCache {
  Future<CachedResponse?> get(String key);
  Future<void> put(String key, CachedResponse r);
  Future<void> clear();
  Future<int> size();
}

class MemoryReadCache implements ReadCache {
  final _m = <String, CachedResponse>{};
  @override
  Future<CachedResponse?> get(String key) async => _m[key];
  @override
  Future<void> put(String key, CachedResponse r) async => _m[key] = r;
  @override
  Future<void> clear() async => _m.clear();
  @override
  Future<int> size() async => _m.values.fold<int>(0, (s, r) => s + r.body.length);
}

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
    final tmp = File('${f.path}.tmp');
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
  ('price_compare_records', 'record_date'),
  ('shop_entries', 'txn_date'),
  ('shop_sales', 'txn_date'),
  ('pos_payments', 'txn_date'),
  ('wholesale_expenses', 'expense_date'),
  ('employee_expenses', 'txn_date'),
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
        final s = Snapshot.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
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
    await tmp.writeAsString(jsonEncode(s.toJson()), flush: true);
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

typedef LocalAnswer = ({int status, Map<String, String> headers, Uint8List body, int savedAt});

String _dateOnly(String v) => v.length >= 10 ? v.substring(0, 10) : v;

String? _idFromUrl(String url) {
  final p = Uri.parse(url).queryParameters['id'];
  return p != null && p.startsWith('eq.') ? p.substring(3) : null;
}

String? _tableFromUrl(String url) => RegExp(r'^/rest/v1/([a-z0-9_]+)$').firstMatch(Uri.parse(url).path)?.group(1);

bool _wantsObject(Map<String, String> headers) => RegExp(r'vnd\.pgrst\.object', caseSensitive: false).hasMatch(_header(headers, 'accept') ?? '');

/* ------------------------------------------------------------------ the queue */

class FlushResult {
  final int sent, failed;
  const FlushResult(this.sent, this.failed);
}

class OfflineQueue extends ChangeNotifier with WidgetsBindingObserver {
  OfflineQueue._();
  static final OfflineQueue instance = OfflineQueue._();
  @visibleForTesting
  factory OfflineQueue.forTest() => OfflineQueue._();

  late http.Client inner;
  late Uri base;
  late String apiKey;
  late QueueStore store;
  late ReadCache cache;
  late SnapshotStore snapshots;
  final _snapMem = <String, Map<String, Snapshot>>{};
  final _snapDirty = <String>{};
  Timer? _snapSave;

  /// "Download for offline" is running; [downloadStep] is the table being fetched.
  bool downloading = false;
  String? downloadStep;

  /// A valid access token for the signed-in user (refreshed if needed), or null.
  Future<String?> Function() tokenProvider = () async => null;

  /// Called after entries were sent (count) or rejected (count).
  void Function(int sent, int failed)? onFlushed;

  String? _owner;
  List<QueuedItem> items = [];
  bool flushing = false;
  bool offline = false;
  bool usedSavedCopy = false;
  DateTime? lastQueuedOffline;
  Timer? _timer;
  bool _started = false;

  int get pending => items.where((i) => i.pending).length;
  int get failed => items.where((i) => !i.pending).length;

  Future<void> init({
    required http.Client inner,
    required String supabaseUrl,
    required String apiKey,
    QueueStore? store,
    ReadCache? cache,
    SnapshotStore? snapshots,
  }) async {
    this.inner = inner;
    base = Uri.parse(supabaseUrl);
    this.apiKey = apiKey;
    if (store == null || cache == null || snapshots == null) {
      final root = await getApplicationSupportDirectory();
      this.store = store ?? FileQueueStore(Directory('${root.path}/offline/queue'));
      this.cache = cache ?? FileReadCache(Directory('${root.path}/offline/cache'));
      this.snapshots = snapshots ?? FileSnapshotStore(Directory('${root.path}/offline/tables'));
    } else {
      this.store = store;
      this.cache = cache;
      this.snapshots = snapshots;
    }
  }

  /// Automatic sending: every 20 s while something waits, and whenever the app comes back to the front.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (pending > 0) flush();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && pending > 0) flush();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> setOwner(String? owner) async {
    if (owner == _owner) return;
    _owner = owner;
    items = [];
    notifyListeners();
    await refresh();
    if (pending > 0) flush();
  }

  Future<void> refresh() async {
    final owner = _owner;
    try {
      final all = await store.all();
      if (owner != _owner) return;
      items = owner == null ? [] : all.where((i) => i.ownerId == owner).toList();
    } catch (e, st) {
      logError('offline:refresh', e, st);
    }
    notifyListeners();
  }

  void markOnline() {
    if (!offline && !usedSavedCopy) return;
    offline = false;
    usedSavedCopy = false;
    notifyListeners();
  }

  void markUsedSavedCopy() {
    if (usedSavedCopy) return;
    usedSavedCopy = true;
    notifyListeners();
  }

  void markOffline() {
    if (offline) return;
    offline = true;
    notifyListeners();
  }

  /// True right after an entry was kept on the phone because there was no internet (for the save message).
  bool get justSavedOffline => lastQueuedOffline != null && DateTime.now().difference(lastQueuedOffline!) < const Duration(seconds: 4);

  Future<bool> hasPendingFor(String owner) async => (await store.all()).any((i) => i.ownerId == owner && i.pending);

  Future<http.StreamedResponse> enqueue(QueuedItem item, Uint8List? raw, {required bool noInternet}) async {
    await store.add(item, raw);
    if (noInternet) {
      lastQueuedOffline = DateTime.now();
      markOffline();
    }
    await refresh();
    if (!noInternet) Timer(const Duration(milliseconds: 300), flush);
    return syntheticResponse(item);
  }

  Future<FlushResult> flush() async {
    if (flushing) return const FlushResult(0, 0);
    flushing = true;
    notifyListeners();
    var sent = 0, failedNow = 0;
    try {
      final token = await tokenProvider();
      final owner = tokenOwner(token);
      if (token == null || owner == null) return const FlushResult(0, 0);
      final list = (await store.all()).where((i) => i.pending && i.ownerId == owner).toList();
      for (final item in list) {
        final t = await tokenProvider();
        if (t == null || tokenOwner(t) != owner) break;
        final req = http.Request(item.method, Uri.parse(item.url));
        req.headers.addAll(item.headers);
        req.headers['apikey'] = apiKey;
        req.headers['Authorization'] = 'Bearer $t';
        if (item.kind == ReqKind.storage) {
          final raw = await store.raw(item.seq);
          if (raw != null) req.bodyBytes = raw;
        } else {
          req.headers['Prefer'] = _minimalPrefer(item.headers);
          req.headers['Accept'] = 'application/json';
          if (item.body != null) req.body = item.body!;
        }
        http.Response res;
        try {
          res = await http.Response.fromStream(await inner.send(req).timeout(const Duration(seconds: 60)));
        } catch (e) {
          if (isNetworkError(e)) markOffline();
          break; // still no connection: keep everything, try again later
        }
        markOnline();
        if ((res.statusCode >= 200 && res.statusCode < 300) || _alreadyArrived(item, res)) {
          await store.remove(item.seq);
          if (item.kind == ReqKind.rest) await noteWrite(owner, item.method, item.url, item.body, createdAt: item.createdAt);
          sent++;
          continue;
        }
        if (res.statusCode == 401 || res.statusCode == 408 || res.statusCode == 429 || res.statusCode >= 500) {
          item.attempts++;
          await store.update(item);
          break; // sign-in refresh or server hiccup: try again on the next round
        }
        item
          ..status = 'failed'
          ..error = _errorText(res.statusCode, res.body)
          ..attempts = item.attempts + 1;
        await store.update(item);
        failedNow++;
      }
    } catch (e, st) {
      logError('offline:flush', e, st);
    } finally {
      flushing = false;
      await refresh();
    }
    if (sent > 0 || failedNow > 0) onFlushed?.call(sent, failedNow);
    return FlushResult(sent, failedNow);
  }

  Future<void> retry(QueuedItem i) async {
    if (i.ownerId != _owner) return;
    i
      ..status = 'pending'
      ..error = null;
    await store.update(i);
    await refresh();
    await flush();
  }

  Future<void> discard(QueuedItem i) async {
    if (i.ownerId != _owner) return;
    await store.remove(i.seq);
    await refresh();
  }

  /// Removes the saved answers and downloaded tables (not the entries waiting to be sent).
  Future<void> clearCache() async {
    _snapSave?.cancel();
    _snapDirty.clear();
    _snapMem.clear();
    await cache.clear();
    await snapshots.clear();
    notifyListeners();
  }

  Future<int> savedCopySize() async => await cache.size() + await snapshots.size();

  Future<Map<String, Snapshot>> snapsFor(String owner) async {
    final mem = _snapMem[owner];
    if (mem != null) return mem;
    final loaded = await snapshots.load(owner);
    return _snapMem[owner] ??= loaded;
  }

  /// When the tables were last downloaded for the signed-in account (null: never).
  Future<DateTime?> lastDownload() async {
    final owner = _owner;
    if (owner == null) return null;
    final s = await snapsFor(owner);
    if (s.isEmpty) return null;
    return DateTime.fromMillisecondsSinceEpoch(s.values.map((e) => e.savedAt).reduce(min));
  }

  /// "Download for offline": keeps [offlineDownloadTables] on the phone. Throws when there is no internet.
  Future<({int tables, int rows, List<String> errors})> download() async {
    if (downloading) return (tables: 0, rows: 0, errors: <String>[]);
    downloading = true;
    notifyListeners();
    var tables = 0, total = 0;
    final errors = <String>[];
    try {
      final token = await tokenProvider();
      final owner = tokenOwner(token);
      if (token == null || owner == null) throw StateError('Please sign in again.');
      final since = DateTime.now().subtract(const Duration(days: offlineDownloadDays)).toIso8601String().substring(0, 10);
      final mem = await snapsFor(owner);
      for (final (table, dateCol) in offlineDownloadTables) {
        downloadStep = table;
        notifyListeners();
        List<Map<String, dynamic>>? got = [];
        for (var offset = 0;; offset += 1000) {
          final uri = base.replace(path: '/rest/v1/$table', queryParameters: {
            'select': '*',
            'order': 'id.asc',
            'offset': '$offset',
            'limit': '1000',
            if (dateCol != null) dateCol: 'gte.$since',
          });
          final req = http.Request('GET', uri)..headers.addAll({'apikey': apiKey, 'Authorization': 'Bearer $token', 'Accept': 'application/json'});
          final http.Response res;
          try {
            res = await http.Response.fromStream(await inner.send(req).timeout(const Duration(seconds: 60)));
          } catch (e) {
            if (isNetworkError(e)) markOffline();
            rethrow;
          }
          markOnline();
          if (res.statusCode != 200) {
            errors.add('$table: ${_errorText(res.statusCode, res.body)}');
            got = null;
            break;
          }
          final page = jsonDecode(res.body) as List;
          got!.addAll([for (final r in page) Map<String, dynamic>.from(r as Map)]);
          if (page.length < 1000) break;
        }
        if (got == null) continue;
        final snap = Snapshot(table, got, DateTime.now().millisecondsSinceEpoch, dateCol: dateCol, since: dateCol == null ? null : since);
        await snapshots.save(owner, snap);
        mem[table] = snap;
        tables++;
        total += got.length;
      }
    } finally {
      downloading = false;
      downloadStep = null;
      notifyListeners();
    }
    return (tables: tables, rows: total, errors: errors);
  }

  /// Keeps a downloaded table up to date with a write that reached the server.
  Future<void> noteWrite(String owner, String method, String url, String? body, {int? createdAt}) async {
    try {
      final table = _tableFromUrl(url);
      if (table == null || body == null) return;
      final snap = (await snapsFor(owner))[table];
      if (snap == null) return;
      final parsed = jsonDecode(body);
      if (method == 'POST') {
        final now = DateTime.fromMillisecondsSinceEpoch(createdAt ?? DateTime.now().millisecondsSinceEpoch).toUtc().toIso8601String();
        for (final r in (parsed is List ? parsed : [parsed])) {
          if (r is! Map || r['id'] == null) continue;
          final i = snap.rows.indexWhere((x) => '${x['id']}' == '${r['id']}');
          final row = {'created_at': now, 'updated_at': now, 'is_deleted': false, ...Map<String, dynamic>.from(r)};
          if (i >= 0) {
            snap.rows[i] = {...snap.rows[i], ...row};
          } else {
            snap.rows.add(row);
          }
        }
      } else if (method == 'PATCH' && parsed is Map) {
        final id = _idFromUrl(url);
        final i = id == null ? -1 : snap.rows.indexWhere((x) => '${x['id']}' == id);
        if (i < 0) return;
        snap.rows[i] = {...snap.rows[i], ...Map<String, dynamic>.from(parsed)};
      } else {
        return;
      }
      _snapDirty.add('$owner|$table');
      _snapSave?.cancel();
      _snapSave = Timer(const Duration(seconds: 2), _saveDirty);
    } catch (e, st) {
      logError('offline:note-write', e, st);
    }
  }

  Future<void> _saveDirty() async {
    final todo = _snapDirty.toList();
    _snapDirty.clear();
    for (final k in todo) {
      final [owner, table] = k.split('|');
      final s = _snapMem[owner]?[table];
      if (s == null) continue;
      try {
        await snapshots.save(owner, s);
      } catch (e, st) {
        logError('offline:snapshot-save', e, st);
      }
    }
  }

  /// Answer a list query from the downloaded table, or null when that cannot be done exactly.
  Future<LocalAnswer?> localAnswer(String owner, String table, Uri url, Map<String, String> headers) async {
    final snaps = await snapsFor(owner);
    final s = snaps[table];
    if (s == null) return null;
    final LocalQuery q;
    try {
      q = LocalQuery.parse(table, url);
    } on UnsupportedQuery {
      return null;
    }
    final res = q.run(s.rows, (t) => snaps[t]?.rows);
    if (s.dateCol != null) {
      final lb = q.lowerBound(s.dateCol!);
      final inWindow = lb != null && _dateOnly(lb).compareTo(s.since!) >= 0;
      final foundById = q.simple.containsKey('id|eq') && res.rows.isNotEmpty;
      if (_wantsObject(headers)) {
        // A single-object answer must be exact; partial window data would be a wrong row.
        if (!inWindow && !foundById) return null;
      } else {
        if (lb != null && !inWindow) return null; // asks for dates older than the kept window
        final ub = q.upperBound(s.dateCol!);
        if (ub != null && _dateOnly(ub).compareTo(s.since!) <= 0) return null; // asks only for dates before the window
      }
      // An unbounded list read is answered with what is kept on the phone (the last 90 days);
      // the screen already notes that lists are the saved copy, and the same query is re-
      // answered with the full data as soon as the server is reachable.
    }
    final h = {'content-type': 'application/json; charset=utf-8', 'x-offline-copy': '1'};
    final from = q.offset ?? 0;
    h['content-range'] = res.rows.isEmpty ? '*/${res.total}' : '$from-${from + res.rows.length - 1}/${res.total}';
    if (_wantsObject(headers)) {
      if (res.rows.length != 1) {
        return (
          status: 406,
          headers: h,
          body: utf8.encode(jsonEncode({
            'code': 'PGRST116',
            'details': 'Results contain ${res.rows.length} rows, application/vnd.pgrst.object+json requires 1 row',
            'hint': null,
            'message': 'JSON object requested, multiple (or no) rows returned',
          })),
          savedAt: s.savedAt,
        );
      }
      return (status: 200, headers: h, body: utf8.encode(jsonEncode(res.rows.single)), savedAt: s.savedAt);
    }
    return (status: 200, headers: h, body: utf8.encode(jsonEncode(res.rows)), savedAt: s.savedAt);
  }

  /// Puts entries that still wait to be sent into a list answer (new rows, and edits on existing rows).
  /// Returns null when nothing changes.
  Future<({int status, Uint8List body})?> mergePending(String owner, String table, Uri url, Map<String, String> headers, int status, Uint8List body) async {
    final src = owner == _owner ? items : await store.all();
    final pend = [for (final i in src) if (i.ownerId == owner && i.pending && i.kind == ReqKind.rest && _tableFromUrl(i.url) == table) i];
    if (pend.isEmpty) return null;
    final LocalQuery q;
    try {
      q = LocalQuery.parse(table, url);
    } on UnsupportedQuery {
      return null;
    }
    final single = _wantsObject(headers);
    final ok = status >= 200 && status < 300;
    if (!ok && !(single && status == 406)) return null;
    dynamic decoded;
    if (ok && body.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(body));
      } catch (_) {
        return null;
      }
    }
    final list = <Map<String, dynamic>>[
      if (decoded is List)
        for (final r in decoded)
          if (r is Map) Map<String, dynamic>.from(r),
      if (decoded is Map) Map<String, dynamic>.from(decoded),
    ];

    final news = <String, Map<String, dynamic>>{};
    final patches = <String, Map<String, dynamic>>{};
    for (final i in pend) {
      dynamic parsed;
      try {
        parsed = jsonDecode(i.body ?? 'null');
      } catch (_) {
        continue;
      }
      if (i.method == 'POST') {
        final at = DateTime.fromMillisecondsSinceEpoch(i.createdAt).toUtc().toIso8601String();
        for (final r in (parsed is List ? parsed : [parsed])) {
          if (r is Map && r['id'] != null) news['${r['id']}'] = {'created_at': at, 'updated_at': at, 'is_deleted': false, ...Map<String, dynamic>.from(r), offlineRowKey: true};
        }
      } else if (i.method == 'PATCH' && parsed is Map) {
        final id = _idFromUrl(i.url);
        if (id == null) continue;
        final p = Map<String, dynamic>.from(parsed);
        if (news.containsKey(id)) {
          news[id]!.addAll(p);
        } else {
          patches[id] = {...?patches[id], ...p};
        }
      }
    }

    final snaps = (news.isEmpty) ? const <String, Snapshot>{} : await snapsFor(owner);
    List<Map<String, dynamic>>? others(String t) => snaps[t]?.rows;
    var changed = false;
    final out = <Map<String, dynamic>>[];
    for (final r in list) {
      final id = '${r['id']}';
      final n = news.remove(id);
      final p = patches[id];
      if (n == null && p == null) {
        out.add(r);
        continue;
      }
      changed = true;
      final edit = n ?? p!;
      final merged = {...r, for (final e in edit.entries) if (r.containsKey(e.key)) e.key: e.value, offlineRowKey: true};
      if (q.failsOn({...edit}, edit.keys)) continue; // e.g. deleted while offline
      out.add(merged);
    }
    final added = <Map<String, dynamic>>[];
    if ((q.offset ?? 0) == 0) {
      for (final n in news.values) {
        if (q.matches(n)) added.add(q.project(n, others));
      }
    }
    if (!changed && added.isEmpty) return null;
    final combined = [...added.reversed, ...out];
    q.sort(combined);
    if (single) {
      if (combined.length != 1) return null;
      return (status: 200, body: utf8.encode(jsonEncode(combined.single)));
    }
    return (status: 200, body: utf8.encode(jsonEncode(combined)));
  }
}

String _minimalPrefer(Map<String, String> headers) {
  final p = headers.entries.where((e) => e.key.toLowerCase() == 'prefer').map((e) => e.value).firstOrNull ?? '';
  return [...p.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty && !s.startsWith('return=')), 'return=minimal'].join(',');
}

/// The first try reached the server even though the phone did not get the answer.
bool _alreadyArrived(QueuedItem item, http.Response res) {
  final b = res.body;
  if (item.kind == ReqKind.rest) return item.method == 'POST' && res.statusCode == 409 && b.contains('_pkey');
  return (res.statusCode == 409 || res.statusCode == 400) && (b.contains('Duplicate') || b.contains('already exists'));
}

String? _header(Map<String, String> h, String name) {
  for (final e in h.entries) {
    if (e.key.toLowerCase() == name) return e.value;
  }
  return null;
}

/// A normal-looking success answer for a request that was only saved on the phone.
http.StreamedResponse syntheticResponse(QueuedItem item) {
  http.StreamedResponse out(int status, [Object? json]) {
    final bytes = json == null ? Uint8List(0) : utf8.encode(jsonEncode(json));
    return http.StreamedResponse(Stream.value(bytes), status,
        contentLength: bytes.length,
        headers: {'x-offline-queued': '1', if (json != null) 'content-type': 'application/json; charset=utf-8'});
  }

  if (item.kind == ReqKind.storage) {
    final path = Uri.decodeComponent(Uri.parse(item.url).path.replaceFirst(RegExp(r'^/storage/v1/object/'), ''));
    return out(200, {'Id': newUuid(), 'Key': path});
  }
  final wantsRows = RegExp('return=representation', caseSensitive: false).hasMatch(_header(item.headers, 'prefer') ?? '');
  final single = RegExp(r'vnd\.pgrst\.object', caseSensitive: false).hasMatch(_header(item.headers, 'accept') ?? '');
  final now = DateTime.now().toUtc().toIso8601String();
  dynamic parsed;
  try {
    parsed = jsonDecode(item.body ?? 'null');
  } catch (_) {
    parsed = null;
  }
  if (item.method == 'POST') {
    if (!wantsRows) return out(201);
    final rows = [
      for (final r in (parsed is List ? parsed : [parsed]))
        if (r is Map) {'created_at': now, 'updated_at': now, 'is_deleted': false, ...r}
    ];
    return out(201, single ? (rows.isEmpty ? <String, dynamic>{} : rows.first) : rows);
  }
  if (!wantsRows) return out(204);
  final idParam = Uri.parse(item.url).queryParameters['id'];
  final id = idParam != null && idParam.startsWith('eq.') ? idParam.substring(3) : null;
  final row = {if (id != null) 'id': id, if (parsed is Map) ...parsed, 'updated_at': now};
  return out(200, single ? row : [row]);
}

/* ------------------------------------------------------------------ the http client */

/// Wraps the real http client for Supabase (see file comment).
class OfflineClient extends http.BaseClient {
  final OfflineQueue q;
  OfflineClient(this.q);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final cls = classifyRequest(request.url, request.method, q.base);
    if (cls == null) return _pass(request);
    if (cls.kind == ReqKind.read) return _read(request, cls);
    return _write(request, cls);
  }

  bool _ours(Uri u) => u.host == q.base.host;

  Future<http.StreamedResponse> _pass(http.BaseRequest request) async {
    try {
      final r = await q.inner.send(request);
      if (_ours(request.url)) q.markOnline();
      return r;
    } catch (e) {
      if (_ours(request.url) && isNetworkError(e)) q.markOffline();
      rethrow;
    }
  }

  Future<http.StreamedResponse> _read(http.BaseRequest request, Classified cls) async {
    final owner = tokenOwner(_header(request.headers, 'authorization'));
    if (owner == null) return _pass(request);
    final isTable = !request.url.path.contains('/rpc/');
    final body = request is http.Request ? request.body : '';
    final key = '$owner|${request.method}|${request.url}|$body';
    CachedResponse? saved;
    try {
      saved = await q.cache.get(key);
    } catch (e, st) {
      logError('offline:cache-get', e, st);
    }
    final copy = http.Request(request.method, request.url)..headers.addAll(request.headers);
    if (body.isNotEmpty) copy.body = body;

    int status;
    Map<String, String> headers;
    Uint8List bytes;
    String? reason;
    try {
      var future = q.inner.send(copy);
      if (saved != null) future = future.timeout(const Duration(seconds: 20));
      final res = await http.Response.fromStream(await future);
      q.markOnline();
      if (res.statusCode >= 200 && res.statusCode < 300 && res.bodyBytes.length <= _maxCachedBody) {
        unawaited(q.cache
            .put(key, CachedResponse(res.statusCode, res.headers, res.bodyBytes, DateTime.now().millisecondsSinceEpoch))
            .catchError((Object e, StackTrace st) => logError('offline:cache-put', e, st)));
      }
      (status, headers, bytes, reason) = (res.statusCode, res.headers, res.bodyBytes, res.reasonPhrase);
    } catch (e) {
      if (!isNetworkError(e)) rethrow;
      q.markOffline();
      LocalAnswer? local;
      if (isTable) {
        try {
          local = await q.localAnswer(owner, cls.name, request.url, request.headers);
        } catch (e2, st) {
          logError('offline:local-answer', e2, st);
        }
      }
      if (local != null && (saved == null || local.savedAt >= saved.savedAt)) {
        (status, headers, bytes) = (local.status, local.headers, local.body);
      } else if (saved != null) {
        (status, headers, bytes) = (saved.status, {...saved.headers, 'x-offline-cache': '1'}, saved.body);
      } else {
        rethrow;
      }
      q.markUsedSavedCopy();
    }

    if (isTable) {
      try {
        final merged = await q.mergePending(owner, cls.name, request.url, request.headers, status, bytes);
        if (merged != null) {
          status = merged.status;
          bytes = merged.body;
          headers = {
            for (final e in headers.entries)
              if (!const {'content-length', 'content-encoding', 'content-range'}.contains(e.key.toLowerCase())) e.key: e.value,
            'content-type': 'application/json; charset=utf-8',
          };
        }
      } catch (e, st) {
        logError('offline:merge', e, st);
      }
    }
    return http.StreamedResponse(Stream.value(bytes), status, contentLength: bytes.length, headers: headers, reasonPhrase: reason, request: request);
  }

  Future<http.StreamedResponse> _write(http.BaseRequest request, Classified cls) async {
    final owner = tokenOwner(_header(request.headers, 'authorization'));
    if (owner == null) return _pass(request);

    String? body;
    Uint8List? raw;
    final headers = Map<String, String>.of(request.headers);
    if (request is http.Request) {
      body = request.body;
      if (cls.kind == ReqKind.rest && request.method.toUpperCase() == 'POST') body = addInsertIds(body) ?? body;
    } else {
      final stream = request.finalize(); // multipart: this also sets content-type with the boundary
      headers.addAll(request.headers);
      raw = await stream.toBytes();
    }
    final send = http.Request(request.method, request.url)..headers.addAll(headers);
    if (raw != null) {
      send.bodyBytes = raw;
    } else if (body != null && body.isNotEmpty) {
      send.body = body;
    }

    QueuedItem item() {
      final keep = {
        for (final e in headers.entries)
          if (const {'content-type', 'prefer', 'accept', 'accept-profile', 'content-profile', 'x-upsert', 'cache-control'}.contains(e.key.toLowerCase())) e.key: e.value
      };
      final method = request.method.toUpperCase();
      return QueuedItem(
        ownerId: owner,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        kind: cls.kind,
        method: method,
        url: request.url.toString(),
        headers: keep,
        body: raw == null ? body : null,
        label: cls.kind == ReqKind.storage ? 'Attachment upload' : '${method == 'POST' ? 'New' : 'Edit'} · ${_tableLabel[cls.name] ?? cls.name}',
        summary: cls.kind == ReqKind.storage ? Uri.decodeComponent(request.url.pathSegments.last) : summarizeRow(body),
      );
    }

    // While older entries still wait, new ones join the line so the order (insert before edit) is kept.
    if (q.offline || await q.hasPendingFor(owner)) return q.enqueue(item(), raw, noInternet: q.offline);
    try {
      final r = await q.inner.send(send).timeout(const Duration(seconds: 30));
      q.markOnline();
      if (cls.kind == ReqKind.rest && r.statusCode >= 200 && r.statusCode < 300) {
        unawaited(q.noteWrite(owner, request.method.toUpperCase(), request.url.toString(), body));
      }
      return r;
    } catch (e) {
      if (!isNetworkError(e)) rethrow;
      return q.enqueue(item(), raw, noInternet: true);
    }
  }
}
