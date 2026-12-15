part of 'wholesale_screen.dart';

class _RecentEntriesState extends State<RecentEntries> {
  final items = <Map<String, dynamic>>[];
  String? cursor;
  bool loading = false, done = false;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (loading || done) return;
    setState(() => loading = true);
    try {
      dynamic q(String t, String cols) {
        var x = db.from(t).select(cols);
        if (t != 'pos_payments') x = x.eq('is_deleted', false);
        if (cursor != null) x = x.lt('created_at', cursor!);
        return x.order('created_at', ascending: false).limit(10);
      }

      final r = await Future.wait<dynamic>([
        q('shop_sales', 'id,invoice_number,total,created_at,customer_name'),
        q('shop_purchases', 'id,invoice_number,total,created_at,supplier_name'),
        q('pos_payments', 'id,amount,created_at,kind,notes,customer:pos_customers(name)'),
      ]);
      final merged = [
        if (filter == 'all' || filter == 'sale')
          for (final s in rows(r[0])) {'kind': 'sale', 'id': s['id'], 'title': s['customer_name'] ?? tr('Walk-in'), 'sub': '${tr('Invoice')} #${s['invoice_number']}', 'amount': s['total'], 'at': s['created_at']},
        if (filter == 'all' || filter == 'purchase')
          for (final s in rows(r[1])) {'kind': 'purchase', 'id': s['id'], 'title': s['supplier_name'] ?? tr('Supplier'), 'sub': '${tr('Invoice')} #${s['invoice_number']}', 'amount': s['total'], 'at': s['created_at']},
        if (filter == 'all' || filter == 'payment')
          for (final s in rows(r[2]))
            {'kind': s['kind'] == 'payment_in' ? 'payment_in' : s['kind'], 'id': s['id'], 'title': (s['customer'] as Map?)?['name'] ?? tr(s['kind'] == 'payment_in' ? 'Customer' : 'Expense'), 'sub': s['notes'] ?? tr(s['kind'] == 'payment_in' ? 'Payment received' : 'Payment out'), 'amount': s['amount'], 'at': s['created_at']},
      ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
      final page = merged.take(10).toList();
      items.addAll(page);
      if (page.isEmpty) {
        done = true;
      } else {
        cursor = '${page.last['at']}';
      }
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => loading = false);
  }

  String filter = 'all';

  void _setFilter(String f) {
    setState(() {
      filter = f;
      items.clear();
      cursor = null;
      done = false;
    });
    _more();
  }

