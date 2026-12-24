part of 'wholesale_screen.dart';

// ---------------- Payment and Customer tabs ----------------
class PaymentsTab extends StatelessWidget {
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const PaymentsTab({super.key, required this.sd, required this.onPaymentIn});
  @override
  Widget build(BuildContext context) => CustomersTab(
        sd: sd,
        top: Panel(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Record customer payment'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text(tr('Apply a payment against open dues or as advance.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
                key: const Key('payments-payin'), onPressed: () => onPaymentIn(), icon: const Icon(Lucide.wallet, size: 16), label: Text(tr('Payment In'))),
          ]),
        ),
      );
}

class CustomersTab extends StatefulWidget {
  final SdPerms sd;
  final Widget? top;
  const CustomersTab({super.key, required this.sd, this.top});
  @override
  State<CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<CustomersTab> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '';

  Future<(List<Map<String, dynamic>>, Map<String, double>)> _load() async {
    final r = await Future.wait<dynamic>([
      fetchAllRows(() => db
          .from('pos_customers')
          .select('id,name,phone,alias,opening_due,notes,is_active,created_at,tags')
          .eq('is_active', true)
          .eq('is_deleted', false)
          .order('name')
          .order('id')),
      posDueMap(),
    ]);
    return (rows(r[0]), r[1] as Map<String, double>);
  }

  Future<void> _add() async {
    if (!widget.sd.can('allow_customer_create')) return toast('You do not have permission to add customers', error: true);
    if (await addCustomerDialog(context) != null) _k.currentState?.reload();
  }

  Future<void> _pay([Map<String, dynamic>? c]) async {
    if (await paymentInDialog(context, widget.sd, customer: c)) _k.currentState?.reload();
  }

  Widget _header(List<Map<String, dynamic>> all, Map<String, double> due) {
    final owing = [
      for (final c in all)
        if ((due['${c['id']}'] ?? 0) > 0) due['${c['id']}']!
    ];
    final sum = owing.fold<double>(0, (a, b) => a + b);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.top != null) widget.top!,
      Row(children: [
        Expanded(child: IconStat(Lucide.users, 'Customers', '${all.length}')),
        const SizedBox(width: 8),
        Expanded(child: IconStat(Lucide.circleAlert, 'With due', '${owing.length}', tone: owing.isEmpty ? null : _rose)),
        const SizedBox(width: 8),
        Expanded(child: IconStat(Lucide.wallet, 'Total due', sar(sum), tone: sum > 0 ? _rose : null)),
      ]),
      const SizedBox(height: 12),
      TextField(
          key: const Key('cust-filter'),
          decoration: InputDecoration(hintText: tr('Search by name, phone or alias…')),
          onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child:
                FilledButton.icon(key: const Key('cust-add'), onPressed: _add, icon: const Icon(Lucide.userPlus, size: 16), label: Text(tr('Add customer')))),
        const SizedBox(width: 8),
        Expanded(
            child:
                OutlinedButton.icon(key: const Key('cust-payin'), onPressed: _pay, icon: const Icon(Lucide.wallet, size: 16), label: Text(tr('Payment In')))),
      ]),
      const SizedBox(height: 10),
    ]);
  }

  @override
  Widget build(BuildContext context) => AsyncBody<(List<Map<String, dynamic>>, Map<String, double>)>(
        key: _k,
        load: _load,
        builder: (context, d, reload) {
          final (all, due) = d;
          final list = all.where((c) => q.isEmpty || '${c['name']} ${c['phone'] ?? ''} ${c['alias'] ?? ''}'.toLowerCase().contains(q)).toList();
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 90),
            itemCount: list.isEmpty ? 2 : list.length + 1,
            itemBuilder: (c, i) => i == 0
                ? _header(all, due)
                : list.isEmpty
                    ? Panel(
                        padding: const EdgeInsets.all(36),
                        onTap: _add,
                        child: Text('${tr('No customers match.')} ${tr('Add a new customer')}.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)))
                    : _row(i - 1, list[i - 1], due['${list[i - 1]['id']}'] ?? 0),
          );
        },
      );

  Widget _row(int i, Map<String, dynamic> x, double due) {
    final tags = (x['tags'] as List? ?? []);
    return Panel(
      key: Key('cust-row-$i'),
      padding: const EdgeInsets.all(12),
      onTap: () async {
        await openCustomer(context, x, widget.sd);
        _k.currentState?.reload();
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
            child: Icon(Lucide.users, size: 19, color: AppColors.primary)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
            Text('${x['phone'] ?? '—'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              TonePill('${tr('Due')} SAR ${due.toStringAsFixed(2)}', due > 0 ? _rose : _green),
              if (tags.contains('vip')) const TonePill('VIP', _amber),
              if (tags.contains('blocked')) TonePill(tr('Blocked'), _rose),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Opens the customer pop-up, then whatever was chosen in it.
Future<void> openCustomer(BuildContext context, Map<String, dynamic> customer, SdPerms sd) async {
  final r = await pushSheet<(String, Map<String, dynamic>)>(context, (_) => _CustomerDetails('${customer['id']}', sd));
  if (r == null || !context.mounted) return;
  final (what, c) = r;
  switch (what) {
    case 'pay':
      await paymentInDialog(context, sd, customer: c);
    case 'statement':
      await pushSheet<void>(context, (_) => CustomerStatement(customer: c, sd: sd));
    case 'sale':
      await openPos(context, 'sale', initial: {'partyName': c['name'], 'partyMobile': c['phone'], 'customer': c});
  }
}

const _tags = [('vip', 'VIP', _amber), ('cash', 'Cash Customer', _green), ('credit', 'Credit Customer', Color(0xFF0369A1)), ('blocked', 'Blocked', _rose)];
