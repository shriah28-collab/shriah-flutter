part of 'wholesale_screen.dart';

class CustomerStatement extends StatefulWidget {
  final Map<String, dynamic> customer;
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const CustomerStatement({super.key, required this.customer, required this.sd, required this.onPaymentIn});
  @override
  State<CustomerStatement> createState() => _CustomerStatementState();
}

class _CustomerStatementState extends State<CustomerStatement> {
  final _k = GlobalKey<AsyncBodyState>();
  late Map<String, dynamic> c = widget.customer;

  Future<(PosBalance, List<Map<String, dynamic>>)> _load() async {
    final id = '${c['id']}';
    final r = await Future.wait<dynamic>([
      fetchCustomerBalance(id),
      fetchAllRows(() => db.from('shop_sales').select('id,invoice_number,total,paid_amount,due_amount,txn_date,created_at,status,payment_method').eq('customer_id', id).eq('is_deleted', false).order('created_at').order('id')),
      fetchAllRows(() => db.from('pos_payments').select('id,amount,allocated_amount,method,txn_date,created_at,kind,notes,sale_id').eq('customer_id', id).order('created_at').order('id')),
    ]);
    return _last = (r[0] as PosBalance, customerStatementLedger(toNum(c['opening_due']).toDouble(), rows(r[1]), rows(r[2])));
  }

  (PosBalance, List<Map<String, dynamic>>)? _last;

