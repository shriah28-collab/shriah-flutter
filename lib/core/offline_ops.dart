// What a saved-offline write does to the tables, so lists can show it before the server has it.
// Pure code (no phone storage, no network), used by offline.dart and tested on its own.
//
// A write becomes one or more [PendingOp]s:
//  - POST  /rest/v1/<t>            → insert (or upsert when it has on_conflict / resolution)
//  - PATCH /rest/v1/<t>?<filter>   → patch
//  - DELETE /rest/v1/<t>?<filter>  → delete
//  - POST  /rest/v1/rpc/pc_save_product → product insert / patch + price record insert / patch / delete
//    (the same steps the database function takes)

import 'dart:convert';

import 'offline_query.dart';

enum OpKind { insert, upsert, patch, delete }

class PendingOp {
  final String table;
  final OpKind kind;

  /// The row (insert / upsert) or the changed fields (patch).
  final Map<String, dynamic> row;

  /// Patch / delete of one row by id.
  final String? id;

  /// Patch / delete of every row the filter matches (when it is not a plain id).
  final Uri? filter;

  /// Upsert: the columns that decide "same row".
  final List<String> conflict;

  const PendingOp(this.table, this.kind, {this.row = const {}, this.id, this.filter, this.conflict = const ['id']});
}

/// Database functions that change data and may be saved offline and sent later. Each is safe to send again:
/// pc_save_product keeps a receipt per request id, er_request_approval updates its own pending request,
/// the other two only add a log / learning row.
const writeRpcs = {'pc_save_product', 'er_request_approval', 'er_log_delete_reason', 'pc_voice_learn'};

String? idEq(Uri u) {
  final p = u.queryParameters['id'];
  return p != null && p.startsWith('eq.') ? p.substring(3) : null;
}

/// True when the only filter is `id=eq.<x>`.
bool onlyIdFilter(Uri u) =>
    idEq(u) != null && u.queryParameters.keys.where((k) => !const {'select', 'columns', 'on_conflict'}.contains(k)).every((k) => k == 'id');

bool isUpsert(Uri u, String? prefer) => u.queryParameters.containsKey('on_conflict') || RegExp('resolution=', caseSensitive: false).hasMatch(prefer ?? '');

