part of 'wholesale_screen.dart';

Future<bool> expenseForm(BuildContext context, SdPerms sd, {Map<String, dynamic>? initial}) async {
  final cats = rows(await db.from('wholesale_expense_categories').select('id,name').eq('is_active', true).order('sort_order'));
  if (initial?['category_id'] != null && !cats.any((c) => c['id'] == initial!['category_id'])) {
    cats.add({'id': initial!['category_id'], 'name': '${initial['category']} (archived)'});
  }
  if (!context.mounted) return false;
  var date = '${initial?['expense_date'] ?? riyadhToday()}';
  String? catId = initial?['category_id']?.toString();
  var paidFrom = '${initial?['paid_from'] ?? 'cash'}';
  Map<String, dynamic>? cust = initial?['customer_id'] == null ? null : {'id': initial!['customer_id'], 'name': (initial['customer'] as Map?)?['name'] ?? ''};
  double? custDue;
  final amount = TextEditingController(text: initial == null ? '' : '${initial['amount']}');
  final bank = TextEditingController(text: '${initial?['bank_account'] ?? ''}');
  final ref = TextEditingController(text: '${initial?['reference_no'] ?? ''}');
  final notes = TextEditingController(text: '${initial?['notes'] ?? ''}');
  Future<void> loadDue(void Function(void Function()) set) async {
    if (cust == null) return;
    final d = await db.rpc('wh_customer_due', params: {'_customer': cust!['id'], '_exclude_expense': initial?['id']});
    set(() => custDue = toNum(d).toDouble());
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, set) {
      if (cust != null && custDue == null) loadDue(set);
      return AlertDialog(
        title: Text(tr(initial == null ? 'Add expense' : 'Edit expense')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            OutlinedButton(
              onPressed: () async {
                final x = await pickDate(d, DateTime.parse(date));
                if (x != null) set(() => date = ymd(x));
              },
              child: Text('${tr('Expense date')}: $date'),
            ),
            DropdownButtonFormField<String>(isExpanded: true, 
              key: const Key('wexp-cat'),
              initialValue: catId,
              decoration: InputDecoration(labelText: tr('Category')),
              items: [for (final c in cats) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}'))],
              onChanged: (v) => set(() => catId = v),
            ),
            TextField(key: const Key('wexp-amount'), controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Amount'))),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final p in const [['cash', 'Cash'], ['bank', 'Bank'], ['customer', 'Customer']])
                ChoiceChip(label: Text(tr(p[1])), selected: paidFrom == p[0], onSelected: (_) => set(() => paidFrom = p[0])),
            ]),
            if (paidFrom == 'bank') TextField(controller: bank, decoration: InputDecoration(labelText: tr('Bank account'))),
            if (paidFrom == 'customer')
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(cust == null ? tr('Select customer') : '${cust!['name']}'),
                subtitle: custDue == null ? null : Text('${tr('Outstanding due')}: ${sar(custDue)}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final c = await pickCustomer(d, allowAdd: false);
                  if (c != null) {
                    set(() {
                      cust = c;
                      custDue = null;
                    });
                  }
                },
              ),
            TextField(controller: ref, decoration: InputDecoration(labelText: tr('Reference no'))),
            TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
          FilledButton(
            key: const Key('wexp-save'),
            onPressed: () async {
              try {
                if (!sd.can('allow_expense')) throw Exception('You do not have permission to add expenses');
                if (initial == null && date.compareTo(riyadhToday()) < 0 && !sd.can('allow_backdated')) throw Exception('Backdated entries are not allowed for your account');
                final cat = cats.where((c) => '${c['id']}' == catId).firstOrNull;
                if (cat == null) throw Exception('Select a category');
                final amt = double.tryParse(amount.text) ?? 0;
                if (!(amt > 0)) throw Exception('Enter an amount greater than 0');
                if (paidFrom == 'customer') {
                  if (cust == null) throw Exception('Select a customer');
                  final due = custDue ?? 0;
                  if (due <= 0) throw Exception('No outstanding due available — this customer currently has no outstanding due to adjust.');
                  if (amt > due) throw Exception("Expense amount cannot exceed the customer's outstanding due (maximum SAR ${due.toStringAsFixed(2)}).");
                }
                String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
                final payload = {
                  'expense_date': date, 'category_id': cat['id'], 'category': '${cat['name']}'.replaceAll(RegExp(r' \(archived\)$'), ''), 'amount': amt,
                  'paid_from': paidFrom, 'payment_method': paidFrom == 'customer' ? 'other' : paidFrom,
                  'customer_id': paidFrom == 'customer' ? cust!['id'] : null,
                  'bank_account': paidFrom == 'bank' ? t(bank) : null,
                  'reference_no': t(ref), 'notes': t(notes),
                };
                if (initial == null) {
                  await db.from('wholesale_expenses').insert({...payload, 'created_by': AppSession.instance.user!.id});
                } else {
                  await db.from('wholesale_expenses').update(payload).eq('id', initial['id']);
                }
                toast(initial == null ? 'Expense saved' : 'Expense updated');
                if (d.mounted) Navigator.pop(d, true);
              } catch (e) {
                showActionError(e);
              }
            },
            child: Text(tr('Save')),
          ),
        ],
      );
    }),
  );
  return ok == true;
}