  @override
  Widget build(BuildContext context) {
    final shown = items.where((e) => filter == 'all' || (filter == 'payment' ? !['sale', 'purchase'].contains(e['kind']) : e['kind'] == filter)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
        child: Row(children: [
          Expanded(child: Text(tr('Recent entry').toUpperCase(), style: TextStyle(fontSize: 11, letterSpacing: 1.4, fontWeight: FontWeight.w700, color: AppColors.muted))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: AppColors.border)),
            child: Text('${shown.length}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final f in const [['all', 'All'], ['sale', 'Sale'], ['purchase', 'Purchase'], ['payment', 'Payment']])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: GestureDetector(
                onTap: () => _setFilter(f[0]),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(gradient: filter == f[0] ? primaryGradient() : null, color: filter == f[0] ? null : AppColors.soft, borderRadius: BorderRadius.circular(999)),
                  child: Text(tr(f[1]), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: filter == f[0] ? Colors.white : AppColors.muted)),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Panel(
        padding: const EdgeInsets.all(8),
        child: Column(children: [
          if (shown.isEmpty && !loading) Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Text(tr('No entries yet.'), style: TextStyle(color: AppColors.muted, fontSize: 13))),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border.withValues(alpha: .4)),
            _row(shown[i]),
          ],
          if (loading) const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          if (!loading && !done && shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _more,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .3), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border.withValues(alpha: .6))),
                  child: Text(tr('Load more'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _row(Map<String, dynamic> e) {
    final k = '${e['kind']}';
    final (IconData icon, Color fg, String label, String sign) = switch (k) {
      'sale' => (Icons.shopping_bag_outlined, const Color(0xFF059669), 'Sale', '+'),
      'purchase' => (Icons.local_shipping_outlined, const Color(0xFFD97706), 'Purchase', '−'),
      'payment_in' => (Icons.south_west, const Color(0xFF059669), 'Payment In', '+'),
      _ => (Icons.north_east, const Color(0xFFE11D48), k == 'refund' ? 'Refund' : 'Payment Out', '−'),
    };
    final t = DateTime.tryParse('${e['at']}')?.toUtc().add(const Duration(hours: 3));
    final when = t == null ? '' : '${DateFormat('dd MMM').format(t)} ${DateFormat('HH:mm').format(t)}';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        if (k == 'sale') showSaleDetail(context, '${e['id']}');
        if (k == 'purchase') showPurchaseDetail(context, '${e['id']}');
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        child: Row(children: [
          Container(width: 36, height: 36, decoration: BoxDecoration(color: fg.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 16, color: fg)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: tr(label).toUpperCase(), style: TextStyle(fontSize: 10, letterSpacing: .6, fontWeight: FontWeight.w600, color: AppColors.muted)),
                TextSpan(text: '  · $when', style: TextStyle(fontSize: 10, color: AppColors.muted)),
              ])),
              Text('${e['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
              if ('${e['sub'] ?? ''}'.isNotEmpty) Text('${e['sub']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
            ]),
          ),
          Text('$sign SAR ${NumberFormat('#,##0.##').format(toNum(e['amount']))}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: sign == '+' ? const Color(0xFF059669) : const Color(0xFFE11D48))),
          if (k == 'sale') ...[
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              key: Key('wa-${e['id']}'),
              tooltip: tr('Share invoice on WhatsApp'),
              padding: EdgeInsets.zero,
              onSelected: (v) => sendSaleInvoiceToWhatsApp(context, '${e['id']}', v),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'image', child: Text(tr('Invoice as picture'))),
                PopupMenuItem(value: 'pdf', child: Text(tr('Invoice as PDF'))),
              ],
              child: Container(width: 28, height: 28, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x1A25D366)), child: const Icon(Icons.chat_outlined, size: 14, color: Color(0xFF25D366))),
            ),
          ],
        ]),
      ),
    );
  }
}

// ---------------- Sales / Purchases list ----------------
class TxnList extends StatefulWidget {
  final String kind;
  final Future<void> Function() onNew;
  const TxnList({super.key, required this.kind, required this.onNew});
  @override
  State<TxnList> createState() => _TxnListState();
}

class _TxnListState extends State<TxnList> {
  final _k = GlobalKey<AsyncBodyState>();
  bool get sale => widget.kind == 'sale';
  String q = '';

