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

import 'format.dart';
import 'log.dart';
import 'offline_ops.dart';
import 'offline_query.dart';
import 'once.dart';

part 'offline_file_read_cache.dart';
part 'offline_queue.dart';
part 'offline_client.dart';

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
  // Shop, Wallet and Price Compare work fully offline (deliveries, wallet categories, the Price Compare
  // side tables: invoice names, rules, voice names, tags, import drafts and history).
  'shop_deliveries',
  'employee_expense_categories',
  'price_compare_name_aliases',
  'price_compare_match_rules',
  'price_compare_voice_aliases',
  'price_compare_ai_tags',
  'price_compare_import_drafts',
  'price_compare_imports',
  'price_compare_invoice_rules',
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
  // Totals: offline the last answer from the server is shown, never a sum of the few rows on the phone.
  'get_company_opening',
  'wholesale_totals',
  'wholesale_profit_days',
  'shop_entry_sums',
  'employee_entry_sums',
  'customer_balances',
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
  'shop_deliveries': 'Delivery',
  'employee_expense_categories': 'Wallet category',
  'price_compare_name_aliases': 'Invoice name',
  'price_compare_match_rules': 'Matching rule',
  'price_compare_voice_aliases': 'Voice name',
  'price_compare_ai_tags': 'Search tag',
  'price_compare_import_drafts': 'Import draft',
  'price_compare_imports': 'Invoice import',
  'price_compare_invoice_rules': 'Invoice rule',
  'daily_closings': 'Daily closing',
  'company_transactions': 'Company transaction',
  'company_opening_balances': 'Company opening balance',
  'vault_documents': 'Vault document',
  'vault_categories': 'Vault category',
  'vault_actions': 'Vault action',
  'vault_transactions': 'Vault transaction',
};

const _rpcLabel = {
  'pc_save_product': 'Price Compare product',
  'er_request_approval': 'Approval request',
  'er_log_delete_reason': 'Delete reason',
  'pc_voice_learn': 'Voice name',
};

String _rpcSummary(String? body) {
  try {
    final p = jsonDecode(body ?? '{}');
    if (p is! Map) return '';
    final name = p['_product'] is Map ? (p['_product'] as Map)['name'] : null;
    final n = p['_changes'] is List ? (p['_changes'] as List).length : 0;
    return [if (name != null && '$name'.isNotEmpty) '$name', if (n > 0) '$n price(s)', if (p['_reason'] != null) '${p['_reason']}'].join(' · ');
  } catch (_) {
    return '';
  }
}

const _maxCachedBody = 1500000;
const _maxCacheTotal = 20000000;

/* ------------------------------------------------------------------ pure helpers */

enum ReqKind { rest, storage, read, rpc }

class Classified {
  final ReqKind kind;
  final String name;
  const Classified(this.kind, this.name);
}

Classified? classifyRequest(Uri u, String method, Uri base) {
  if (u.scheme != base.scheme || u.host != base.host || u.port != base.port) return null;
  final m = method.toUpperCase();
  final rpc = RegExp(r'^/rest/v1/rpc/([a-z0-9_]+)$').firstMatch(u.path);
  if (rpc != null) {
    if (m != 'POST') return null;
    if (cachedRpcs.contains(rpc.group(1))) return Classified(ReqKind.read, rpc.group(1)!);
    if (writeRpcs.contains(rpc.group(1))) return Classified(ReqKind.rpc, rpc.group(1)!);
    return null;
  }
  final rest = RegExp(r'^/rest/v1/([a-z0-9_]+)$').firstMatch(u.path);
  if (rest != null) {
    final t = rest.group(1)!;
    if (m == 'GET') return Classified(ReqKind.read, t);
    if ((m == 'POST' || m == 'PATCH' || m == 'DELETE') && offlineTables.contains(t)) return Classified(ReqKind.rest, t);
    return null;
  }
  final st = RegExp(r'^/storage/v1/object/([a-z0-9_-]+)/.+').firstMatch(u.path);
  if (st != null && offlineBuckets.contains(st.group(1)) && (m == 'POST' || m == 'PUT')) return Classified(ReqKind.storage, st.group(1)!);
  return null;
}

bool isNetworkError(Object e) => e is SocketException || e is http.ClientException || e is HandshakeException || e is TimeoutException || e is HttpException;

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
/// [reuse]: the ids of an earlier try of the same save; [used] receives the ids that were given.
String? addInsertIds(String body, {List<String>? reuse, List<String>? used}) {
  try {
    final parsed = jsonDecode(body);
    final list = parsed is List ? parsed : [parsed];
    if (!list.every((r) => r is Map)) return null;
    var i = 0;
    String next() {
      final id = reuse != null && i < reuse.length ? reuse[i] : newUuid();
      i++;
      used?.add(id);
      return id;
    }

    final withIds = [
      for (final r in list) (r as Map)['id'] == null ? {...r, 'id': next()} : r
    ];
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
  final String method, label, summary;
  String url;
  final Map<String, String> headers;
  String? body;

  /// localId: the id the phone gave a new Price Compare product (swapped for the server's id once sent).
  final Map<String, dynamic> meta;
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
    Map<String, dynamic>? meta,
  }) : meta = meta ?? {};

  bool get pending => status == 'pending';

  /// What this write does to the tables (for lists and the downloaded copy).
  List<PendingOp> ops({String? realId}) => kind == ReqKind.rest || kind == ReqKind.rpc
      ? opsFor(
          method: method,
          url: url,
          body: body,
          prefer: _header(headers, 'prefer'),
          owner: ownerId,
          createdAt: createdAt,
          localId: realId ?? meta['localId'] as String?,
          seed: '$ownerId|$createdAt|$seq',
        )
      : const [];

  Map<String, dynamic> toJson() => {
        'seq': seq,
        'ownerId': ownerId,
        'createdAt': createdAt,
        'kind': kind.name,
        'method': method,
        'url': url,
        'headers': headers,
        'body': body,
        'label': label,
        'summary': summary,
        'status': status,
        'error': error,
        'attempts': attempts,
        if (meta.isNotEmpty) 'meta': meta,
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
        meta: j['meta'] is Map ? Map<String, dynamic>.from(j['meta'] as Map) : null,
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