/// SalesDeliveryDashboard (store-admin.tsx) — quick actions, today's counts, recent entries.
class _SdDashboard extends StatelessWidget {
  final VoidCallback onSale, onPurchase, onProducts;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  final void Function(String) onTab;
  final VoidCallback? onExpenses;
  const _SdDashboard({required this.onSale, required this.onPurchase, required this.onPaymentIn, required this.onTab, required this.onProducts, this.onExpenses});

  Future<(Map<String, int>, List<Map<String, dynamic>>)> _load() async {
    final w = WorkingDate.instance.date;
    final start = DateTime.parse('${w}T00:00:00+03:00').toUtc().toIso8601String(), end = DateTime.parse('${w}T23:59:59+03:00').toUtc().toIso8601String();
    final r = await Future.wait<dynamic>([
      db.from('shop_orders').select('id').eq('status', 'pending').eq('is_deleted', false),
      fetchAllRows(() => db.from('shop_sales').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false).order('id')),
      fetchAllRows(() => db.from('shop_purchases').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false).order('id')),
      db.from('shop_sales').select('id,invoice_number,total,created_at,customer_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('shop_purchases').select('id,total,created_at,party_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('pos_payments').select('id,amount,created_at,kind,notes').eq('kind', 'payment_in').order('created_at', ascending: false).limit(8),
    ]);
    final items = <Map<String, dynamic>>[
      for (final x in rows(r[3])) {'kind': 'Sale', 'title': x['customer_name'] ?? 'Invoice #${x['invoice_number'] ?? ''}', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[4])) {'kind': 'Purchase', 'title': x['party_name'] ?? 'Purchase', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[5])) {'kind': 'Payment In', 'title': x['notes'] ?? 'Payment received', 'amount': toNum(x['amount']), 'at': '${x['created_at']}'},
    ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    return ({'pending': (r[0] as List).length, 'sales': (r[1] as List).length, 'purchases': (r[2] as List).length}, items.take(12).toList());
  }

  @override
  Widget build(BuildContext context) => AsyncBody<(Map<String, int>, List<Map<String, dynamic>>)>(
        load: _load,
        builder: (context, d, reload) {
          final (c, recent) = d;
          Widget tile(IconData i, String l, VoidCallback? f, {int? badge, bool primary = false}) => Card(
                color: primary ? AppColors.primary.withValues(alpha: .06) : null,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: f,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Icon(i, color: primary ? AppColors.primary : AppColors.muted),
                      const SizedBox(width: 8),
                      Expanded(child: Text(tr(l), style: const TextStyle(fontWeight: FontWeight.w600))),
                      if ((badge ?? 0) > 0) Badge(label: Text('$badge')),
                    ]),
                  ),
                ),
              );
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.all(12), children: [
              Text(tr('Quick actions'), style: const TextStyle(fontWeight: FontWeight.w700)),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 3,
                children: [
                  tile(Icons.shopping_bag_outlined, 'New Sale', onSale, primary: true),
                  tile(Icons.local_shipping_outlined, 'Purchase', onPurchase),
                  tile(Icons.account_balance_wallet_outlined, 'Payment In', () => onPaymentIn()),
                  tile(Icons.people_outline, 'Customers', () => onTab('customers')),
                  tile(Icons.shopping_cart_outlined, 'Pending Orders', () => onTab('orders'), badge: c['pending']),
                  tile(Icons.inventory_2_outlined, 'Products', onProducts),
                  if (onExpenses != null) tile(Icons.receipt_outlined, 'Expenses', onExpenses),
                ],
              ),
              const SizedBox(height: 8),
              Text(tr("Today's activity"), style: const TextStyle(fontWeight: FontWeight.w700)),
              Row(children: [
                Expanded(child: StatTile('Sales today', c['sales'], money: false)),
                Expanded(child: StatTile('Purchases today', c['purchases'], money: false)),
                Expanded(child: StatTile('Pending orders', c['pending'], money: false)),
              ]),
              const SizedBox(height: 8),
              Text(tr('Recent entries'), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (recent.isEmpty) EmptyState('No recent activity'),
              for (final r in recent)
                ListTile(
                  dense: true,
                  title: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${tr('${r['kind']}')} · ${fmtDateTime(r['at'])}'),
                  trailing: Text(sar(r['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ]),
          );
        },
      );
}
