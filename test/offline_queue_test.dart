import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shriah_erp/core/offline.dart';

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
  await q.init(inner: server.client, supabaseUrl: base, apiKey: 'pk', store: MemoryQueueStore(), cache: MemoryReadCache());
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
    expect(c('/rest/v1/shop_entries?id=eq.1', 'DELETE'), isNull);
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
}
