part of 'wholesale_screen.dart';

class _ExpenseForm extends StatefulWidget {
  final SdPerms sd;
  final List<Map<String, dynamic>> cats;
  final Map<String, dynamic>? initial;
  const _ExpenseForm(this.sd, this.cats, this.initial);
  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  late final Map<String, dynamic>? old = widget.initial;
  late String date = '${old?['expense_date'] ?? riyadhToday()}';
  late String? catId = old?['category_id']?.toString();
  late String paidFrom = '${old?['paid_from'] ?? 'cash'}';
  late Map<String, dynamic>? cust = old?['customer_id'] == null ? null : {'id': old!['customer_id'], 'name': (old!['customer'] as Map?)?['name'] ?? ''};
  double? due;
  bool saving = false;
  late final amount = TextEditingController(text: old == null ? '' : '${old!['amount']}');
  late final bank = TextEditingController(text: '${old?['bank_account'] ?? ''}');
  late final ref = TextEditingController(text: '${old?['reference_no'] ?? ''}');
  late final notes = TextEditingController(text: '${old?['notes'] ?? ''}');

  @override
  void initState() {
    super.initState();
    _loadDue();
  }

  @override
  void dispose() {
    for (final c in [amount, bank, ref, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadDue() async {
    final id = cust?['id'];
    if (id == null) return;
    try {
      final d = await db.rpc('wh_customer_due', params: {'_customer': id, '_exclude_expense': old?['id']});
      if (id == cust?['id']) safeSet(() => due = toNum(d).toDouble());
    } catch (e) {
      toastError(e);
    }
  }

  double get amt => parseNum(amount.text) ?? 0;

  String? get _custError => paidFrom != 'customer' || cust == null || due == null
      ? null
      : due! <= 0
          ? 'No outstanding due available — this customer currently has no outstanding due to adjust.'
          : amt > due!
              ? "Expense amount cannot exceed the customer's outstanding due (maximum SAR ${due!.toStringAsFixed(2)})."
              : null;

  Future<void> _save() async {
    String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
    final cat = widget.cats.where((c) => '${c['id']}' == catId).firstOrNull;
    final err = !widget.sd.can('allow_expense')
        ? 'You do not have permission to add expenses'
        : old == null && date.compareTo(riyadhToday()) < 0 && !widget.sd.can('allow_backdated')
            ? 'Backdated entries are not allowed for your account'
            : cat == null
                ? 'Select a category'
                : amt <= 0
                    ? 'Enter an amount greater than 0'
                    : paidFrom == 'customer' && cust == null
                        ? 'Select a customer'
                        : paidFrom == 'customer' && due == null
                            ? 'Please wait — loading the customer due'
                            : _custError;
    if (err != null) return toast(err, error: true);
    setState(() => saving = true);
    final payload = {
      'expense_date': date,
      'category_id': cat!['id'],
      'category': '${cat['name']}'.replaceAll(RegExp(r' \(archived\)$'), ''),
      'amount': amt,
      'paid_from': paidFrom,
      'payment_method': paidFrom == 'customer' ? 'other' : paidFrom,
      'customer_id': paidFrom == 'customer' ? cust!['id'] : null,
      'bank_account': paidFrom == 'bank' ? t(bank) : null,
      'reference_no': t(ref),
      'notes': t(notes),
    };
    try {
      if (old == null) {
        await Books.wholesaleExpenses.add({...payload, 'created_by': AppSession.instance.user!.id});
      } else {
        await Books.wholesaleExpenses.change(old!['id'], payload);
      }
      toast(old == null ? 'Expense saved' : 'Expense updated');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
      safeSet(() => saving = false);
    }
  }

  Widget _customer() {
    Widget n(String l, String v, {Color? color}) => Expanded(
            child: Column(children: [
          Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          Text(v, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color))
        ]));
    final e = _custError;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () async {
            final c = await pickCustomer(context, allowAdd: false);
            if (c == null) return;
            safeSet(() {
              cust = c;
              due = null;
            });
            _loadDue();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              if (cust == null) ...[Icon(Lucide.search, size: 16, color: AppColors.muted), const SizedBox(width: 8)],
              Expanded(
                  child: Text(cust == null ? tr('Search customer name or phone') : '${cust!['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: cust == null ? null : FontWeight.w600, color: cust == null ? AppColors.muted : null))),
              if (cust != null) Text(tr('Change'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary)),
            ]),
          ),
        ),
        if (cust != null)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              n('Current due', due == null ? '…' : num2(due)),
              n('Expense', '−${num2(amt)}'),
              n('Due after', due == null ? '…' : num2(due! - amt), color: due != null && due! - amt < 0 ? AppColors.danger : null)
            ]),
          ),
        if (e != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr(e), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.danger))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => SheetDialog(
        title: Text(tr(old == null ? 'Add Wholesale Expense' : 'Edit Wholesale Expense')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Labeled(
                  tr('Expense date'),
                  child: DateField(
                    label: '',
                    value: date,
                    onChanged: (v) {
                      if (old == null && v.compareTo(riyadhToday()) < 0 && !widget.sd.can('allow_backdated')) {
                        return toast('Backdated entries are not allowed for your account', error: true);
                      }
                      setState(() => date = v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                  child: Labeled(tr('Amount (SAR) *'),
                      child: TextField(
                          key: const Key('wexp-amount'),
                          controller: amount,
                          onChanged: (_) => setState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true)))),
            ]),
            Labeled(tr('Category *'),
                child: SelectBox(
                    fieldKey: const Key('wexp-cat'),
                    value: catId,
                    hint: 'Select category',
                    options: [for (final c in widget.cats) ('${c['id']}', '${c['name']}')],
                    onChanged: (v) => setState(() => catId = v))),
            Labeled(tr('Paid from'),
                child: SegmentTabs(items: const [
                  ['cash', 'Cash'],
                  ['bank', 'Bank'],
                  ['customer', 'Customer']
                ], value: paidFrom, onChanged: (v) => setState(() => paidFrom = v), keyPrefix: 'wexp-from-')),
            if (paidFrom == 'bank')
              Labeled(tr('Bank account'), child: TextField(controller: bank, decoration: InputDecoration(hintText: tr('Optional, e.g. Al Rajhi ****1234')))),
            if (paidFrom == 'customer') _customer(),
            Labeled(tr('Reference / Voucher no.'), child: TextField(controller: ref, decoration: InputDecoration(hintText: tr('Optional')))),
            Labeled(tr('Note / Description'),
                child: TextField(controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Optional')))),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(
              key: const Key('wexp-save'),
              onPressed: saving || _custError != null ? null : _save,
              child: Text(tr(saving
                  ? 'Saving…'
                  : old == null
                      ? 'Save expense'
                      : 'Save changes'))),
        ],
      );
}

