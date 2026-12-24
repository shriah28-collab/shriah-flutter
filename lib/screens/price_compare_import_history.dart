part of 'price_compare_import.dart';

/// Import history (web: listImports, newest first).
class PriceCompareImportHistory extends StatelessWidget {
  const PriceCompareImportHistory({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: SheetBar(title: Text(tr('Import history'))),
      body: AsyncBody<List<dynamic>>(
        load: () async => (await db.from('price_compare_imports').select().order('created_at', ascending: false).limit(20)) as List,
        builder: (context, list, reload) {
          if (list.isEmpty) return EmptyState(tr('No imports yet'), icon: Lucide.receipt);
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = list[i] as Map, memo = '${r['attachment_url'] ?? ''}';
              return ListTile(
                title: Text('${r['company_name'] ?? '—'} · ${tr('Invoice No')} ${r['invoice_no'] ?? '—'}'),
                subtitle: Text(
                    '${fmtDate(r['invoice_date'])} · ${tr('Saved')}: ${r['lines_saved'] ?? 0} / ${r['lines_total'] ?? 0}${memo.isEmpty ? '' : ' · ${tr('View')}'}'),
                trailing: Text(r['total'] == null ? '—' : toNum(r['total']).toStringAsFixed(2)),
                onTap: memo.isEmpty ? null : () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(memo))),
              );
            },
          );
        },
      ),
    );
  }
}