  Future<void> _pdf() async {
    final d = _last;
    if (d == null) return;
    final (b, ledger) = d;
    try {
      await sharePdf('statement-${'${c['name']}'.replaceAll(RegExp(r'[^\w-]+'), '_')}-${riyadhToday()}.pdf', [
        pdfHeader('Customer Statement', subtitle: '${c['name']}${c['phone'] != null ? ' · ${c['phone']}' : ''}', branch: 'Wholesale'),
        pdfTable(['Date', 'Details', 'Note', 'Debit', 'Credit', 'Balance'], [
          ['', 'Opening balance', '', '', '', xMoney(b.opening)],
          for (final e in ledger) [fmtDate(e['ts']), '${e['label']}', '${e['sub'] ?? ''}', toNum(e['debit']) > 0 ? xMoney(e['debit']) : '', toNum(e['credit']) > 0 ? xMoney(e['credit']) : '', xMoney(e['balance'])],
        ], right: {3, 4, 5}, widths: {0: 1.2, 1: 1.6, 2: 2.2, 3: 1.1, 4: 1.1, 5: 1.2}),
        pdfSummary([['Opening', xMoney(b.opening)], ['Total sales', xMoney(b.totalSales)], ['Total paid', xMoney(b.totalPaid)], ['Current due', xMoney(b.currentDue)]]),
      ], text: 'Statement · ${c['name']}');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _editOpening() async {
    final v = await promptText(context, 'Opening balance', initial: '${c['opening_due'] ?? 0}');
    if (v == null) return;
    final next = double.tryParse(v);
    if (next == null) return toast('Enter a valid number', error: true);
    final old = toNum(c['opening_due']).toDouble();
    if (next == old) return;
    if (!mounted || !await confirm(context, 'Update opening balance?', message: 'Change from SAR ${old.toStringAsFixed(2)} to SAR ${next.toStringAsFixed(2)}. ${tr('Ledger history stays intact; only the base balance changes.')}', ok: 'Update')) return;
    try {
      await db.from('pos_customers').update({'opening_due': next}).eq('id', c['id']);
      await db.from('pos_customer_opening_edits').insert({'customer_id': c['id'], 'old_value': old, 'new_value': next, 'note': null});
      setState(() => c = {...c, 'opening_due': next});
      toast('Opening balance updated');
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: SheetBar(title: Text('${c['name']}'), actions: [
        IconButton(
          tooltip: tr('Edit'),
          icon: const Icon(Lucide.pencil),
          onPressed: () async {
            final r = await addCustomerDialog(context, editing: c);
            if (r != null) {
              setState(() => c = r);
              _k.currentState?.reload();
            }
          },
        ),
        IconButton(tooltip: tr('Statement PDF'), icon: const Icon(Lucide.fileText), onPressed: _pdf),
        if (c['phone'] != null)
          IconButton(icon: const Icon(Lucide.phone), onPressed: () => launchUrl(Uri.parse('tel:${c['phone']}'))),
      ]),
      floatingActionButton: FloatingActionButton.extended(heroTag: null, 
        key: const Key('stmt-payin'),
        onPressed: () async {
          await widget.onPaymentIn(c);
          _k.currentState?.reload();
        },
        icon: const Icon(Lucide.wallet),
        label: Text(tr('Payment In')),
      ),
      body: AsyncBody<(PosBalance, List<Map<String, dynamic>>)>(
        key: _k,
        load: _load,
        builder: (context, d, reload) {
          final (b, ledger) = d;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            SectionCard(
              title: 'Balance',
              child: Column(children: [
                Row(children: [
                  Expanded(child: KV('Opening', sar(b.opening))),
                  if (AppSession.instance.access!.isAdmin) IconButton(icon: const Icon(Lucide.pencil, size: 18), onPressed: _editOpening),
                ]),
                KV('Total sales', sar(b.totalSales)),
                KV('Total paid', sar(b.totalPaid)),
                KV('Current due', sar(b.currentDue), bold: true, color: b.currentDue > 0 ? AppColors.danger : null),
              ]),
            ),
            SectionCard(
              title: 'Statement',
              child: Column(children: [
                if (ledger.isEmpty) Text(tr('No transactions yet')),
                for (final e in ledger.reversed)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${e['label']}'),
                    subtitle: Text('${fmtDate(e['ts'])} · ${e['sub']}'),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(toNum(e['debit']) > 0 ? '+${num2(e['debit'])}' : '−${num2(e['credit'])}', style: TextStyle(fontWeight: FontWeight.w700, color: toNum(e['debit']) > 0 ? AppColors.danger : AppColors.primary)),
                      Text(num2(e['balance']), style: TextStyle(fontSize: 11, color: AppColors.muted)),
                    ]),
                    onTap: '${e['key']}'.startsWith('sale:') ? () => showSaleDetail(context, '${e['key']}'.substring(5)) : null,
                  ),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

/// customer-statement-ledger.ts
List<Map<String, dynamic>> customerStatementLedger(double opening, List<Map<String, dynamic>> sales, List<Map<String, dynamic>> payments) {
  final items = <Map<String, dynamic>>[];
  for (final s in sales) {
    if (s['is_deleted'] == true || s['status'] == 'cancelled') continue;
    items.add({'key': 'sale:${s['id']}', 'ts': '${s['created_at']}', 'label': 'Sale #${s['invoice_number']}', 'sub': 'Paid ${toNum(s['paid_amount']).toStringAsFixed(2)} · Due ${toNum(s['due_amount']).toStringAsFixed(2)}', 'debit': toNum(s['total']), 'credit': 0});
    if (toNum(s['paid_amount']) > 0) {
      items.add({'key': 'sale-payment:${s['id']}', 'ts': '${s['created_at']}', 'label': 'Sale payment', 'sub': 'Via ${s['payment_method']}', 'debit': 0, 'credit': toNum(s['paid_amount'])});
    }
  }
  for (final p in payments) {
    if (p['kind'] == 'sale_partial') continue;
    items.add({
      'key': 'payment:${p['id']}', 'ts': '${p['created_at']}', 'label': p['kind'] == 'refund' ? 'Refund' : 'Payment In', 'sub': p['notes'] ?? 'via ${p['method']}',
      'debit': 0, 'credit': p['kind'] == 'payment_in' ? unallocatedPaymentAmount(p) : toNum(p['amount']),
    });
  }
  // stable sort by ts
  final idx = {for (var i = 0; i < items.length; i++) items[i]: i};
  items.sort((a, b) {
    final c = '${a['ts']}'.compareTo('${b['ts']}');
    return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
  });
  var bal = (opening * 100).round();
  for (final it in items) {
    bal += (toNum(it['debit']) * 100).round() - (toNum(it['credit']) * 100).round();
    it['balance'] = bal / 100;
  }
  return items;
}

// ---------------- Orders ----------------
const _orderStatuses = ['pending', 'backorder', 'confirmed', 'preparing', 'delivered', 'cancelled'];

class OrdersTab extends StatefulWidget {
  final void Function(Map<String, dynamic>) onConvert;
  const OrdersTab({super.key, required this.onConvert});
  @override
  State<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<OrdersTab> {
  String status = 'all';

  String _msg(Map<String, dynamic> o) {
    final items = (o['items'] as List? ?? []).map((it) => '• ${it['name']} × ${num2(it['qty'])} = SAR ${(toNum(it['qty']) * toNum(it['price'])).toStringAsFixed(2)}').join('\n');
    return 'Order #${o['order_number']}\n${o['customer_name'] ?? ''}\n$items\nTotal: SAR ${toNum(o['total']).toStringAsFixed(2)}\nStatus: ${o['status']}';
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          for (final s in ['all', ..._orderStatuses])
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoicePill(label: Text(tr(s == 'all' ? 'All statuses' : s)), selected: status == s, onSelected: (_) => setState(() => status = s))),
        ]),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          key: ValueKey(status),
          load: () async {
            var q = db.from('shop_orders').select().eq('is_deleted', false);
            if (status != 'all') q = q.eq('status', status);
            return rows(await q.order('created_at', ascending: false).limit(200));
          },
          builder: (context, data, reload) {
            if (data.isEmpty) return EmptyState('No orders');
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final o in data)
                Card(
                  child: ListTile(
                    title: Text('#${o['order_number']} · ${o['customer_name'] ?? ''}'),
                    subtitle: Text('${(o['items'] as List? ?? []).length} ${tr('items')} · ${fmtDateTime(o['created_at'])}\n${o['customer_address'] ?? ''}'),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(sar(o['total']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Pill(tr('${o['status']}')),
                    ]),
                    onTap: () => _detail(o, reload),
                  ),
                ),
            ]);
          },
        ),
      ),
    ]);
  }

  void _detail(Map<String, dynamic> o, VoidCallback reload) {
    showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        Text('${tr('Order')} #${o['order_number']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        KV('Customer', '${o['customer_name'] ?? ''}'),
        KV('Mobile', '${o['customer_mobile'] ?? ''}'),
        if (o['customer_address'] != null) KV('Address', '${o['customer_address']}'),
        if (o['notes'] != null) KV('Notes', '${o['notes']}'),
        const Divider(),
        for (final it in (o['items'] as List? ?? [])) KV('${it['name']} × ${num2(it['qty'])}', 'SAR ${(toNum(it['qty']) * toNum(it['price'])).toStringAsFixed(2)}'),
        KV('Total', sar(o['total']), bold: true),
        const SizedBox(height: 8),
        Labeled(tr('Status'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, 
          initialValue: o['status']?.toString(),
          decoration: InputDecoration(),
          items: [for (final s in _orderStatuses) DropdownMenuItem(value: s, child: Text(tr(s)))],
          onChanged: (v) async {
            try {
              await db.from('shop_orders').update({'status': v}).eq('id', o['id']);
              toast('Order updated');
              if (c.mounted) Navigator.pop(c);
              reload();
            } catch (e) {
              toastError(e);
            }
          },
        )),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: () {
                Navigator.pop(c);
                widget.onConvert(o);
              },
              icon: const Icon(Lucide.arrowRight),
              label: Text(tr('Convert')),
            ),
          ),
          const SizedBox(width: 8),
          if (o['customer_mobile'] != null)
            OutlinedButton.icon(
              onPressed: () {
                var p = '${o['customer_mobile']}'.replaceAll(RegExp(r'\D'), '');
                if (p.startsWith('05')) p = '966${p.substring(1)}';
                launchUrl(Uri.parse('https://wa.me/$p?text=${Uri.encodeComponent(_msg(o))}'), mode: LaunchMode.externalApplication);
              },
              icon: const Icon(Lucide.messageCircle),
              label: const Text('WhatsApp'),
            ),
          if (AppSession.instance.access!.isAdmin)
            IconButton(
              icon: const Icon(Lucide.trash2, color: AppColors.danger),
              onPressed: () async {
                if (!await confirm(c, 'Delete order?', danger: true)) return;
                try {
                  await softDelete('shop_orders', '${o['id']}');
                  toast('#${o['order_number']} moved to Recycle Bin');
                  if (c.mounted) Navigator.pop(c);
                  reload();
                } catch (e) {
                  showActionError(e);
                }
              },
            ),
        ]),
      ]),
    );
  }
}