/// SalesDeliveryDashboard (store-admin.tsx) — quick actions, today's counts, recent entries.
class _SdDashboard extends StatelessWidget {
  final VoidCallback onSale, onPurchase, onProducts;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  final void Function(String) onTab;
  final VoidCallback? onExpenses;
  const _SdDashboard(
      {required this.onSale, required this.onPurchase, required this.onPaymentIn, required this.onTab, required this.onProducts, this.onExpenses});

  Future<(Map<String, int>, List<Map<String, dynamic>>)> _load() async {
    final w = WorkingDate.instance.date;
    final start = DateTime.parse('${w}T00:00:00+03:00').toUtc().toIso8601String(), end = DateTime.parse('${w}T23:59:59+03:00').toUtc().toIso8601String();
    final r = await Future.wait<dynamic>([
      db.from('shop_orders').select('id').eq('status', 'pending').eq('is_deleted', false),
      fetchAllRows(() => db.from('shop_sales').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false).order('id')),
      fetchAllRows(() => db.from('shop_purchases').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false).order('id')),
      db.from('shop_sales').select('id,invoice_number,total,created_at,customer_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('shop_purchases').select('id,total,created_at,supplier_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('pos_payments').select('id,amount,created_at,kind,notes').eq('kind', 'payment_in').order('created_at', ascending: false).limit(8),
    ]);
    final items = <Map<String, dynamic>>[
      for (final x in rows(r[3]))
        {'kind': 'Sale', 'title': x['customer_name'] ?? 'Invoice #${x['invoice_number'] ?? ''}', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[4])) {'kind': 'Purchase', 'title': x['supplier_name'] ?? 'Purchase', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[5])) {'kind': 'Payment In', 'title': x['notes'] ?? 'Payment received', 'amount': toNum(x['amount']), 'at': '${x['created_at']}'},
    ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    return ({'pending': (r[0] as List).length, 'sales': (r[1] as List).length, 'purchases': (r[2] as List).length}, items.take(12).toList());
  }

  @override
  Widget build(BuildContext context) => AsyncBody<(Map<String, int>, List<Map<String, dynamic>>)>(
        load: _load,
        builder: (context, d, reload) {
          final (c, recent) = d;
          Widget tile(IconData i, String l, VoidCallback? f, {int? badge, bool primary = false}) => Panel(
              color: primary ? AppColors.primary.withValues(alpha: .06) : null,
              padding: EdgeInsets.zero,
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
              ));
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
                  tile(Lucide.shoppingBag, 'New Sale', onSale, primary: true),
                  tile(Lucide.truck, 'Purchase', onPurchase),
                  tile(Lucide.wallet, 'Payment In', () => onPaymentIn()),
                  tile(Lucide.users, 'Customers', () => onTab('customers')),
                  tile(Lucide.shoppingCart, 'Pending Orders', () => onTab('orders'), badge: c['pending']),
                  tile(Lucide.package, 'Products', onProducts),
                  if (onExpenses != null) tile(Lucide.receipt, 'Expenses', onExpenses),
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
