import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shriah_erp/core/offline.dart';
import 'package:shriah_erp/core/offline_query.dart';

const base = 'https://abc.supabase.co';

String jwt(String sub) {
  String part(Map m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': sub})}.sig';
}

/// Fake server: `online` switches the network on/off; every request that reached it is recorded.
class FakeServer {
  bool online = true;
  final seen = <http.Request>[];
  http.Response Function(http.Request r) answer = (r) => http.Response('[{"id":"x"}]', 200, headers: {'content-type': 'application/json'});
  late final client = MockClient((r) async {
    if (!online) throw const SocketException('Failed host lookup');
    seen.add(r);
    return answer(r);
  });
}

Future<(OfflineQueue, OfflineClient, FakeServer)> setup({String user = 'u1'}) async {
  final server = FakeServer();
  final q = OfflineQueue.forTest();
  await q.init(inner: server.client, supabaseUrl: base, apiKey: 'pk', store: MemoryQueueStore(), cache: MemoryReadCache(), snapshots: MemorySnapshotStore());
  q.tokenProvider = () async => jwt(user);
  await q.setOwner(user);
  return (q, OfflineClient(q), server);
}

http.Request insert(String table, Object body, {String user = 'u1', bool single = true}) => http.Request('POST', Uri.parse('$base/rest/v1/$table'))
  ..headers.addAll({
    'Authorization': 'Bearer ${jwt(user)}',
    'Content-Type': 'application/json',
    'Prefer': 'return=representation',
    if (single) 'Accept': 'application/vnd.pgrst.object+json',
  })
  ..body = jsonEncode(body);

void main() {
  test('only the agreed writes and reads are handled offline', () {
    final b = Uri.parse(base);
    Classified? c(String path, String m) => classifyRequest(Uri.parse('$base$path'), m, b);
    expect(c('/rest/v1/shop_entries', 'POST')?.kind, ReqKind.rest);
    expect(c('/rest/v1/shop_entries?id=eq.1', 'PATCH')?.kind, ReqKind.rest);
    expect(c('/rest/v1/shop_entries?id=eq.1', 'DELETE')?.kind, ReqKind.rest);
    expect(c('/rest/v1/profiles?id=eq.1', 'DELETE'), isNull);
    expect(c('/rest/v1/rpc/pc_save_product', 'POST')?.kind, ReqKind.rpc);
    expect(c('/rest/v1/profiles', 'POST'), isNull);
    expect(c('/rest/v1/profiles?select=*', 'GET')?.kind, ReqKind.read);
    expect(c('/rest/v1/rpc/my_access_basics', 'POST')?.kind, ReqKind.read);
    expect(c('/rest/v1/rpc/payroll_generate', 'POST'), isNull);
    expect(c('/storage/v1/object/attachments/u1/shop/1.jpg', 'POST')?.kind, ReqKind.storage);
    expect(c('/storage/v1/object/sign/attachments/u1/a.jpg', 'POST'), isNull);
    expect(classifyRequest(Uri.parse('https://other.co/rest/v1/shop_entries'), 'POST', b), isNull);
  });

  test('token owner and insert ids', () {
    expect(tokenOwner('Bearer ${jwt('abc')}'), 'abc');
    expect(tokenOwner('sb_publishable_xyz'), isNull);
    final one = jsonDecode(addInsertIds('{"a":1}')!) as Map;
    expect(one['id'], isA<String>());
    final kept = jsonDecode(addInsertIds('[{"id":"k"},{"a":2}]')!) as List;
    expect(kept[0]['id'], 'k');
    expect(kept[1]['id'], isNotNull);
    expect(addInsertIds('5'), isNull);
  });

  test('online insert goes straight through with a phone-made id', () async {
    final (q, client, server) = await setup();
    final res = await client.send(insert('shop_entries', {'txn_date': '2026-12-15', 'cash_sale': 100}));
    expect(res.statusCode, 200);
    expect(server.seen, hasLength(1));
    expect((jsonDecode(server.seen.single.body) as Map)['id'], isNotNull);
    expect(q.pending, 0);
  });

  test('no internet: entry is kept, form gets its row back, sent later in order', () async {
    final (q, client, server) = await setup();
    server.online = false;
    final res = await http.Response.fromStream(await client.send(insert('shop_entries', {'txn_date': '2026-12-15', 'cash_sale': 100})));
    expect(res.statusCode, 201);
    expect(res.headers['x-offline-queued'], '1');
    final row = jsonDecode(res.body) as Map;
    expect(row['cash_sale'], 100);
    expect(row['id'], isNotNull);
    expect(q.offline, isTrue);
    expect(q.justSavedOffline, isTrue);

    final edit = http.Request('PATCH', Uri.parse('$base/rest/v1/shop_entries?id=eq.${row['id']}'))
      ..headers.addAll({'Authorization': 'Bearer ${jwt('u1')}', 'Content-Type': 'application/json'})
      ..body = jsonEncode({'cash_sale': 150});
    expect((await client.send(edit)).statusCode, 204);
    expect(q.pending, 2);
    expect(q.items.first.summary, contains('SAR 100'));

    server.online = true;
    server.answer = (r) => http.Response('', 201);
    final r = await q.flush();
    expect(r.sent, 2);
    expect(q.pending, 0);
    expect(q.offline, isFalse);
    expect(server.seen.map((s) => s.method), ['POST', 'PATCH']);
    expect((jsonDecode(server.seen.first.body) as Map)['id'], row['id']);
    expect(server.seen.first.headers['Prefer'], 'return=minimal');
    expect(server.seen.first.headers['apikey'], 'pk');
  });

  test('duplicate id on resend counts as sent; a real rejection is kept with its message', () async {
    final (q, client, server) = await setup();
    server.online = false;
    await client.send(insert('shop_entries', {'cash_sale': 1}));
    await client.send(insert('wholesale_expenses', {'amount': 2}));
    server.online = true;
    server.answer = (r) => r.url.path.endsWith('shop_entries')
        ? http.Response('{"code":"23505","message":"duplicate key value violates unique constraint \\"shop_entries_pkey\\""}', 409)
        : http.Response('{"message":"This month is closed"}', 400);
    final r = await q.flush();
    expect(r.sent, 1);
    expect(r.failed, 1);
    expect(q.failed, 1);
    expect(q.items.single.error, 'This month is closed');
    await q.discard(q.items.single);
    expect(q.items, isEmpty);
  });

  test('server hiccup keeps the entry waiting', () async {
    final (q, client, server) = await setup();
    server.online = false;
    await client.send(insert('pos_payments', {'amount': 5}));
    server.online = true;
    server.answer = (r) => http.Response('oops', 503);
    final r = await q.flush();
    expect(r.sent, 0);
    expect(q.pending, 1);
    expect(q.items.single.attempts, 1);
  });

  test('entries are only sent with the account that saved them', () async {
    final (q, client, server) = await setup();
    server.online = false;
    await client.send(insert('shop_entries', {'cash_sale': 1}));
    server.online = true;
    q.tokenProvider = () async => jwt('someone-else');
    final r = await q.flush();
    expect(r.sent, 0);
    expect(server.seen, isEmpty);
  });

  test('reads keep a copy that is used when offline', () async {
    final (q, client, server) = await setup();
    http.Request get() => http.Request('GET', Uri.parse('$base/rest/v1/shops?select=*'))..headers['Authorization'] = 'Bearer ${jwt('u1')}';
    server.answer = (r) => http.Response('[{"id":"s1"}]', 200);
    expect((await http.Response.fromStream(await client.send(get()))).body, '[{"id":"s1"}]');
    await Future<void>.delayed(Duration.zero);
    server.online = false;
    final res = await client.send(get());
    expect(res.headers['x-offline-cache'], '1');
    expect(await res.stream.bytesToString(), '[{"id":"s1"}]');
    expect(q.usedSavedCopy, isTrue);

    final other = http.Request('GET', Uri.parse('$base/rest/v1/products?select=*'))..headers['Authorization'] = 'Bearer ${jwt('u1')}';
    await expectLater(client.send(other), throwsA(isA<SocketException>()));
  });

  test('attachment upload is kept and replayed byte for byte', () async {
    final (q, client, server) = await setup();
    server.online = false;
    final up = http.MultipartRequest('POST', Uri.parse('$base/storage/v1/object/attachments/u1/shop/1.jpg'))
      ..headers['Authorization'] = 'Bearer ${jwt('u1')}'
      ..files.add(http.MultipartFile.fromBytes('', [1, 2, 3], filename: '1.jpg'));
    final res = await http.Response.fromStream(await client.send(up));
    expect(res.statusCode, 200);
    expect((jsonDecode(res.body) as Map)['Key'], 'attachments/u1/shop/1.jpg');
    expect(q.items.single.kind, ReqKind.storage);

    server.online = true;
    server.answer = (r) => http.Response('{"Key":"attachments/u1/shop/1.jpg"}', 200);
    expect((await q.flush()).sent, 1);
    expect(server.seen.single.headers['content-type'], startsWith('multipart/form-data; boundary='));
    expect(server.seen.single.bodyBytes.length, greaterThan(3));
  });

  http.Request get(String pathAndQuery, {bool single = false}) => http.Request('GET', Uri.parse('$base/rest/v1/$pathAndQuery'))
    ..headers['Authorization'] = 'Bearer ${jwt('u1')}'
    ..headers.addAll({if (single) 'Accept': 'application/vnd.pgrst.object+json'});

  Future<List> listOf(OfflineClient c, String pq) async => jsonDecode(await (await c.send(get(pq))).stream.bytesToString()) as List;

  test('entries waiting to be sent show up in the lists, only where they belong', () async {
    final (q, client, server) = await setup();
    server.online = false;
    await client.send(insert('shop_entries', {'shop_id': 'A', 'txn_date': '2026-12-15', 'entry_type': 'sale', 'cash_sale': 70}));
    await client.send(insert('shop_entries', {'shop_id': 'B', 'txn_date': '2026-12-15', 'entry_type': 'sale', 'cash_sale': 5}));
    server.online = true;
    server.answer = (r) => http.Response(
        jsonEncode([
          {'id': 'old', 'shop_id': 'A', 'txn_date': '2026-12-14', 'cash_sale': 10}
        ]),
        200);
    final l = await listOf(client, 'shop_entries?select=id,shop_id,txn_date,cash_sale&shop_id=eq.A&is_deleted=eq.false&order=txn_date.desc');
    expect(l, hasLength(2));
    expect(l.first['cash_sale'], 70);
    expect(isOfflinePending(l.first as Map), isTrue);
    expect(isOfflinePending(l.last as Map), isFalse);
    expect((l.first as Map).containsKey('entry_type'), isFalse); // only the asked columns
    final page2 = await listOf(client, 'shop_entries?select=*&shop_id=eq.A&offset=1000&limit=1000');
    expect(page2.where((r) => isOfflinePending(r as Map)), isEmpty);
  });

  test('an offline edit shows on the existing row; an offline delete hides it', () async {
    final (q, client, server) = await setup();
    server.online = false;
    final edit = http.Request('PATCH', Uri.parse('$base/rest/v1/pos_customers?id=eq.c1'))
      ..headers.addAll({'Authorization': 'Bearer ${jwt('u1')}', 'Content-Type': 'application/json'})
      ..body = jsonEncode({'name': 'New name'});
    await client.send(edit);
    final del = http.Request('PATCH', Uri.parse('$base/rest/v1/pos_customers?id=eq.c2'))
      ..headers.addAll({'Authorization': 'Bearer ${jwt('u1')}', 'Content-Type': 'application/json'})
      ..body = jsonEncode({'is_deleted': true});
    await client.send(del);
    server.online = true;
    server.answer = (r) => http.Response(
        jsonEncode([
          {'id': 'c1', 'name': 'Old'},
          {'id': 'c2', 'name': 'Gone'},
          {'id': 'c3', 'name': 'Other'}
        ]),
        200);
    final l = await listOf(client, 'pos_customers?select=id,name&is_deleted=eq.false&order=name.asc');
    expect(l.map((r) => r['id']), ['c1', 'c3']);
    expect(l.first['name'], 'New name');
    expect(isOfflinePending(l.first as Map), isTrue);
  });

  test('download for offline: lists answer from the phone, but never from part of the data', () async {
    final (q, client, server) = await setup();
    String daysAgo(int n) => DateTime.now().subtract(Duration(days: n)).toIso8601String().substring(0, 10);
    server.answer = (r) {
      final t = r.url.pathSegments.last;
      if (t == 'shops') {
        return http.Response(
            jsonEncode([
              {'id': 'A', 'name': 'Shop A'},
              {'id': 'B', 'name': 'Shop B'}
            ]),
            200);
      }
      if (t == 'shop_entries') {
        expect(r.url.queryParameters.keys, contains('txn_date'));
        return http.Response(
            jsonEncode([
              {'id': 'e1', 'shop_id': 'A', 'txn_date': daysAgo(5), 'cash_sale': 5, 'is_deleted': false},
              {'id': 'e2', 'shop_id': 'B', 'txn_date': daysAgo(4), 'cash_sale': 6, 'is_deleted': false},
            ]),
            200);
      }
      if (t == 'profiles') return http.Response('{"message":"permission denied"}', 403);
      return http.Response('[]', 200);
    };
    final r = await q.download();
    expect(r.errors.single, startsWith('profiles'));
    expect(r.rows, 4);
    expect(await q.lastDownload(), isNotNull);

    server.online = false;
    final shops = await listOf(client, 'shops?select=id,name&order=name.desc');
    expect(shops.map((s) => s['name']), ['Shop B', 'Shop A']);
    final since = daysAgo(30);
    final e = await listOf(client, 'shop_entries?select=id,cash_sale,shops(name)&shop_id=eq.A&txn_date=gte.$since&is_deleted=eq.false');
    expect(e.single['cash_sale'], 5);
    expect(e.single['shops'], {'name': 'Shop A'});
    // unbounded list reads answer with the kept 90-day copy instead of failing
    final all90 = await listOf(client, 'shop_entries?select=cash_sale&is_deleted=eq.false');
    expect(all90, hasLength(2));
    // but a filter that asks for dates older than the window is still refused
    await expectLater(client.send(get('shop_entries?select=cash_sale&txn_date=lt.2000-01-01')), throwsA(isA<SocketException>()));
    // one row by id is fine
    final one = jsonDecode(await (await client.send(get('shop_entries?select=*&id=eq.e2', single: true))).stream.bytesToString()) as Map;
    expect(one['cash_sale'], 6);
    // an entry saved offline lands in the downloaded list too
    await client.send(insert('shop_entries', {'shop_id': 'A', 'txn_date': since, 'entry_type': 'sale', 'cash_sale': 9}));
    final e2 = await listOf(client, 'shop_entries?select=id,cash_sale&shop_id=eq.A&txn_date=gte.$since&order=cash_sale.desc');
    expect(e2.map((x) => x['cash_sale']), [9, 5]);
    // after it is sent, the downloaded copy keeps it
    server.online = true;
    server.answer = (r) => http.Response('', 201);
    expect((await q.flush()).sent, 1);
    final snap = (await q.snapsFor('u1'))['shop_entries']!;
    expect(snap.rows.where((x) => x['cash_sale'] == 9), hasLength(1));
  });

  /// A phone that downloaded customer c1, went offline and changed the phone number.
  Future<(OfflineQueue, OfflineClient, FakeServer)> editedOffline() async {
    final (q, client, server) = await setup();
    server.answer = (r) => http.Response(
        r.url.pathSegments.last == 'pos_customers'
            ? jsonEncode([
                {'id': 'c1', 'name': 'Ali', 'phone': '1', 'credit_limit': 5}
              ])
            : '[]',
        200);
    await q.download();
    server.online = false;
    await client.send(http.Request('PATCH', Uri.parse('$base/rest/v1/pos_customers?id=eq.c1'))
      ..headers['Authorization'] = 'Bearer ${jwt('u1')}'
      ..body = jsonEncode({'name': 'Ali', 'phone': '2'}));
    server
      ..online = true
      ..seen.clear();
    return (q, client, server);
  }

  http.Response Function(http.Request) nowOnServer(List<Map<String, dynamic>> l) =>
      (r) => http.Response(r.method == 'GET' ? jsonEncode(l) : '[{"id":"c1"}]', 200);

  test('DAT-05: an offline edit never overwrites what somebody else changed meanwhile', () async {
    final (q, _, server) = await editedOffline();
    server.answer = nowOnServer([
      {'id': 'c1', 'name': 'Ali', 'phone': '3', 'credit_limit': 5}
    ]);
    expect((await q.flush()).failed, 1);
    expect(server.seen.map((r) => r.method), ['GET']);
    expect(q.items.single.error, contains('phone: 3 ← 2'));
    // the user saw both values and keeps his own
    await q.retry(q.items.single);
    expect(server.seen.map((r) => r.method), ['GET', 'PATCH']);
    expect(q.items, isEmpty);
  });

  test('DAT-05: another field changed by somebody else is no conflict', () async {
    final (q, _, server) = await editedOffline();
    server.answer = nowOnServer([
      {'id': 'c1', 'name': 'Ali', 'phone': '1', 'credit_limit': 99}
    ]);
    expect((await q.flush()).sent, 1);
  });

  test('DAT-05: an edit of a row that is gone is not lost silently', () async {
    final (q, _, server) = await editedOffline();
    server.answer = nowOnServer([]);
    expect((await q.flush()).failed, 1);
    expect(q.items.single.error, contains('removed'));
  });

  test('MON-11: a total is never made from the last 90 days', () async {
    final (q, client, server) = await setup();
    final day = DateTime.now().toIso8601String().substring(0, 10);
    server.answer = (r) => http.Response(
        r.url.pathSegments.last == 'shop_entries'
            ? jsonEncode([
                {'id': 'e1', 'txn_date': day, 'cash_sale': 5}
              ])
            : '[]',
        200);
    await q.download();
    Future<List<dynamic>> sum() => runZoned(() => listOf(client, 'shop_entries?select=cash_sale'), zoneValues: {needAllRows: true});
    server.online = false;
    await expectLater(sum(), throwsA(isA<SocketException>()));
    expect(await listOf(client, 'shop_entries?select=cash_sale'), hasLength(1)); // a list may show the kept days
    // once the whole list was read online, that answer is used, although the 90-day copy is newer
    server
      ..online = true
      ..answer = (r) => http.Response(
          jsonEncode([
            {'cash_sale': 5},
            {'cash_sale': 7}
          ]),
          200);
    await sum();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    server.answer = (r) => http.Response(
        r.url.pathSegments.last == 'shop_entries'
            ? jsonEncode([
                {'id': 'e1', 'txn_date': day, 'cash_sale': 5}
              ])
            : '[]',
        200);
    await q.download();
    server.online = false;
    expect(await sum(), hasLength(2));
  });

  test('FUN-05: a server that does not answer gives an error, not an endless wait', () async {
    final q = OfflineQueue.forTest();
    await q.init(
        inner: MockClient((_) => Completer<http.Response>().future),
        supabaseUrl: base,
        apiKey: 'pk',
        store: MemoryQueueStore(),
        cache: MemoryReadCache(),
        snapshots: MemorySnapshotStore());
    await q.setOwner('u1', flushNow: false);
    final before = OfflineClient.readTimeout;
    OfflineClient.readTimeout = const Duration(milliseconds: 20);
    addTearDown(() => OfflineClient.readTimeout = before);
    await expectLater(OfflineClient(q).send(get('shops?select=id')), throwsA(isA<TimeoutException>()));
    await expectLater(OfflineClient(q).send(http.Request('POST', Uri.parse('$base/rest/v1/rpc/some_other_function'))), throwsA(isA<TimeoutException>()));
  });

  test('fresh install: offline reads fail until the first sync, then work offline', () async {
    final (q, client, server) = await setup();
    // A brand-new phone, no internet: nothing was downloaded yet, so list queries have no answer.
    server.online = false;
    await expectLater(client.send(get('shops?select=id,name&order=name.asc')), throwsA(isA<SocketException>()));
    expect(await q.lastDownload(), isNull);

    // First open with internet: the app's auto-sync keeps the tables on the phone.
    server.online = true;
    server.answer = (r) {
      final t = r.url.pathSegments.last;
      if (t == 'shops') {
        return http.Response(
            jsonEncode([
              {'id': 'A', 'name': 'Shop A'},
              {'id': 'B', 'name': 'Shop B'}
            ]),
            200);
      }
      if (t == 'shop_entries') return http.Response(jsonEncode([]), 200);
      if (t == 'profiles') return http.Response('[]', 200);
      if (t == 'daily_closings') {
        return http.Response(
            jsonEncode([
              {'id': 'c1', 'closing_date': '2026-12-10', 'counted_cash': 100}
            ]),
            200);
      }
      return http.Response('[]', 200);
    };
    await q.download();

    // Days later, still no internet: the pages that need these lists open from the phone copy.
    server.online = false;
    final shops = await listOf(client, 'shops?select=id,name&order=name.asc');
    expect(shops.map((s) => s['name']), ['Shop A', 'Shop B']);
    final closings = await listOf(client, 'daily_closings?select=id,closing_date&order=closing_date.desc');
    expect(closings.map((c) => c['id']), ['c1']);
    // An entry saved while offline shows up and later reaches the server in order.
    await client.send(insert('shop_entries', {'shop_id': 'A', 'txn_date': '2026-12-15', 'entry_type': 'sale', 'cash_sale': 40}));
    expect(q.pending, 1);
    server.online = true;
    server.answer = (r) => http.Response('', 201);
    expect((await q.flush()).sent, 1);
    expect(server.seen.last.url.path, '/rest/v1/shop_entries');
  });

  http.Request req(String method, String pq, [Object? body, Map<String, String> extra = const {}]) => http.Request(method, Uri.parse('$base/rest/v1/$pq'))
    ..headers.addAll({'Authorization': 'Bearer ${jwt('u1')}', 'Content-Type': 'application/json', ...extra})
    ..body = body == null ? '' : jsonEncode(body);

  test('offline delete: hidden from the lists at once, sent later, gone from the phone copy', () async {
    final (q, client, server) = await setup();
    server.answer = (r) => r.url.pathSegments.last == 'employee_expenses'
        ? http.Response(
            jsonEncode([
              {'id': 'x1', 'employee_id': 'E', 'amount': 5, 'is_deleted': false},
              {'id': 'x2', 'employee_id': 'E', 'amount': 7, 'is_deleted': false}
            ]),
            200)
        : http.Response('[]', 200);
    await q.download();
    server.online = false;
    expect((await client.send(req('DELETE', 'employee_expenses?id=eq.x1'))).statusCode, 204);
    expect(q.pending, 1);
    expect(q.items.single.label, 'Delete · Employee expense');
    final l = await listOf(client, 'employee_expenses?select=id,amount&employee_id=eq.E&is_deleted=eq.false&order=txn_date.desc');
    expect(l.map((r) => r['id']), ['x2']);
    server.online = true;
    server.answer = (r) => http.Response('', 204);
    expect((await q.flush()).sent, 1);
    expect(server.seen.last.method, 'DELETE');
    expect((await q.snapsFor('u1'))['employee_expenses']!.rows.map((r) => r['id']), ['x2']);
  });

  test('an upsert keeps its own key: no phone-made id is added', () async {
    final (q, client, server) = await setup();
    server.online = false;
    await client.send(req('POST', 'price_compare_name_aliases?on_conflict=company_id,invoice_name',
        {'company_id': 'C', 'invoice_name': 'RICE 5KG', 'product_id': 'P'}, {'Prefer': 'resolution=merge-duplicates'}));
    server.online = true;
    server.answer = (r) => http.Response('', 201);
    await q.flush();
    final sent = jsonDecode(server.seen.last.body) as Map;
    expect(sent.containsKey('id'), isFalse);
    expect(server.seen.last.headers['Prefer'], contains('resolution=merge-duplicates'));
  });

  test('Price Compare offline: a new product with prices shows in the lists, then gets the server id for later edits', () async {
    final (q, client, server) = await setup();
    server.answer = (r) => http.Response('[]', 200);
    await q.download();
    server.online = false;
    final save = req('POST', 'rpc/pc_save_product', {
      '_request': 'r1',
      '_id': null,
      '_product': {'name': ' Rice 5kg ', 'sale_price': 20},
      '_changes': [
        {'supplier_name': 'Al Noor', 'purchase_price': 15, 'price_unit': 'ctn', 'record_date': '2026-12-20'}
      ],
    });
    final res = await http.Response.fromStream(await client.send(save));
    expect(res.statusCode, 200);
    final row = jsonDecode(res.body) as Map;
    final localId = row['id'] as String;
    expect(row['name'], 'Rice 5kg');
    expect(isOfflinePending(row), isTrue);
    expect(q.items.single.label, 'Price Compare product');

    final products = await listOf(client, 'price_compare_products?select=id,name,sale_price&order=name.asc');
    expect(products.single['id'], localId);
    final records = await listOf(client, 'price_compare_records?select=*&product_id=eq.$localId&order=record_date.desc');
    expect(records.single['supplier_name'], 'Al Noor');
    expect(isOfflinePending(records.single as Map), isTrue);

    // a second offline edit of the same new product (it still has the phone's id)
    await client.send(req('POST', 'rpc/pc_save_product', {
      '_request': 'r2',
      '_id': localId,
      '_product': {'sale_price': 22},
      '_changes': []
    }));
    final p2 = await listOf(client, 'price_compare_products?select=id,sale_price');
    expect(p2.single['sale_price'], 22);

    server.online = true;
    server.answer = (r) {
      final p = jsonDecode(r.body) as Map;
      return http.Response(jsonEncode({'id': 'REAL', 'name': 'Rice 5kg', 'sale_price': p['_request'] == 'r2' ? 22 : 20}), 200);
    };
    expect((await q.flush()).sent, 2);
    final saves = server.seen.where((r) => r.url.path.endsWith('/pc_save_product')).toList();
    expect(saves, hasLength(2));
    expect(saves.first.headers['Prefer'], isNull);
    expect((jsonDecode(saves.first.body) as Map)['_id'], isNull);
    expect((jsonDecode(saves.last.body) as Map)['_id'], 'REAL'); // swapped before sending
    expect((await q.snapsFor('u1'))['price_compare_products']!.rows.single['id'], 'REAL');
    // a screen still holding the phone's id: its next save goes out with the real id
    await client.send(req('POST', 'rpc/pc_save_product', {'_request': 'r3', '_id': localId, '_product': {}, '_changes': []}));
    expect((jsonDecode(server.seen.last.body) as Map)['_id'], 'REAL');
  });

  test('approval request and delete reason wait on the phone too', () async {
    final (q, client, server) = await setup();
    server.online = false;
    final a = await http.Response.fromStream(
        await client.send(req('POST', 'rpc/er_request_approval', {'_action': 'edit', '_entry': 'e1', '_type': 'sale', '_amount': 5, '_reason': 'old day'})));
    expect(a.statusCode, 200);
    expect(jsonDecode(a.body), isA<String>());
    expect((await client.send(req('POST', 'rpc/er_log_delete_reason', {'_table': 'shop_entries', '_row': 'e1', '_reason': 'typo'}))).statusCode, 204);
    expect(q.pending, 2);
    // a real rejection of a function is never taken as "already arrived"
    server.online = true;
    server.answer = (r) => http.Response('{"message":"Price already exists"}', 400);
    final f = await q.flush();
    expect(f.failed, 2);
  });

  test('opened again days later with no internet: old data shows, new entries are kept and sent later', () async {
    final dir = await Directory.systemTemp.createTemp('offline_days');
    addTearDown(() => dir.delete(recursive: true));
    Future<(OfflineQueue, OfflineClient)> open(FakeServer server, String token) async {
      final q = OfflineQueue.forTest();
      await q.init(
        inner: server.client,
        supabaseUrl: base,
        apiKey: 'pk',
        store: FileQueueStore(Directory('${dir.path}/queue')),
        cache: FileReadCache(Directory('${dir.path}/cache')),
        snapshots: FileSnapshotStore(Directory('${dir.path}/tables')),
      );
      q.tokenProvider = () async => token;
      await q.setOwner('u1');
      return (q, OfflineClient(q));
    }

    String daysAgo(int n) => DateTime.now().subtract(Duration(days: n)).toIso8601String().substring(0, 10);
    // Day 1, online: the app downloads the offline copy, then an entry is made without internet.
    final s1 = FakeServer();
    s1.answer = (r) => r.url.pathSegments.last == 'shop_entries'
        ? http.Response(
            jsonEncode([
              {'id': 'e1', 'shop_id': 'A', 'txn_date': daysAgo(4), 'cash_sale': 50, 'is_deleted': false}
            ]),
            200)
        : http.Response('[]', 200);
    final (q1, c1) = await open(s1, jwt('u1'));
    await q1.download();
    s1.online = false;
    await c1.send(insert('shop_entries', {'shop_id': 'A', 'txn_date': daysAgo(4), 'cash_sale': 10}));

    // Four days later: the app starts again (new memory), no internet, the login token has long expired.
    final s2 = FakeServer()..online = false;
    final expired = jwt('u1'); // the phone only reads the user id from it; the server checks it when it is sent
    final (q2, c2) = await open(s2, expired);
    expect(q2.pending, 1);
    expect(await q2.lastDownload(), isNotNull);
    final since = daysAgo(30);
    final l = await listOf(c2, 'shop_entries?select=id,cash_sale&shop_id=eq.A&txn_date=gte.$since&order=cash_sale.desc');
    expect(l.map((r) => r['cash_sale']), [50, 10]);
    await c2.send(insert('shop_entries', {'shop_id': 'A', 'txn_date': daysAgo(0), 'cash_sale': 7}));
    expect(q2.pending, 2);

    // Internet is back: both wait-listed entries go out, oldest first.
    s2.online = true;
    s2.answer = (r) => http.Response('', 201);
    expect((await q2.flush()).sent, 2);
    expect(s2.seen.map((r) => (jsonDecode(r.body) as Map)['cash_sale']), [10, 7]);
  });

  test('sending waits while the background sync holds the queue', () async {
    final (q, client, server) = await setup();
    server.online = false;
    await client.send(insert('shop_entries', {'cash_sale': 1}));
    server.online = true;
    q.lockFlush = () async => false;
    expect((await q.flush()).sent, 0);
    expect(server.seen, isEmpty);
    var unlocked = false;
    q.lockFlush = () async => true;
    q.unlockFlush = () async => unlocked = true;
    server.answer = (r) => http.Response('', 201);
    expect((await q.flush()).sent, 1);
    expect(unlocked, isTrue);
  });
}
