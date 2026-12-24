part of 'offline.dart';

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

  /// After "Download for offline" finished (e.g. keep the Price Compare photos too).
  Future<void> Function(Map<String, Snapshot> tables)? afterDownload;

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

  Future<void> setOwner(String? owner, {bool flushNow = true}) async {
    if (owner == _owner) return;
    _owner = owner;
    items = [];
    lastSync = null;
    notifyListeners();
    await refresh();
    unawaited(_loadLastSync());
    if (flushNow && pending > 0) flush();
  }

  /// When the offline copy was last downloaded (here or by the background sync), for "Updated …".
  DateTime? lastSync;

  Future<void> _loadLastSync() async {
    try {
      lastSync = await lastDownload();
      notifyListeners();
    } catch (e, st) {
      logError('offline:last-sync', e, st);
    }
  }

  /// Cross-isolate guard for sending (the open app and the background sync share the queue files).
  Future<bool> Function()? lockFlush;
  Future<void> Function()? unlockFlush;

  /// Reads the queue and the downloaded copy again from the phone (after the background sync ran).
  Future<void> reloadFromDisk() async {
    try {
      _snapSave?.cancel();
      await _saveDirty();
      _snapMem.clear();
      await refresh();
      await _loadLastSync();
    } catch (e, st) {
      logError('offline:reload', e, st);
    }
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

  /// Rows that waiting deletes (or moves to the Recycle Bin) may take out of a list answer.
  int get waitingRemovals => items.where((i) => i.pending && i.kind == ReqKind.rest && (i.method == 'DELETE' || i.method == 'PATCH')).length;

  Future<bool> hasPendingFor(String owner) async => (await store.all()).any((i) => i.ownerId == owner && i.pending);

  Future<http.StreamedResponse> enqueue(QueuedItem item, Uint8List? raw, {required bool noInternet}) async {
    try {
      final base = await baseOf(item);
      if (base != null && base.isNotEmpty) item.meta['base'] = base;
    } catch (e, st) {
      logError('offline:base', e, st);
    }
    await store.add(item, raw);
    if (noInternet) {
      lastQueuedOffline = DateTime.now();
      markOffline();
    }
    await refresh();
    if (!noInternet) Timer(const Duration(milliseconds: 300), flush);
    if (item.kind == ReqKind.rpc) return _rpcResponse(item);
    return syntheticResponse(item);
  }

  /// Ids the phone gave new products → the server's ids (for screens still holding the phone's id).
  final idMap = <String, String>{};

  /// Replaces phone-made product ids that the server has already swapped for real ones.
  String swapKnownIds(String s) {
    var out = s;
    idMap.forEach((local, real) => out = out.replaceAll(local, real));
    return out;
  }

  /// After the server made the real id for a product saved offline: later waiting entries use it too.
  Future<void> _remapId(String owner, String localId, String realId) async {
    idMap[localId] = realId;
    for (final i in await store.all()) {
      if (i.ownerId != owner) continue;
      final b = i.body, u = i.url;
      if ((b == null || !b.contains(localId)) && !u.contains(localId)) continue;
      i.body = b?.replaceAll(localId, realId);
      i.url = u.replaceAll(localId, realId);
      await store.update(i);
    }
  }

  /// The answer a write function gives while it waits on the phone.
  Future<http.StreamedResponse> _rpcResponse(QueuedItem item) async {
    http.StreamedResponse out(int status, [Object? json]) {
      final bytes = status == 204 ? Uint8List(0) : utf8.encode(jsonEncode(json));
      return http.StreamedResponse(Stream.value(bytes), status,
          contentLength: bytes.length, headers: {'x-offline-queued': '1', 'content-type': 'application/json; charset=utf-8'});
    }

    final name = Uri.parse(item.url).pathSegments.last;
    if (name == 'er_request_approval') return out(200, newUuid());
    if (name != 'pc_save_product') return out(204);
    final product = item.ops().where((o) => o.table == 'price_compare_products').firstOrNull;
    dynamic params;
    try {
      params = jsonDecode(item.body ?? '{}');
    } catch (_) {
      params = {};
    }
    final pid = '${(params is Map ? params['_id'] : null) ?? item.meta['localId']}';
    Map<String, dynamic>? saved;
    try {
      saved = (await snapsFor(item.ownerId))['price_compare_products']?.rows.where((r) => '${r['id']}' == pid).firstOrNull;
    } catch (e, st) {
      logError('offline:pc-saved', e, st);
    }
    return out(200, {...?saved, ...?product?.row, 'id': pid, offlineRowKey: true});
  }

  Future<FlushResult> flush() async {
    if (flushing) return const FlushResult(0, 0);
    flushing = true;
    notifyListeners();
    var sent = 0, failedNow = 0;
    final lock = lockFlush;
    var locked = false;
    try {
      if (lock != null) {
        locked = await lock();
        if (!locked) return const FlushResult(0, 0); // the background sync is sending right now
      }
      final token = await tokenProvider();
      final owner = tokenOwner(token);
      if (token == null || owner == null) return const FlushResult(0, 0);
      final list = (await store.all()).where((i) => i.pending && i.ownerId == owner).toList();
      for (final item in list) {
        final t = await tokenProvider();
        if (t == null || tokenOwner(t) != owner) break;
        if (idMap.isNotEmpty) {
          // a product saved offline earlier in this round got the server's id: use it here too
          final b = item.body;
          if (b != null) item.body = swapKnownIds(b);
          item.url = swapKnownIds(item.url);
        }
        final req = http.Request(item.method, Uri.parse(item.url));
        req.headers.addAll(item.headers);
        req.headers['apikey'] = apiKey;
        req.headers['Authorization'] = 'Bearer $t';
        if (item.kind == ReqKind.storage) {
          final raw = await store.raw(item.seq);
          if (raw != null) req.bodyBytes = raw;
        } else {
          if (item.kind == ReqKind.rest) req.headers['Prefer'] = _minimalPrefer(item.headers);
          req.headers['Accept'] = 'application/json';
          if (item.body != null) req.body = item.body!;
        }
        http.Response res;
        try {
          final clash = await _clash(item, t);
          if (clash != null) {
            item
              ..status = 'failed'
              ..error = clash
              ..meta['clash'] = true;
            await store.update(item);
            failedNow++;
            continue;
          }
          res = await http.Response.fromStream(await inner.send(req).timeout(const Duration(seconds: 60)));
        } catch (e) {
          if (isNetworkError(e)) markOffline();
          break; // still no connection: keep everything, try again later
        }
        markOnline();
        if ((res.statusCode >= 200 && res.statusCode < 300) || _alreadyArrived(item, res)) {
          await store.remove(item.seq);
          String? realId;
          final localId = item.meta['localId'] as String?;
          if (item.kind == ReqKind.rpc && localId != null) {
            realId = _rpcRowId(res.body);
            if (realId != null && realId != localId) await _remapId(owner, localId, realId);
          }
          await noteItem(owner, item, realId: realId, rpcResult: item.kind == ReqKind.rpc ? res.body : null);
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
      if (locked) await unlockFlush?.call();
      flushing = false;
      await refresh();
    }
    if (sent > 0 || failedNow > 0) onFlushed?.call(sent, failedNow);
    return FlushResult(sent, failedNow);
  }

  /// The row one edit is about, when it is an edit of a single row by id.
  static ({String table, String id})? _oneRow(QueuedItem i) {
    if (i.kind != ReqKind.rest || i.method != 'PATCH') return null;
    final u = Uri.parse(i.url), id = u.queryParameters['id'];
    return id == null || !id.startsWith('eq.') ? null : (table: u.pathSegments.last, id: id.substring(3));
  }

  /// What the row looked like when this edit was made: the downloaded copy plus earlier edits that still wait.
  /// Kept with the edit, so a change somebody else makes in the meantime is noticed before it is overwritten.
  Future<Map<String, dynamic>?> baseOf(QueuedItem item) async {
    final row = _oneRow(item);
    if (row == null) return null;
    final saved = (await snapsFor(item.ownerId))[row.table]?.rows.where((r) => '${r['id']}' == row.id).firstOrNull;
    if (saved == null) return null;
    final base = <String, dynamic>{...saved};
    for (final i in await store.all()) {
      if (i.ownerId != item.ownerId || !i.pending || i.kind != ReqKind.rest) continue;
      for (final o in i.ops()) {
        if (o.table != row.table || '${o.id ?? o.row['id']}' != row.id) continue;
        base.addAll(o.row);
      }
    }
    final body = jsonDecode(item.body ?? '{}');
    return body is Map
        ? {
            for (final k in body.keys)
              if (base.containsKey(k)) '$k': base[k]
          }
        : null;
  }

  /// Text for the user when somebody else changed the same fields (or removed the row) after this edit was made.
  Future<String?> _clash(QueuedItem item, String token) async {
    final row = _oneRow(item), base = item.meta['base'];
    if (row == null || item.meta['force'] == true || base is! Map) return null;
    final u = Uri.parse(item.url);
    final res = await http.Response.fromStream(await inner
        .send(http.Request('GET', u.replace(queryParameters: {'select': '*', 'id': 'eq.${row.id}'}))
          ..headers.addAll({'apikey': apiKey, 'Authorization': 'Bearer $token', 'Accept': 'application/json'}))
        .timeout(OfflineClient.readTimeout));
    if (res.statusCode != 200) return null; // the write itself will say what is wrong
    final l = jsonDecode(res.body);
    if (l is! List) return null;
    if (l.isEmpty) return 'This entry was removed by somebody else, so your change was not saved.';
    final now = Map<String, dynamic>.from(l.first as Map), mine = Map<String, dynamic>.from(jsonDecode(item.body!) as Map);
    if (now['is_deleted'] == true && base['is_deleted'] != true && !mine.containsKey('is_deleted')) {
      return 'This entry is in the Recycle Bin now, so your change was not saved.';
    }
    final theirs = changedOnly(Map<String, dynamic>.from(base), {
      for (final k in base.keys)
        if (now.containsKey(k)) '$k': now[k]
    });
    final both = changedOnly(theirs, {for (final k in theirs.keys) k: mine[k]});
    both.removeWhere(
        (k, _) => const {'updated_at', 'updated_by', 'edited_at', 'edited_by', 'edit_count', 'deleted_at', 'deleted_by', 'delete_reason'}.contains(k));
    if (both.isEmpty) return null;
    return [
      'Somebody else changed this after you did. Nothing was overwritten.',
      for (final k in both.keys) '${k.replaceAll('_', ' ')}: ${or(theirs[k], '—')} ← ${or(mine[k], '—')}'
    ].join('\n');
  }

  Future<void> retry(QueuedItem i) async {
    if (i.ownerId != _owner) return;
    if (i.meta.remove('clash') != null) i.meta['force'] = true; // the user has seen both values and wants his own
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
          if (res.statusCode == 404) {
            got = null; // this server does not have the table (yet): nothing to keep, not an error
            break;
          }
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
    if (tables > 0) {
      lastSync = DateTime.now();
      notifyListeners();
    }
    final hook = afterDownload, owner = _owner;
    if (hook != null && owner != null) {
      unawaited(snapsFor(owner).then(hook).catchError((Object e, StackTrace st) => logError('offline:after-download', e, st)));
    }
    return (tables: tables, rows: total, errors: errors);
  }

  /// Keeps a downloaded table up to date with a write that reached the server.
  Future<void> noteWrite(String owner, String method, String url, String? body, {int? createdAt, Map<String, String> headers = const {}, String? rpcResult}) =>
      noteItem(
          owner,
          QueuedItem(
            ownerId: owner,
            createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
            kind: Uri.parse(url).path.contains('/rpc/') ? ReqKind.rpc : ReqKind.rest,
            method: method,
            url: url,
            headers: headers,
            body: body,
            label: '',
            summary: '',
          ),
          realId: rpcResult == null ? null : _rpcRowId(rpcResult),
          rpcResult: rpcResult);

  /// Same for a queued (or just sent) [item]. [realId]: the server's id for a new Price Compare product;
  /// [rpcResult]: the function's answer (the saved product row).
  Future<void> noteItem(String owner, QueuedItem item, {String? realId, String? rpcResult}) async {
    try {
      var ops = item.ops(realId: realId);
      if (rpcResult != null) {
        final row = _rpcRow(rpcResult);
        if (row != null) ops = [...ops, PendingOp('price_compare_products', OpKind.upsert, row: row)];
      }
      if (ops.isEmpty) return;
      final snaps = await snapsFor(owner);
      for (final table in ops.map((o) => o.table).toSet()) {
        final snap = snaps[table];
        if (snap == null) continue;
        final next = applyOps(table, snap.rows, ops);
        snap.rows
          ..clear()
          ..addAll(next);
        _snapDirty.add('$owner|$table');
      }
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
    var partial = false;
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
      partial = !inWindow && !foundById;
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
          partial: false,
        );
      }
      return (status: 200, headers: h, body: utf8.encode(jsonEncode(res.rows.single)), savedAt: s.savedAt, partial: false);
    }
    return (status: 200, headers: h, body: utf8.encode(jsonEncode(res.rows)), savedAt: s.savedAt, partial: partial);
  }

  /// Puts entries that still wait to be sent into a list answer (new rows, and edits on existing rows).
  /// Returns null when nothing changes.
  Future<({int status, Uint8List body})?> mergePending(String owner, String table, Uri url, Map<String, String> headers, int status, Uint8List body) async {
    final src = owner == _owner ? items : await store.all();
    final ops = [
      for (final i in src)
        if (i.ownerId == owner && i.pending && (i.kind == ReqKind.rest || i.kind == ReqKind.rpc))
          for (final o in i.ops())
            if (o.table == table) o
    ];
    if (ops.isEmpty) return null;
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
    final snaps = await snapsFor(owner);
    final byId = <String, Map<String, dynamic>>{for (final r in snaps[table]?.rows ?? const <Map<String, dynamic>>[]) '${r['id']}': r};
    final combined = mergeIntoAnswer(table, list, ops, q, full: (id) => byId[id], others: (t) => snaps[t]?.rows);
    if (combined == null) return null;
    if (single) {
      if (combined.length != 1) return null;
      return (status: 200, body: utf8.encode(jsonEncode(combined.single)));
    }
    return (status: 200, body: utf8.encode(jsonEncode(combined)));
  }
}