/// A stable uuid-shaped id made from [seed] (same seed → same id), for rows that only exist on the phone.
String virtualId(String seed) {
  var a = 0x811c9dc5, b = 0x050c5d1f, c = 0x1b873593, d = 0x2c1b3c6d;
  for (final ch in seed.codeUnits) {
    a = ((a ^ ch) * 0x01000193) & 0xffffffff;
    b = ((b ^ ch) * 0x01000193 + 0x9e3779b1) & 0xffffffff;
    c = ((c ^ ch) * 0x01000193 + a) & 0xffffffff;
    d = ((d ^ ch) * 0x01000193 + b) & 0xffffffff;
  }
  final h = [a, b, c, d].map((x) => x.toRadixString(16).padLeft(8, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-a${h.substring(17, 20)}-${h.substring(20, 32)}';
}

String? _tableOf(Uri u) => RegExp(r'^/rest/v1/([a-z0-9_]+)$').firstMatch(u.path)?.group(1);
String? _rpcOf(Uri u) => RegExp(r'^/rest/v1/rpc/([a-z0-9_]+)$').firstMatch(u.path)?.group(1);

dynamic _json(String? body) {
  try {
    return jsonDecode(body ?? 'null');
  } catch (_) {
    return null;
  }
}

/// The steps one queued write takes. [localId] is the id the phone gave a new Price Compare product
/// (the server makes its own; offline.dart swaps it in once the server answers). [seed] keeps the ids of
/// new price records stable between calls.
List<PendingOp> opsFor({
  required String method,
  required String url,
  String? body,
  String? prefer,
  required String owner,
  required int createdAt,
  String? localId,
  String seed = '',
}) {
  final u = Uri.parse(url);
  final at = DateTime.fromMillisecondsSinceEpoch(createdAt).toUtc().toIso8601String();
  final m = method.toUpperCase();
  final table = _tableOf(u);
  if (table != null) {
    final parsed = _json(body);
    switch (m) {
      case 'POST':
        final up = isUpsert(u, prefer);
        final conflict = (u.queryParameters['on_conflict'] ?? 'id').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
        return [
          for (final r in (parsed is List ? parsed : [parsed]))
            if (r is Map)
              PendingOp(table, up ? OpKind.upsert : OpKind.insert,
                  row: {
                    if (!up) ...{'created_at': at, 'updated_at': at, 'is_deleted': false},
                    ...Map<String, dynamic>.from(r)
                  },
                  conflict: conflict)
        ];
      case 'PATCH':
        if (parsed is! Map) return [];
        final fields = Map<String, dynamic>.from(parsed);
        return [onlyIdFilter(u) ? PendingOp(table, OpKind.patch, row: fields, id: idEq(u)) : PendingOp(table, OpKind.patch, row: fields, filter: u)];
      case 'DELETE':
        return [onlyIdFilter(u) ? PendingOp(table, OpKind.delete, id: idEq(u)) : PendingOp(table, OpKind.delete, filter: u)];
    }
    return [];
  }
  if (_rpcOf(u) != 'pc_save_product' || m != 'POST') return [];
  final p = _json(body);
  if (p is! Map) return [];
  final givenId = p['_id']?.toString();
  final pid = givenId ?? localId;
  if (pid == null) return [];
  final product = p['_product'] is Map ? Map<String, dynamic>.from(p['_product'] as Map) : <String, dynamic>{};
  if (product['name'] is String) product['name'] = (product['name'] as String).trim();
  final ops = <PendingOp>[
    if (givenId == null)
      PendingOp('price_compare_products', OpKind.insert,
          row: {'sale_price_unit': 'ctn', 'created_at': at, 'updated_at': at, 'user_id': owner, ...product, 'id': pid})
    else if (product.isNotEmpty)
      PendingOp('price_compare_products', OpKind.patch, row: product, id: pid),
  ];
  final changes = p['_changes'] is List ? p['_changes'] as List : const [];
  for (var k = 0; k < changes.length; k++) {
    final c = changes[k];
    if (c is! Map) continue;
    final rid = c['id']?.toString();
    if (c['action'] == 'delete') {
      if (rid != null) ops.add(PendingOp('price_compare_records', OpKind.delete, id: rid));
    } else if (rid == null) {
      ops.add(PendingOp('price_compare_records', OpKind.insert, row: {
        'id': virtualId('$seed|$k|$pid'),
        'product_id': pid,
        'user_id': owner,
        'created_at': at,
        for (final f in const ['record_date', 'supplier_name', 'purchase_price', 'price_unit', 'image_url', 'invoice_no']) f: c[f],
      }));
    } else {
      ops.add(PendingOp('price_compare_records', OpKind.patch, id: rid, row: {
        for (final f in const ['record_date', 'supplier_name', 'purchase_price', 'image_url', 'invoice_no'])
          if (c.containsKey(f)) f: c[f],
      }));
    }
  }
  return ops;
}

bool _sameKey(Map a, Map b, List<String> cols) => cols.every((c) => b.containsKey(c) && '${a[c]}' == '${b[c]}');

bool _filterHit(String table, Uri filter, Map row) {
  try {
    return LocalQuery.parse(table, filter).matches(row);
  } on UnsupportedQuery {
    return false; // cannot tell: leave the row as it is (the server decides)
  }
}

/// Applies [ops] for [table] to full rows (the downloaded copy, after the server took the write).
/// Changed rows get [offlineRowKey] when [mark] is true.
List<Map<String, dynamic>> applyOps(String table, List<Map<String, dynamic>> rows, Iterable<PendingOp> ops, {bool mark = false}) {
  final out = [...rows];
  for (final op in ops) {
    if (op.table != table) continue;
    switch (op.kind) {
      case OpKind.insert:
      case OpKind.upsert:
        final keys = op.kind == OpKind.insert ? const ['id'] : op.conflict;
        final i = out.indexWhere((r) => _sameKey(op.row, r, keys));
        if (i >= 0) {
          out[i] = {...out[i], ...op.row, if (mark) offlineRowKey: true};
        } else if (op.row['id'] != null || op.kind == OpKind.insert) {
          out.add({...op.row, if (mark) offlineRowKey: true});
        } else {
          out.add({'id': virtualId(jsonEncode(op.row)), ...op.row, if (mark) offlineRowKey: true});
        }
      case OpKind.patch:
        for (var i = 0; i < out.length; i++) {
          final hit = op.id != null ? '${out[i]['id']}' == op.id : _filterHit(table, op.filter!, out[i]);
          if (hit) out[i] = {...out[i], ...op.row, if (mark) offlineRowKey: true};
        }
      case OpKind.delete:
        out.removeWhere((r) => op.id != null ? '${r['id']}' == op.id : _filterHit(table, op.filter!, r));
    }
  }
  return out;
}

/// Puts [ops] into one list answer of the server (rows shaped by [q]'s select).
/// [full] gives the whole downloaded row for an id (to test filters on columns the answer leaves out).
/// Returns null when nothing changes.
List<Map<String, dynamic>>? mergeIntoAnswer(
  String table,
  List<Map<String, dynamic>> answer,
  List<PendingOp> ops,
  LocalQuery q, {
  Map<String, dynamic>? Function(String id)? full,
  TableRows? others,
}) {
  final mine = [
    for (final o in ops)
      if (o.table == table) o
  ];
  if (mine.isEmpty) return null;
  final news = <String, Map<String, dynamic>>{}; // rows only on the phone
  final patches = <String, Map<String, dynamic>>{};
  final filterPatches = <(Uri, Map<String, dynamic>)>[];
  final deletes = <String>{};
  final filterDeletes = <Uri>[];
  Map<String, dynamic> whole(Map<String, dynamic> r) => {...?full?.call('${r['id']}'), ...r};

  for (final op in mine) {
    switch (op.kind) {
      case OpKind.insert:
      case OpKind.upsert:
        final keys = op.kind == OpKind.insert ? const ['id'] : op.conflict;
        final local = news.entries.where((e) => _sameKey(op.row, e.value, keys)).firstOrNull;
        if (local != null) {
          local.value.addAll(op.row);
          break;
        }
        final server = op.kind == OpKind.upsert ? answer.where((r) => _sameKey(op.row, whole(r), keys)).firstOrNull : null;
        if (server != null) {
          final id = '${server['id']}';
          patches[id] = {...?patches[id], ...op.row}..remove('id');
          break;
        }
        final id = '${op.row['id'] ?? virtualId(jsonEncode(op.row))}';
        news[id] = {...op.row, 'id': op.row['id'] ?? id, offlineRowKey: true};
      case OpKind.patch:
        if (op.id != null) {
          final n = news[op.id];
          if (n != null) {
            n.addAll(op.row);
          } else {
            patches[op.id!] = {...?patches[op.id], ...op.row};
          }
        } else {
          for (final n in news.values) {
            if (_filterHit(table, op.filter!, n)) n.addAll(op.row);
          }
          filterPatches.add((op.filter!, op.row));
        }
      case OpKind.delete:
        if (op.id != null) {
          news.remove(op.id);
          deletes.add(op.id!);
        } else {
          news.removeWhere((_, n) => _filterHit(table, op.filter!, n));
          filterDeletes.add(op.filter!);
        }
    }
  }

  var changed = false;
  final out = <Map<String, dynamic>>[];
  for (final r in answer) {
    final id = '${r['id']}';
    final w = whole(r);
    if (deletes.contains(id) || filterDeletes.any((f) => _filterHit(table, f, w))) {
      changed = true;
      continue;
    }
    final edit = <String, dynamic>{...?patches[id]};
    for (final (f, fields) in filterPatches) {
      if (_filterHit(table, f, w)) edit.addAll(fields);
    }
    if (edit.isEmpty) {
      out.add(r);
      continue;
    }
    changed = true;
    if (q.failsOn(edit, edit.keys)) continue; // e.g. marked deleted while offline
    out.add({
      ...r,
      for (final e in edit.entries)
        if (r.containsKey(e.key)) e.key: e.value,
      offlineRowKey: true
    });
  }
  final added = <Map<String, dynamic>>[];
  if ((q.offset ?? 0) == 0) {
    for (final n in news.values) {
      if (q.matches(n)) added.add(q.project(n, others ?? (_) => null));
    }
  }
  if (!changed && added.isEmpty) return null;
  final combined = [...added.reversed, ...out];
  q.sort(combined);
  return combined;
}
