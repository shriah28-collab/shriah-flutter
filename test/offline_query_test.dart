import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/core/offline_query.dart';

LocalQuery q(String table, String query) => LocalQuery.parse(table, Uri.parse('https://x.co/rest/v1/$table?$query'));

final sales = <Map<String, dynamic>>[
  {'id': 's1', 'customer_id': 'c1', 'total': 100, 'status': 'paid', 'txn_date': '2026-12-01', 'notes': 'Rice bags', 'is_deleted': false},
  {'id': 's2', 'customer_id': 'c2', 'total': 50.5, 'status': 'partial', 'txn_date': '2026-12-03', 'notes': null, 'is_deleted': false},
  {'id': 's3', 'customer_id': null, 'total': 20, 'status': 'cancelled', 'txn_date': '2026-12-02', 'notes': 'oil', 'is_deleted': true},
];
final customers = <Map<String, dynamic>>[
  {'id': 'c1', 'name': 'Karim'},
  {'id': 'c2', 'name': 'Rahim'},
];
List<Map<String, dynamic>>? others(String t) => switch (t) { 'pos_customers' => customers, 'shop_sales' => sales, _ => null };

void main() {
  test('filters', () {
    List ids(String query) => q('shop_sales', query).run(sales, others).rows.map((r) => r['id']).toList();
    expect(ids('is_deleted=eq.false'), ['s1', 's2']);
    expect(ids('total=gte.50.5'), ['s1', 's2']);
    expect(ids('total=lt.50'), ['s3']);
    expect(ids('status=in.(paid,cancelled)'), ['s1', 's3']);
    expect(ids('status=not.in.(paid,cancelled)'), ['s2']);
    expect(ids('notes=is.null'), ['s2']);
    expect(ids('notes=ilike.*RICE*'), ['s1']);
    expect(ids('or=(status.eq.partial,notes.ilike.*oil*)'), ['s2', 's3']);
    expect(ids('or=(status.eq.paid,and(total.gt.10,is_deleted.is.true))'), ['s1', 's3']);
    expect(ids('txn_date=gte.2026-12-02&txn_date=lte.2026-12-03'), ['s2', 's3']);
    expect(ids('customer_id=neq.c1'), ['s2']); // like SQL: null is not "not c1"
  });

  test('order, paging, count', () {
    final r = q('shop_sales', 'order=txn_date.desc&limit=2&offset=1').run(sales, others);
    expect(r.rows.map((x) => x['id']), ['s3', 's1']);
    expect(r.total, 3);
    final n = q('shop_sales', 'order=notes.asc.nullsfirst').run(sales, others);
    expect(n.rows.first['id'], 's2');
  });

  test('select: columns, alias, json, embeds', () {
    final r = q('shop_sales', 'select=id,amount:total,customer:pos_customers!shop_sales_customer_id_fkey(name)&id=eq.s1').run(sales, others).rows.single;
    expect(r, {
      'id': 's1',
      'amount': 100,
      'customer': {'name': 'Karim'}
    });
    final none = q('shop_sales', 'select=id,customer:pos_customers(name)&id=eq.s3').run(sales, others).rows.single;
    expect(none['customer'], isNull);
    final many = q('pos_customers', 'select=name,shop_sales(id)&id=eq.c1').run(customers, others).rows.single;
    expect(many['shop_sales'], [
      {'id': 's1'}
    ]);
  });

  test('anything not understood is refused, never guessed', () {
    expect(() => q('shop_sales', 'customer.name=eq.Karim'), throwsA(isA<UnsupportedQuery>()));
    expect(() => q('shop_sales', 'notes=fts.rice'), throwsA(isA<UnsupportedQuery>()));
    expect(() => q('shop_sales', 'order=customer(name).asc'), throwsA(isA<UnsupportedQuery>()));
  });
}
