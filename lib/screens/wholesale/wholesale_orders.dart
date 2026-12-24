part of 'wholesale_screen.dart';

// ---------------- Orders (store-admin/orders-tab.tsx) ----------------
const _orderStatuses = [
  ('pending', 'Pending'),
  ('backorder', 'Backorder / Pre-Order'),
  ('confirmed', 'Confirmed'),
  ('preparing', 'Preparing'),
  ('delivered', 'Delivered'),
  ('cancelled', 'Cancelled')
];
const _statusColors = {
  'pending': AppColors.warning,
  'backorder': Color(0xFFC2410C),
  'confirmed': Color(0xFF1D4ED8),
  'preparing': Color(0xFF7E22CE),
  'delivered': AppColors.success,
  'cancelled': AppColors.danger,
};

class OrdersTab extends StatefulWidget {
  final void Function(Map<String, dynamic>) onConvert;
  const OrdersTab({super.key, required this.onConvert});
  @override
  State<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<OrdersTab> {
  String status = 'all';
  final _k = GlobalKey<AsyncBodyState>();

  static List<Map> _items(Map o) => (o['items'] as List? ?? []).cast<Map>();

  void _whatsApp(Map<String, dynamic> o) {
    final msg = [
      '🛒 *New Order*',
      'Order #: ${o['order_number']}',
      'Customer: ${o['customer_name'] ?? ''}',
      'Mobile: ${o['customer_mobile'] ?? ''}',
      '',
      '*Items:*',
      for (final it in _items(o)) '• ${it['name']} × ${it['qty']} = SAR ${(toNum(it['qty']) * toNum(it['price'])).toStringAsFixed(2)}',
      '',
      '*Total:* SAR ${toNum(o['total']).toStringAsFixed(2)}',
      'Status: ${o['status']}',
    ].join('\n');
    launchUrl(Uri.parse('https://wa.me/${normalizeMobile('${o['customer_mobile'] ?? ''}')}?text=${Uri.encodeComponent(msg)}'),
        mode: LaunchMode.externalApplication);
  }

  Future<void> _delete(Map<String, dynamic> o) async {
    if (!await confirm(context, 'Delete Order?',
        message: 'This order will move to Recycle Bin. You can restore it later.',
        ok: 'Delete Order',
        tone: ConfirmTone.warning,
        details: [
          ('Order No', '#${o['order_number']}'),
          ('Customer', '${o['customer_name'] ?? ''}'),
          ('Mobile', '${o['customer_mobile'] ?? '—'}'),
          ('Total', sar(o['total'])),
          ('Items', '${_items(o).length}'),
          ('Date', fmtDateTime(o['created_at'])),
          ('Status', tr('${o['status']}')),
        ])) {
      return;
    }
    try {
      await softDelete('shop_orders', '${o['id']}');
      toast('#${o['order_number']} moved to Recycle Bin');
      _k.currentState?.reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Widget _badge(Map o) => TonePill(tr('${o['status']}'), _statusColors[o['status']] ?? AppColors.muted, filled: true);

  Widget _card(Map<String, dynamic> o) => Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
        onTap: () => _detail(o),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('#${o['order_number']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Flexible(child: _badge(o))
              ]),
              const SizedBox(height: 2),
              Text('${o['customer_name'] ?? ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              Text('${o['customer_mobile'] ?? ''} · ${_items(o).length} ${tr('items')} · ${fmtDateTime(o['created_at'])}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Text('SAR ${toNum(o['total']).toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          SizedBox(
            width: 32,
            height: 30,
            child: PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              icon: const Icon(Lucide.ellipsisVertical, size: 16),
              onSelected: (v) => switch (v) { 'share' => _whatsApp(o), 'delete' => _delete(o), _ => _detail(o) },
              itemBuilder: (_) => [
                menuHeading('${tr('Order')} #${o['order_number']}'),
                menuItem('view', Lucide.eye, 'View Details'),
                menuItem('status', Lucide.refreshCw, 'Change Status'),
                menuItem('share', Lucide.messageCircle, 'Share WhatsApp'),
                if (AppSession.instance.access!.isAdmin)
                  PopupMenuItem(
                      value: 'delete',
                      height: 42,
                      child: Row(children: [
                        const Icon(Lucide.trash2, size: 17, color: _rose),
                        const SizedBox(width: 9),
                        Text(tr('Delete Order'), style: const TextStyle(fontSize: 14, color: _rose))
                      ])),
              ],
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Row(children: [
            SizedBox(
                width: 196,
                child: SelectBox(value: status, options: const [('all', 'All statuses'), ..._orderStatuses], onChanged: (v) => setState(() => status = v))),
            const SizedBox(width: 8),
            OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44), padding: EdgeInsets.zero),
                onPressed: () => _k.currentState?.reload(),
                child: const Icon(Lucide.refreshCw, size: 16)),
          ]),
        ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey(status),
            child: AsyncBody<List<Map<String, dynamic>>>(
              key: _k,
              load: () async {
                var q = db.from('shop_orders').select().eq('is_deleted', false);
                if (status != 'all') q = q.eq('status', status);
                return rows(await q.order('created_at', ascending: false).limit(200));
              },
              builder: (context, data, reload) => ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 90), children: [
                if (data.isEmpty)
                  Panel(
                      padding: const EdgeInsets.all(36),
                      child: Text(tr('No orders yet.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
                for (final o in data) _card(o),
              ]),
            ),
          ),
        ),
      ]);

  void _detail(Map<String, dynamic> o) {
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    Widget kv(String l, dynamic v) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(tr(l), style: small), Text('${v ?? '—'}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))]),
        );
    showDialog<void>(
      context: context,
      builder: (d) => SheetDialog(
        title: Text('${tr('Order')} #${o['order_number']}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: kv('Customer', o['customer_name'])), const SizedBox(width: 8), Expanded(child: kv('Mobile', o['customer_mobile']))]),
            if ('${o['customer_address'] ?? ''}'.isNotEmpty) kv('Address', o['customer_address']),
            if ('${o['notes'] ?? ''}'.isNotEmpty) kv('Customer notes', o['notes']),
            Text(tr('Status'), style: small),
            const SizedBox(height: 4),
            SelectBox(
              value: '${o['status']}',
              options: _orderStatuses,
              onChanged: (v) async {
                try {
                  await db.from('shop_orders').update({'status': v}).eq('id', o['id']).select('id').single();
                  toast('Order updated');
                  if (d.mounted) Navigator.pop(d);
                  _k.currentState?.reload();
                } catch (e) {
                  showActionError(e);
                }
              },
            ),
            const SizedBox(height: 12),
            Text('${tr('Items')} (${_items(o).length})', style: small),
            const SizedBox(height: 4),
            Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Column(children: [
                for (final (i, it) in _items(o).indexed) ...[
                  if (i > 0) Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.all(9),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                          child: Text.rich(TextSpan(
                              style: const TextStyle(fontSize: 13),
                              children: [TextSpan(text: '${it['name']} '), TextSpan(text: '× ${it['qty']}', style: TextStyle(color: AppColors.muted))]))),
                      const SizedBox(width: 12),
                      Text('SAR ${(toNum(it['qty']) * toNum(it['price'])).toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                    ]),
                  ),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Expanded(child: Text(tr('Total'), style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(sar(o['total']), style: const TextStyle(fontWeight: FontWeight.w700))
              ]),
            ),
          ]),
        ),
        actions: [
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(d);
              widget.onConvert(o);
            },
            icon: const Icon(Lucide.arrowRight, size: 16),
            label: Text(tr('Convert'), maxLines: 1),
          ),
          FilledButton(style: solidButton(_green), onPressed: () => _whatsApp(o), child: const Text('WhatsApp', maxLines: 1)),
          OutlinedButton(onPressed: () => Navigator.pop(d), child: Text(tr('Close'))),
        ],
      ),
    );
  }
}
