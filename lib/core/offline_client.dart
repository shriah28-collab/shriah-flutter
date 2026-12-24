part of 'offline.dart';

/// The id in a write function's answer (a row object, or a list with one row).
String? _rpcRowId(String body) => _rpcRow(body)?['id']?.toString();

Map<String, dynamic>? _rpcRow(String body) {
  try {
    final j = jsonDecode(body);
    final r = j is List ? (j.isEmpty ? null : j.first) : j;
    return r is Map && r['id'] != null ? Map<String, dynamic>.from(r) : null;
  } catch (_) {
    return null;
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
  if (item.kind != ReqKind.storage) return false; // a write function repeats safely by itself (request id)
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
        contentLength: bytes.length, headers: {'x-offline-queued': '1', if (json != null) 'content-type': 'application/json; charset=utf-8'});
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
  if (item.method == 'DELETE') {
    return out(
        200,
        single
            ? {'id': id}
            : [
                if (id != null) {'id': id}
              ]);
  }
  final row = {if (id != null) 'id': id, if (parsed is Map) ...parsed, 'updated_at': now};
  return out(200, single ? row : [row]);
}

/* ------------------------------------------------------------------ the http client */

/// Wraps the real http client for Supabase (see file comment).
class OfflineClient extends http.BaseClient {
  final OfflineQueue q;
  OfflineClient(this.q);

  final once = SendOnce();