  @override
  Widget build(BuildContext context) {
    final table = sale ? 'shop_sales' : 'shop_purchases';
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr(sale ? 'Search invoice or customer' : 'Search invoice or supplier')),
              onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(key: Key('new-${widget.kind}'), onPressed: () => widget.onNew(), icon: const Icon(Icons.add), label: Text(tr(sale ? 'New Sale' : 'New purchase'))),
        ]),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          key: _k,
          load: () async => rows(await db.from(table).select().eq('is_deleted', false).order('created_at', ascending: false).limit(200)),
          builder: (context, data, reload) {
            final list = data.where((r) => q.isEmpty || '${r['invoice_number']} ${r['customer_name'] ?? r['supplier_name'] ?? ''}'.toLowerCase().contains(q)).toList();
            if (list.isEmpty) return EmptyState(sale ? 'No sales yet.' : 'No purchases yet.');
            return RefreshIndicator(
              onRefresh: () async => reload(),
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: list.length,
                itemBuilder: (c, i) {
                  final r = list[i];
                  return Card(
                    child: ListTile(
                      key: Key('${widget.kind}-row-$i'),
                      onTap: () async {
                        if (sale) {
                          await showSaleDetail(context, '${r['id']}');
                        } else {
                          await showPurchaseDetail(context, '${r['id']}');
                        }
                      },
                      title: Text('#${r['invoice_number']}  ${r[sale ? 'customer_name' : 'supplier_name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${(r['items'] as List? ?? []).length} ${tr('items')} · ${fmtDateTime(r['created_at'])}${sale && toNum(r['due_amount']) > 0 ? ' · ${tr('Due')} ${num2(r['due_amount'])}' : ''}'),
                      trailing: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('SAR ${toNum(r['total']).toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        offlineTagFor(r),
                        PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          iconSize: 18,
                          constraints: const BoxConstraints(),
                          style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(28, 24)), maximumSize: WidgetStatePropertyAll(Size(28, 24)), tapTargetSize: MaterialTapTargetSize.shrinkWrap, padding: WidgetStatePropertyAll(EdgeInsets.zero)),
                          onSelected: (v) => _action(v, r, table, reload),
                          itemBuilder: (_) => [
                            if (sale) PopupMenuItem(value: 'share', child: Text(tr('Share invoice'))),
                            if (!sale) PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
                            PopupMenuItem(value: 'history', child: Text(tr('Edit history'))),
                            if (AppSession.instance.access!.isAdmin) PopupMenuItem(value: 'delete', child: Text(tr('Move to Recycle Bin'), style: const TextStyle(color: AppColors.danger))),
                          ],
                        ),
                      ]),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    ]);
  }

  Future<void> _action(String v, Map<String, dynamic> r, String table, VoidCallback reload) async {
    switch (v) {
      case 'share':
        await shareSaleInvoice(context, '${r['id']}');
      case 'edit':
        if (await openPos(context, 'purchase', editId: '${r['id']}')) reload();
      case 'history':
        await showEditHistory(context, table, '${r['id']}');
      case 'delete':
        if (!await confirm(context, 'Delete this ${widget.kind}?', message: tr('Stock will be restored. You can recover it from Recycle Bin.'), danger: true)) return;
        try {
          await softDelete(table, '${r['id']}');
          toast('Moved to Recycle Bin — stock restored');
          reload();
        } catch (e) {
          showActionError(e);
        }
    }
  }
}

// ---------------- Payment In ----------------
Future<bool> paymentInDialog(BuildContext context, SdPerms sd, {Map<String, dynamic>? customer}) async {
  if (!sd.can('allow_due_collection')) {
    toast('You do not have permission to collect dues', error: true);
    return false;
  }
  var c = customer ?? await pickCustomer(context, allowAdd: false);
  if (c == null || !context.mounted) return false;
  final bal = await fetchCustomerBalance('${c['id']}').catchError((_) => PosBalance(0, 0, 0, 0));
  if (!context.mounted) return false;
  final amount = TextEditingController(), notes = TextEditingController();
  var method = 'cash';
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) {
        final amt = double.tryParse(amount.text) ?? 0;
        return AlertDialog(
          title: Text('${tr('Payment In')} · ${c['name']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              KV('Current due', sar(bal.currentDue), color: bal.currentDue > 0 ? AppColors.danger : null),
              TextField(
                key: const Key('payin-amount'),
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Amount')),
                onChanged: (_) => set(() {}),
              ),
              Wrap(spacing: 6, children: [
                for (final m in const [['cash', 'Cash'], ['bank', 'Bank'], ['pos', 'POS']]) ChoiceChip(label: Text(tr(m[1])), selected: method == m[0], onSelected: (_) => set(() => method = m[0])),
              ]),
              TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
              if (amt > 0) KV('Due after', sar(bal.currentDue - amt)),
              if (amt > bal.currentDue && bal.currentDue >= 0 && amt > 0)
                Text('${tr('Overpayment of')} ${sar(amt - bal.currentDue)} ${tr('will be kept as credit balance.')}', style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
            FilledButton(
              key: const Key('payin-save'),
              onPressed: () async {
                final a = double.tryParse(amount.text) ?? 0;
                if (a <= 0) return toast('Enter amount', error: true);
                try {
                  await db.from('pos_payments').insert({'customer_id': c['id'], 'amount': a, 'method': method, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'kind': 'payment_in'});
                  toast('Payment recorded');
                  if (d.mounted) Navigator.pop(d, true);
                } catch (e) {
                  showActionError(e);
                }
              },
              child: Text(tr('Save')),
            ),
          ],
        );
      },
    ),
  );
  return ok == true;
}

