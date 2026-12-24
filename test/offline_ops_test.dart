import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/core/image_store.dart';
import 'package:shriah_erp/core/offline_ops.dart';
import 'package:shriah_erp/core/offline_query.dart';

LocalQuery q(String table, String query) => LocalQuery.parse(table, Uri.parse('https://x.co/rest/v1/$table?$query'));

void main() {
  test('writes become table steps', () {
    final del = opsFor(method: 'DELETE', url: 'https://x.co/rest/v1/shop_deliveries?id=eq.d1', owner: 'u', createdAt: 0);
    expect(del.single.kind, OpKind.delete);
    expect(del.single.id, 'd1');
    final byFilter =
        opsFor(method: 'DELETE', url: 'https://x.co/rest/v1/price_compare_import_drafts?created_by=eq.u&updated_at=lt.2026-12-01', owner: 'u', createdAt: 0);
    expect(byFilter.single.id, isNull);
    expect(byFilter.single.filter, isNotNull);
    final up = opsFor(
        method: 'POST',
        url: 'https://x.co/rest/v1/price_compare_name_aliases?on_conflict=company_id,invoice_name',
        body: '{"company_id":"C","invoice_name":"A"}',
        owner: 'u',
        createdAt: 0);
    expect(up.single.kind, OpKind.upsert);
    expect(up.single.conflict, ['company_id', 'invoice_name']);
    final pc = opsFor(
      method: 'POST',
      url: 'https://x.co/rest/v1/rpc/pc_save_product',
      body:
          '{"_request":"r","_id":"P","_product":{},"_changes":[{"id":"R1","action":"delete"},{"id":"R2","purchase_price":9},{"supplier_name":"S","purchase_price":3}]}',
      owner: 'u',
      createdAt: 0,
      seed: 's',
    );
    expect(pc.map((o) => '${o.table}:${o.kind.name}'), ['price_compare_records:delete', 'price_compare_records:patch', 'price_compare_records:insert']);
    expect(pc.last.row['product_id'], 'P');
    // the same queued save always gives its new price the same id
    expect(
        opsFor(
                method: 'POST',
                url: 'https://x.co/rest/v1/rpc/pc_save_product',
                body: '{"_id":"P","_product":{},"_changes":[{"supplier_name":"S"}]}',
                owner: 'u',
                createdAt: 0,
                seed: 's')
            .single
            .row['id'],
        virtualId('s|0|P'));
    // a new product without the phone's id has nothing to show
    expect(
        opsFor(
            method: 'POST',
            url: 'https://x.co/rest/v1/rpc/pc_save_product',
            body: '{"_id":null,"_product":{"name":"A"},"_changes":[]}',
            owner: 'u',
            createdAt: 0),
        isEmpty);
  });

  test('applyOps: insert, upsert by key, patch by filter, delete', () {
    final rows = <Map<String, dynamic>>[
      {'id': '1', 'company_id': 'C', 'invoice_name': 'A', 'product_id': 'P1'},
      {'id': '2', 'company_id': 'C', 'invoice_name': 'B', 'product_id': 'P2'},
    ];
    final out = applyOps('t', rows, [
      const PendingOp('t', OpKind.upsert, row: {'company_id': 'C', 'invoice_name': 'A', 'product_id': 'P9'}, conflict: ['company_id', 'invoice_name']),
      PendingOp('t', OpKind.patch, row: const {'product_id': 'PX'}, filter: Uri.parse('https://x.co/rest/v1/t?invoice_name=eq.B')),
      const PendingOp('t', OpKind.insert, row: {'id': '3', 'company_id': 'D'}),
      const PendingOp('t', OpKind.delete, id: '3'),
      const PendingOp('other', OpKind.delete, id: '1'),
    ]);
    expect(out.map((r) => r['product_id']), ['P9', 'PX']);
  });

  test('mergeIntoAnswer: filters, order and paging', () {
    final answer = <Map<String, dynamic>>[
      {'id': 'a', 'name': 'Apple'},
      {'id': 'c', 'name': 'Cumin'},
    ];
    final ops = [
      const PendingOp('p', OpKind.insert, row: {'id': 'b', 'name': 'Banana', 'shop': 'S1'}),
      const PendingOp('p', OpKind.insert, row: {'id': 'z', 'name': 'Zaatar', 'shop': 'S2'}),
      const PendingOp('p', OpKind.patch, id: 'c', row: {'name': 'Cardamom'}),
    ];
    final m = mergeIntoAnswer('p', answer, ops, q('p', 'select=id,name&shop=eq.S1&order=name.asc'))!;
    expect(m.map((r) => r['name']), ['Apple', 'Banana', 'Cardamom']);
    expect(isOfflinePending(m[1]), isTrue);
    expect(m[1].containsKey('shop'), isFalse);
    final page2 = mergeIntoAnswer('p', answer, ops.sublist(0, 2), q('p', 'select=id,name&offset=1000'));
    expect(page2, isNull);
    expect(mergeIntoAnswer('p', answer, const [PendingOp('q', OpKind.delete, id: 'a')], q('p', 'select=id')), isNull);
  });

  test('one stored picture per storage file, signed or public', () {
    const pub = 'https://x.supabase.co/storage/v1/object/public/attachments/u1/shop/1.jpg';
    const signed = 'https://x.supabase.co/storage/v1/object/sign/attachments/u1/shop/1.jpg?token=abc';
    expect(ImageStore.keyFor(pub), ImageStore.keyFor(signed));
    expect(ImageStore.keyFor('https://cdn.co/a.jpg?w=3'), 'cdn.co/a.jpg');
    expect(const StoredImage(pub), const StoredImage(signed));
  });
}