  /// Nothing waits longer than this for an answer; then the page offers Retry.
  static Duration readTimeout = const Duration(seconds: 30);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request is http.Request && _ours(request.url) ? request.body : null;
    final key = body == null ? null : onceKey(request.method, request.url, body);
    if (key == null) return _route(request, null);
    final owned = '${tokenOwner(_header(request.headers, 'authorization'))}|$key';
    final first = once.running(owned);
    final r = await (first ?? once.run(owned, () async => http.Response.fromStream(await _route(request, owned))));
    return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode,
        contentLength: r.bodyBytes.length, headers: r.headers, reasonPhrase: r.reasonPhrase, request: request);
  }

  Future<http.StreamedResponse> _route(http.BaseRequest request, String? saveKey) async {
    final cls = classifyRequest(request.url, request.method, q.base);
    if (cls == null) return saveKey != null && !request.url.path.contains('/rpc/') ? _insertOnline(request as http.Request, saveKey) : _pass(request);
    if (cls.kind == ReqKind.read) return _read(request, cls);
    return _write(request, cls, saveKey);
  }

  bool _ours(Uri u) => u.host == q.base.host;

  /// The ids for a new row: the ones of the first try when the same save is sent again.
  ({String body, bool retry}) _withIds(String body, String? saveKey) {
    if (saveKey == null) return (body: addInsertIds(body) ?? body, retry: false);
    final earlier = once.idsOf(saveKey), used = <String>[];
    final out = addInsertIds(body, reuse: earlier, used: used) ?? body;
    if (used.isNotEmpty) once.keepIds(saveKey, used);
    return (body: out, retry: earlier != null);
  }

  /// The database refused a copy of a row that an earlier try of this save already wrote.
  static bool alreadySaved(int status, String body) => status == 409 && body.contains('_pkey');

  /// An insert into a table that is not kept for offline use.
  Future<http.StreamedResponse> _insertOnline(http.Request request, String saveKey) async {
    if (!onceTables.contains(request.url.pathSegments.last) || isUpsert(request.url, _header(request.headers, 'prefer'))) return _pass(request);
    final w = _withIds(request.body, saveKey);
    final send = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..body = w.body;
    final r = await _pass(send);
    if (!w.retry || r.statusCode != 409) return r;
    final res = await http.Response.fromStream(r);
    if (!alreadySaved(res.statusCode, res.body)) {
      return http.StreamedResponse(Stream.value(res.bodyBytes), res.statusCode, headers: res.headers, reasonPhrase: res.reasonPhrase);
    }
    return syntheticResponse(QueuedItem(
        ownerId: '',
        createdAt: 0,
        kind: ReqKind.rest,
        method: 'POST',
        url: request.url.toString(),
        headers: request.headers,
        body: w.body,
        label: '',
        summary: ''));
  }

  Future<http.StreamedResponse> _pass(http.BaseRequest request) async {
    try {
      if (!_ours(request.url)) return await q.inner.send(request);
      final long = request.url.path.startsWith('/functions/') || request.url.path.startsWith('/storage/');
      final r = await q.inner.send(request).timeout(long ? const Duration(seconds: 120) : readTimeout);
      q.markOnline();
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
      final res = await q.inner.send(copy).then(http.Response.fromStream).timeout(saved != null ? const Duration(seconds: 20) : readTimeout);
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
      // The last full answer is better than a newer copy of only the last days.
      if (local != null && local.partial && (saved != null || Zone.current[needAllRows] == true)) local = null;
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

  Future<http.StreamedResponse> _write(http.BaseRequest request, Classified cls, String? saveKey) async {
    final owner = tokenOwner(_header(request.headers, 'authorization'));
    if (owner == null) return _pass(request);

    String? body;
    Uint8List? raw;
    var retry = false;
    final headers = Map<String, String>.of(request.headers);
    if (request is http.Request) {
      body = request.body;
      if (cls.kind == ReqKind.rest && request.method.toUpperCase() == 'POST' && !isUpsert(request.url, _header(headers, 'prefer'))) {
        final w = _withIds(body, saveKey); // an upsert keeps its own key (on_conflict), so no new id there
        body = w.body;
        retry = w.retry;
      }
      if (cls.kind != ReqKind.storage) body = q.swapKnownIds(body);
    } else {
      final stream = request.finalize(); // multipart: this also sets content-type with the boundary
      headers.addAll(request.headers);
      raw = await stream.toBytes();
    }
    final url = q.idMap.isEmpty ? request.url : Uri.parse(q.swapKnownIds(request.url.toString()));
    final send = http.Request(request.method, url)..headers.addAll(headers);
    if (raw != null) {
      send.bodyBytes = raw;
    } else if (body != null && body.isNotEmpty) {
      send.body = body;
    }

    QueuedItem item() {
      final keep = {
        for (final e in headers.entries)
          if (const {'content-type', 'prefer', 'accept', 'accept-profile', 'content-profile', 'x-upsert', 'cache-control'}.contains(e.key.toLowerCase()))
            e.key: e.value
      };
      final method = request.method.toUpperCase();
      String? localId;
      if (cls.name == 'pc_save_product') {
        try {
          final p = jsonDecode(body ?? '{}');
          if (p is Map && p['_id'] == null) localId = newUuid();
        } catch (_) {
          // not JSON: sent as it is, nothing to show in lists
        }
      }
      return QueuedItem(
        meta: {if (localId != null) 'localId': localId},
        ownerId: owner,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        kind: cls.kind,
        method: method,
        url: url.toString(),
        headers: keep,
        body: raw == null ? body : null,
        label: switch (cls.kind) {
          ReqKind.storage => 'Attachment upload',
          ReqKind.rpc => _rpcLabel[cls.name] ?? cls.name,
          _ => '${method == 'POST' ? 'New' : (method == 'DELETE' ? 'Delete' : 'Edit')} · ${_tableLabel[cls.name] ?? cls.name}',
        },
        summary: switch (cls.kind) {
          ReqKind.storage => Uri.decodeComponent(request.url.pathSegments.last),
          ReqKind.rpc => _rpcSummary(body),
          _ => method == 'DELETE' ? '' : summarizeRow(body),
        },
      );
    }

    // While older entries still wait, new ones join the line so the order (insert before edit) is kept.
    if (q.offline || await q.hasPendingFor(owner)) return q.enqueue(item(), raw, noInternet: q.offline);
    try {
      final r = await q.inner.send(send).timeout(const Duration(seconds: 30));
      q.markOnline();
      final ok = r.statusCode >= 200 && r.statusCode < 300;
      if (retry && r.statusCode == 409) {
        final res = await http.Response.fromStream(r);
        if (alreadySaved(res.statusCode, res.body)) return syntheticResponse(item());
        return http.StreamedResponse(Stream.value(res.bodyBytes), res.statusCode, headers: res.headers, reasonPhrase: res.reasonPhrase);
      }
      if (ok && cls.kind == ReqKind.rest) {
        unawaited(q.noteWrite(owner, request.method.toUpperCase(), url.toString(), body, headers: headers));
      } else if (ok && cls.name == 'pc_save_product') {
        // Read the answer once to keep the downloaded copy current, then hand the same bytes on.
        final res = await http.Response.fromStream(r);
        unawaited(q.noteWrite(owner, 'POST', request.url.toString(), body, rpcResult: res.body));
        return http.StreamedResponse(Stream.value(res.bodyBytes), res.statusCode,
            contentLength: res.bodyBytes.length, headers: res.headers, reasonPhrase: res.reasonPhrase, request: request);
      }
      return r;
    } catch (e) {
      if (!isNetworkError(e)) rethrow;
      return q.enqueue(item(), raw, noInternet: true);
    }
  }
}