class PaymentsTab extends StatelessWidget {
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const PaymentsTab({super.key, required this.onPaymentIn});
  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => rows(await db.from('pos_payments').select('id,amount,method,kind,notes,created_at,customer:pos_customers(name)').order('created_at', ascending: false).limit(200)),
      builder: (context, data, reload) => ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: ListTile(
            title: Text(tr('Record customer payment'), style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(tr('Apply a payment against open dues or as advance.')),
            trailing: FilledButton.icon(key: const Key('payments-payin'), onPressed: () => onPaymentIn(), icon: const Icon(Icons.account_balance_wallet), label: Text(tr('Payment In'))),
          ),
        ),
        if (data.isEmpty) EmptyState('No payments yet.'),
        for (final p in data)
          ListTile(
            leading: Icon(p['kind'] == 'refund' ? Icons.undo : Icons.call_received, color: p['kind'] == 'payment_in' ? AppColors.primary : null),
            title: Text('${(p['customer'] as Map?)?['name'] ?? '—'}'),
            subtitle: Text('${tr('${p['kind']}')} · ${'${p['method'] ?? ''}'.toUpperCase()} · ${fmtDateTime(p['created_at'])}${p['notes'] != null ? '\n${p['notes']}' : ''}'),
            trailing: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(sar(p['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
              offlineTagFor(p),
            ]),
          ),
      ]),
    );
  }
}

// ---------------- Customers ----------------
class CustomersTab extends StatefulWidget {
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const CustomersTab({super.key, required this.sd, required this.onPaymentIn});
  @override
  State<CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<CustomersTab> {
  String q = '';
  bool dueOnly = false;

  Future<(List<Map<String, dynamic>>, Map<String, double>)> _load() async {
    final r = await Future.wait<dynamic>([
      db.from('pos_customers').select('id,name,phone,alias,opening_due,notes,is_active,created_at,tags,address,vat_number').eq('is_deleted', false).order('name').limit(2000),
      posDueMap(),
    ]);
    return (rows(r[0]), r[1] as Map<String, double>);
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(List<Map<String, dynamic>>, Map<String, double>)>(
      load: _load,
      builder: (context, d, reload) {
        final (all, due) = d;
        final t = q.toLowerCase();
        final list = all.where((c) => (t.isEmpty || '${c['name']} ${c['phone'] ?? ''} ${c['alias'] ?? ''}'.toLowerCase().contains(t)) && (!dueOnly || (due['${c['id']}'] ?? 0) > 0.009)).toList();
        final totalDue = due.values.where((v) => v > 0).fold<double>(0, (s, v) => s + v);
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(children: [
              Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search customer name or mobile')), onChanged: (v) => setState(() => q = v.trim()))),
              if (widget.sd.can('allow_customer_create'))
                IconButton.filled(
                  key: const Key('cust-add'),
                  onPressed: () async {
                    if (await addCustomerDialog(context) != null) reload();
                  },
                  icon: const Icon(Icons.person_add_alt),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              FilterChip(label: Text(tr('Due only')), selected: dueOnly, onSelected: (v) => setState(() => dueOnly = v)),
              const Spacer(),
              Text('${list.length} · ${tr('Total due')} ${sar(totalDue)}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          Expanded(
            child: list.isEmpty
                ? EmptyState('No customers')
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (c, i) {
                      final x = list[i];
                      final d = due['${x['id']}'] ?? 0;
                      return ListTile(
                        key: Key('cust-row-$i'),
                        title: Text('${x['name']}'),
                        subtitle: Text('${x['phone'] ?? ''}'),
                        trailing: Text(sar(d), style: TextStyle(fontWeight: FontWeight.w700, color: d > 0.009 ? AppColors.danger : (d < -0.009 ? AppColors.primary : null))),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CustomerStatement(customer: x, sd: widget.sd, onPaymentIn: widget.onPaymentIn)));
                          reload();
                        },
                      );
                    },
                  ),
          ),
        ]);
      },
    );
  }
}