// ---------------- Wholesale expenses ----------------
class WholesaleExpenses extends StatefulWidget {
  final SdPerms sd;
  const WholesaleExpenses({super.key, required this.sd});
  @override
  State<WholesaleExpenses> createState() => _WholesaleExpensesState();
}

class _WholesaleExpensesState extends State<WholesaleExpenses> {
  String range = 'month';
  final _k = GlobalKey<AsyncBodyState>();

  (String?, String?) get _span {
    final t = DateTime.parse(riyadhToday());
    switch (range) {
      case 'today':
        return (ymd(t), ymd(t));
      case 'week':
        return (ymd(t.subtract(const Duration(days: 6))), ymd(t));
      case 'month':
        return (ymd(DateTime(t.year, t.month, 1)), ymd(t));
    }
    return (null, null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(heroTag: null, 
        key: const Key('wexp-add'),
        onPressed: () async {
          if (await expenseForm(context, widget.sd)) _k.currentState?.reload();
        },
        icon: const Icon(Lucide.plus),
        label: Text(tr('Add expense')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 6, children: [
            for (final r in const [['today', 'Today'], ['week', 'This week'], ['month', 'This month'], ['all', 'All']])
              ChoicePill(label: Text(tr(r[1])), selected: range == r[0], onSelected: (_) => setState(() => range = r[0])),
          ]),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            key: _k,
            load: () async {
              final (f0, f1) = _span;
              var q = db.from('wholesale_expenses').select('id,expense_date,category,category_id,amount,payment_method,paid_from,customer_id,bank_account,notes,reference_no,created_by,created_at,customer:pos_customers!wholesale_expenses_customer_id_fkey(name)').eq('is_deleted', false);
              if (f0 != null) q = q.gte('expense_date', f0);
              if (f1 != null) q = q.lte('expense_date', f1);
              return rows(await q.order('expense_date', ascending: false).order('created_at', ascending: false).limit(1000));
            },
            builder: (context, data, reload) {
              final total = data.fold<double>(0, (s, r) => s + toNum(r['amount']));
              final byCat = <String, double>{};
              for (final r in data) {
                byCat['${r['category']}'] = (byCat['${r['category']}'] ?? 0) + toNum(r['amount']);
              }
              return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 90), children: [
                StatTile('Total expense', total, icon: Lucide.receipt),
                if (byCat.isNotEmpty)
                  SectionCard(title: 'By category', child: Column(children: [for (final e in byCat.entries) KV(e.key, sar(e.value))])),
                if (data.isEmpty) EmptyState('No expenses'),
                for (final r in data)
                  Card(
                    child: ListTile(
                      title: Text('${r['category']}'),
                      subtitle: Text('${r['expense_date']} · ${_paidText(r)}${r['notes'] != null ? '\n${r['notes']}' : ''}'),
                      trailing: Text(sar(r['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      onTap: () => _detail(r, reload),
                    ),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }

  String _paidText(Map r) {
    const l = {'cash': 'Cash', 'bank': 'Bank', 'customer': 'Customer'};
    final base = tr(l[r['paid_from']] ?? '${r['paid_from']}');
    if (r['paid_from'] == 'customer' && (r['customer'] as Map?)?['name'] != null) return '$base • ${(r['customer'] as Map)['name']}';
    if (r['paid_from'] == 'bank' && r['bank_account'] != null) return '$base • ${r['bank_account']}';
    return base;
  }

  void _detail(Map<String, dynamic> r, VoidCallback reload) {
    showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        KV('Category', '${r['category']}'),
        KV('Expense date', '${r['expense_date']}'),
        KV('Amount', sar(r['amount']), bold: true),
        KV('Paid from', _paidText(r)),
        if (r['reference_no'] != null) KV('Reference', '${r['reference_no']}'),
        if (r['notes'] != null) KV('Notes', '${r['notes']}'),
        KV('Created', fmtDateTime(r['created_at'])),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(c);
                if (await expenseForm(context, widget.sd, initial: r)) reload();
              },
              icon: const Icon(Lucide.pencil),
              label: Text(tr('Edit')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                if (!await confirm(c, 'Delete this expense?', message: r['paid_from'] == 'customer' ? tr("The customer's due adjustment will be reversed.") : tr('The deduction will be reversed.'), danger: true)) return;
                try {
                  await db.from('wholesale_expenses').update({'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': AppSession.instance.user!.id}).eq('id', r['id']);
                  toast('Expense deleted — balances restored');
                  if (c.mounted) Navigator.pop(c);
                  reload();
                } catch (e) {
                  showActionError(e);
                }
              },
              icon: const Icon(Lucide.trash2),
              label: Text(tr('Delete')),
            ),
          ),
        ]),
      ]),
    );
  }
}
