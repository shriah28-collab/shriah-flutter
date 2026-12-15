// Port of the web app's offline entry (src/lib/offline-queue.ts + offline-cache.ts).
//
// Every Supabase request goes through [OfflineClient]:
//  - Writes (insert / edit) to [offlineTables] and uploads to [offlineBuckets] are saved on the phone
//    when there is no internet and answered with a normal-looking success, so every form keeps working.
//    They are sent to the server in the original order when the internet returns.
//  - Reads (lists, look-ups and a few read-only functions) keep a copy on the phone. When the phone is
//    offline the last copy is returned, so pages and pick lists still open.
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
  }) async {
    this.inner = inner;
    base = Uri.parse(supabaseUrl);
    this.apiKey = apiKey;
    if (store == null || cache == null) {
      final root = await getApplicationSupportDirectory();
      this.store = store ?? FileQueueStore(Directory('${root.path}/offline/queue'));
      this.cache = cache ?? FileReadCache(Directory('${root.path}/offline/cache'));
    } else {
      this.store = store;
      this.cache = cache;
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

  Future<void> clearCache() => cache.clear();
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
    if (cls.kind == ReqKind.read) return _read(request);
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

  Future<http.StreamedResponse> _read(http.BaseRequest request) async {
    final owner = tokenOwner(_header(request.headers, 'authorization'));
    if (owner == null) return _pass(request);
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
      return http.StreamedResponse(Stream.value(res.bodyBytes), res.statusCode,
          contentLength: res.bodyBytes.length, headers: res.headers, reasonPhrase: res.reasonPhrase, request: request);
    } catch (e) {
      if (!isNetworkError(e)) rethrow;
      q.markOffline();
      if (saved == null) rethrow;
      q.markUsedSavedCopy();
      return http.StreamedResponse(Stream.value(saved.body), saved.status,
          contentLength: saved.body.length, headers: {...saved.headers, 'x-offline-cache': '1'}, request: request);
    }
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
      return r;
    } catch (e) {
      if (!isNetworkError(e)) rethrow;
      return q.enqueue(item(), raw, noInternet: true);
    }
  }
}
