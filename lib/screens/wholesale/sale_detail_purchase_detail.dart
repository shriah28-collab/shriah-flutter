part of 'sale_detail.dart';

/// Returns true when the purchase was edited or deleted.
Future<bool> showPurchaseDetail(BuildContext context, String purchaseId) async =>
    await showCardPopup<bool>(context, (_) => _PurchaseDetail(purchaseId)) == true;

class _PurchaseDetail extends StatefulWidget {
  final String id;
  const _PurchaseDetail(this.id);
  @override
  State<_PurchaseDetail> createState() => _PurchaseDetailState();
}

class _PurchaseDetailState extends State<_PurchaseDetail> {
  bool changed = false, busy = false;
  late Future<(Map<String, dynamic>?, Map<String, String>)> f = _load();

  Future<(Map<String, dynamic>?, Map<String, String>)> _load() async =>
      (await db.from('shop_purchases').select().eq('id', widget.id).maybeSingle(), await profileNames());

  Future<void> _delete(Map<String, dynamic> p) async {
    if (!await confirm(context, 'Delete purchase?',
        message: 'This will move the purchase to Recycle Bin and reverse the stock movement. You can restore it later.',
        ok: 'Move to Bin',
        details: [
          ('Invoice', '#${p['invoice_number'] ?? ''}'),
          ('Supplier', '${p['supplier_name'] ?? '—'}'),
          ('Amount', sar(p['total'])),
          ('Date', fmtDate(p['created_at'])),
        ])) {
      return;
    }
    safeSet(() => busy = true);
    try {
      await softDelete('shop_purchases', widget.id);
      toast('Moved to Recycle Bin — stock restored');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
      safeSet(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (done, _) {
          if (!done) Navigator.pop(context, changed);
        },
        child: FutureBuilder<(Map<String, dynamic>?, Map<String, String>)>(
          future: f,
          builder: (c, s) {
            final p = s.data?.$1;
            final title = Row(children: [
              const Icon(Lucide.truck, size: 16, color: AppColors.warning),
              const SizedBox(width: 8),
              Flexible(child: Text('${tr('Purchase')}${p == null ? '' : ' #${p['invoice_number'] ?? ''}'}', maxLines: 1, overflow: TextOverflow.ellipsis))
            ]);
            if (p == null) {
              return CardPopup(title: title, children: [
                s.hasError
                    ? ErrorView(s.error!)
                    : s.hasData
                        ? EmptyState('Not found')
                        : const SizedBox(height: 140, child: Loading())
              ]);
            }
            final items = (p['items'] as List? ?? []).cast<Map>();
            final line = BoxDecoration(border: Border(top: BorderSide(color: AppColors.border)));
            Widget meta(String k, String v, {String? sub, bool first = false, IconData? icon}) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: first ? null : line,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child:
                            Text(tr(k).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .4, fontWeight: FontWeight.w500, color: AppColors.muted))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          if (icon != null) ...[Icon(icon, size: 14), const SizedBox(width: 4)],
                          Flexible(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)))
                        ]),
                        if (sub != null) Text(sub, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                  ]),
                );
            Widget foot(String k, String v, {bool bold = false}) => Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                      color: bold ? const Color(0x1AF59E0B) : AppColors.soft.withValues(alpha: .3), border: Border(top: BorderSide(color: AppColors.border))),
                  child: Row(children: [
                    Expanded(
                        child: Text(tr(k),
                            style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w600 : FontWeight.w400, color: bold ? null : AppColors.muted))),
                    Text(v, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w600 : FontWeight.w400))
                  ]),
                );
            final mobile = '${p['supplier_mobile'] ?? ''}';
            return CardPopup(
              title: title,
              footer: Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context, changed), child: Text(tr('Close')))),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('purchase-edit'),
                    onPressed: busy
                        ? null
                        : () async {
                            if (!await openPos(context, 'purchase', editId: widget.id)) return;
                            changed = true;
                            safeSet(() => f = _load());
                          },
                    icon: const Icon(Lucide.pencil, size: 14),
                    label: Text(tr('Edit')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                    child: FilledButton.icon(
                        style: solidButton(AppColors.danger),
                        onPressed: busy ? null : () => _delete(p),
                        icon: const Icon(Lucide.trash2, size: 14),
                        label: Text(tr('Delete')))),
              ]),
              children: [
                _hero('Total Purchase', p['total'], _amber, [
                  Wrap(spacing: 12, runSpacing: 4, children: [
                    for (final (ic, t) in [
                      (Lucide.calendarDays, fmtDateTime(p['created_at'])),
                      (Lucide.hash, '${tr('Invoice')} #${p['invoice_number'] ?? ''}')
                    ])
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(ic, size: 12, color: AppColors.muted),
                        const SizedBox(width: 4),
                        Text(t, style: TextStyle(fontSize: 12, color: AppColors.muted))
                      ]),
                  ]),
                ]),
                BoxCard(padding: EdgeInsets.zero, children: [
                  meta('Supplier', '${p['supplier_name'] ?? '—'}', sub: mobile.isEmpty ? null : mobile, first: true),
                  meta('Invoice / Memo #', '#${p['invoice_number'] ?? '—'}'),
                  if (p['memo_date'] != null) meta('Invoice Date', fmtDate(p['memo_date'])),
                  meta('Created By', s.data!.$2['${p['created_by']}'] ?? '—', icon: Lucide.user),
                  if (p['txn_date'] != null) meta('Entry Date', fmtDate(p['txn_date'])),
                ]),
                BoxCard(padding: EdgeInsets.zero, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
                    child: Row(children: [
                      const Expanded(child: SmallCaps('Purchased Products')),
                      Text('${items.length} ${tr(items.length == 1 ? 'item' : 'items')}', style: TextStyle(fontSize: 12, color: AppColors.muted))
                    ]),
                  ),
                  for (final it in items)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: line,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Expanded(
                              child: Text('${it['name']}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                          const SizedBox(width: 8),
                          Text(sar(toNum(it['qty']) * toNum(it['price'])), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        ]),
                        Text('${tr('Qty')} ${_q(it['qty'])} × ${sar(it['price'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                  foot('Total Quantity', _q(items.fold<num>(0, (a, it) => a + toNum(it['qty'])))),
                  foot('Subtotal', sar(p['subtotal'])),
                  if (toNum(p['tax']) > 0) foot('Tax', sar(p['tax'])),
                  foot('Grand Total', sar(p['total']), bold: true),
                ]),
                if ('${p['notes'] ?? ''}'.isNotEmpty)
                  BoxCard(title: 'Notes', icon: Lucide.fileText, soft: true, children: [Text('${p['notes']}', style: const TextStyle(fontSize: 14))]),
                AttachmentView(p['attachment_url']?.toString()),
              ],
            );
          },
        ),
      );
}
