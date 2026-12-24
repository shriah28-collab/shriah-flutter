// Port of src/routes/_app/sales-return.tsx + components/sales-return-wizard.tsx
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../logic/money.dart';
import '../../ui/widgets.dart';
import 'wh_data.dart';
import '../../core/num_input.dart';

const returnReasons = ['Expired', 'Damaged', 'Wrong Item', 'Customer Changed Mind', 'Other'];
const _settle = {'due_reduction': 'Due reduced', 'cash': 'Cash refund', 'credit': 'Credit'};
const _red = AppColors.danger, _green = AppColors.success, _amber = AppColors.warning;

class SalesReturnScreen extends StatefulWidget {
  const SalesReturnScreen({super.key});
  @override
  State<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends State<SalesReturnScreen> {
  String q = '', range = 'month', settlement = 'all';
  final _k = GlobalKey<AsyncBodyState>();

  String? get _from {
    final n = DateTime.now();
    if (range == 'today') return DateTime(n.year, n.month, n.day).toUtc().toIso8601String();
    if (range == 'week') return n.subtract(const Duration(days: 7)).toUtc().toIso8601String();
    if (range == 'month') return DateTime(n.year, n.month, 1).toUtc().toIso8601String();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!(a.isAdmin || a.isManager || a.hasPage('sales-return'))) return EmptyState("You don't have permission to view sales returns.");
    return Scaffold(
      floatingActionButton: AddFab(
          key: const Key('sr-new'),
          icon: Lucide.undo2,
          label: 'New Sales Return',
          onPressed: () async {
            final sd = await salesDeliveryPerms();
            if (!sd.can('allow_sales_return')) return toast('Sales return is not allowed for your account', error: true);
            if (!context.mounted) return;
            if (await pushSheet<bool>(context, (_) => const SalesReturnWizard()) == true) _k.currentState?.reload();
          }),
      body: AsyncBody<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)>(
        key: _k,
        load: () async {
          final r = await Future.wait<dynamic>([
            fetchAllRows(
                () => db
                    .from('sales_returns')
                    .select(
                        'id,sale_id,return_number,invoice_number,customer_name,customer_mobile,total_qty,return_value,refund_type,refund_amount,reason,processed_by_name,notes,created_at')
                    .order('created_at', ascending: false)
                    .order('id'),
                complete: true),
            fetchAllRows(() => db.from('sales_return_items').select('return_id,name,qty,line_value').order('id'), complete: true),
          ]);
          return (rows(r[0]), rows(r[1]));
        },
        builder: (context, d, reload) {
          final (all, items) = d;
          final from = _from;
          final n = q.toLowerCase();
          final list = all.where((r) {
            if (from != null && '${r['created_at']}'.compareTo(from) < 0) return false;
            if (settlement != 'all' && r['refund_type'] != settlement) return false;
            return n.isEmpty ||
                '${r['invoice_number'] ?? ''} ${r['return_number'] ?? ''} ${r['customer_name'] ?? ''} ${r['customer_mobile'] ?? ''}'.toLowerCase().contains(n);
          }).toList();
          final value = list.fold<double>(0, (s, r) => s + toNum(r['return_value']));
          final qty = list.fold<double>(0, (s, r) => s + toNum(r['total_qty']));
          final ids = list.map((r) => r['id']).toSet();
          final byProd = <String, (double, num)>{}, byCust = <String, (double, num)>{}, byDate = <String, (double, num)>{};
          void add(Map<String, (double, num)> m, String k, dynamic v, dynamic n) => m[k] = ((m[k]?.$1 ?? 0) + toNum(v), (m[k]?.$2 ?? 0) + toNum(n));
          for (final it in items) {
            if (ids.contains(it['return_id'])) add(byProd, '${it['name']}', it['line_value'], it['qty']);
          }
          for (final r in list) {
            add(byCust, or(r['customer_name'], 'Walk-in'), r['return_value'], r['total_qty']);
            add(byDate, ymd(parseTs(r['created_at']) ?? DateTime(2000)), r['return_value'], 1);
          }
          List<(String, double, String)> top(Map<String, (double, num)> m) => [
                for (final e in (m.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1))).take(8))
                  (e.key, e.value.$1, '${num2(e.value.$2)} ${tr('qty')}')
              ];
          final dates = [
            for (final e in (byDate.entries.toList()..sort((a, b) => b.key.compareTo(a.key))).take(14))
              (DateFormat('EEE, MMM d').format(DateTime.parse(e.key)), e.value.$1, '${e.value.$2} ${tr('returns')}')
          ];
          Widget stat(IconData i, String l, Widget v, String sub) => Expanded(
                child: Panel(
                  margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(i, size: 13, color: AppColors.muted),
                      const SizedBox(width: 4),
                      Expanded(child: Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .3, color: AppColors.muted))),
                    ]),
                    const SizedBox(height: 4),
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: v),
                    Text(tr(sub), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
              );
          Widget box(IconData i, String title, List<(String, double, String)> l) => Panel(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(i, size: 14, color: AppColors.muted),
                    const SizedBox(width: 6),
                    Text(tr(title).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted))
                  ]),
                  const SizedBox(height: 6),
                  if (l.isEmpty) Text(tr('No data'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  for (final (i, x) in l.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: i == l.length - 1 ? null : BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
                      child: Row(children: [
                        Expanded(child: Text(x.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(sar(x.$2), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                          Text(x.$3, style: TextStyle(fontSize: 12, color: AppColors.muted))
                        ]),
                      ]),
                    ),
                ]),
              );
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
            if (!UiPrefs.instance.aurora)
              Row(children: [
                const Icon(Lucide.undo2, size: 19, color: _red),
                const SizedBox(width: 8),
                Text(tr('Sales Return'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 20, fontWeight: FontWeight.w700))
              ]),
            if (!UiPrefs.instance.aurora)
              Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 10),
                  child: Text(tr('Standalone module for processing and tracking returns.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
            Row(children: [
              stat(Lucide.fileText, 'Total return', Text(sar(value), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  '${list.length} ${tr('returns')}'),
              stat(Lucide.package, 'Total qty', Text(num2(qty), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), 'units returned'),
              stat(Lucide.chartColumn, 'Avg / return',
                  Text(sar(list.isEmpty ? 0 : value / list.length), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), 'per invoice'),
            ]),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              initialValue: range,
              items: [
                for (final r in const [
                  ['today', 'Today'],
                  ['week', 'Last 7 days'],
                  ['month', 'This month'],
                  ['all', 'All time']
                ])
                  DropdownMenuItem(value: r[0], child: Text(tr(r[1])))
              ],
              onChanged: (v) => setState(() => range = v ?? 'month'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              initialValue: settlement,
              items: [
                DropdownMenuItem(value: 'all', child: Text(tr('All settlements'))),
                for (final e in _settle.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))
              ],
              onChanged: (v) => setState(() => settlement = v ?? 'all'),
            ),
            const SizedBox(height: 8),
            TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 19), hintText: tr('Search return #, invoice, customer…')),
                onChanged: (v) => setState(() => q = v.trim())),
            const SizedBox(height: 4),
            box(Lucide.users, 'Top Customers', top(byCust)),
            box(Lucide.package, 'Top Products', top(byProd)),
            box(Lucide.calendar, 'By Date', dates),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                if (list.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr('No returns match the current filters.'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
                for (final (i, r) in list.indexed) ...[
                  if (i > 0) Divider(height: 1, color: AppColors.border),
                  InkWell(
                    onTap: () => showCardPopup(context, (_) => _ReturnDetail(r, items.where((x) => x['return_id'] == r['id']).toList())),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              const Icon(Lucide.fileText, size: 14, color: _red),
                              const SizedBox(width: 6),
                              Flexible(
                                  child: Text(or(r['return_number'], '#${'${r['id']}'.substring(0, 6)}'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _red)))
                            ]),
                            Text('${tr('Original')}: INV-${r['invoice_number'] ?? '—'}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            const SizedBox(height: 2),
                            Text('${or(r['customer_name'], 'Walk-in')}${'${r['customer_mobile'] ?? ''}'.isEmpty ? '' : ' · ${r['customer_mobile']}'}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                            const SizedBox(height: 2),
                            Text('${fmtDateTime(r['created_at'])}${r['processed_by_name'] == null ? '' : ' · ${tr('by')} ${r['processed_by_name']}'}',
                                style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(sar(r['return_value']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _red)),
                          const SizedBox(height: 4),
                          TonePill(tr(_settle[r['refund_type']] ?? '${r['refund_type']}'), AppColors.muted),
                        ]),
                      ]),
                    ),
                  ),
                ],
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

class _ReturnDetail extends StatelessWidget {
  final Map<String, dynamic> r;
  final List<Map<String, dynamic>> items;
  const _ReturnDetail(this.r, this.items);
  @override
  Widget build(BuildContext context) => CardPopup(
        title: Text(or(r['return_number'], tr('Sales Return')), maxLines: 1, overflow: TextOverflow.ellipsis),
        footer: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close'))),
        children: [
          KV('Original invoice', 'INV-${r['invoice_number'] ?? '—'}'),
          KV('Customer', or(r['customer_name'], 'Walk-in')),
          KV('Settlement', tr(_settle[r['refund_type']] ?? '${r['refund_type']}')),
          if (r['reason'] != null) KV('Reason', tr('${r['reason']}')),
          KV('Processed by', or(r['processed_by_name'], '—')),
          KV('Date', fmtDateTime(r['created_at'])),
          BoxCard(title: 'Items', children: [
            for (final it in items) KV('${it['name']} × ${num2(it['qty'])}', sar(it['line_value'])),
            Divider(height: 14, color: AppColors.border),
            KV('Return Value', sar(r['return_value']), bold: true, color: _red),
          ]),
          if ('${r['notes'] ?? ''}'.isNotEmpty) BoxCard(title: 'Notes', soft: true, children: [Text('${r['notes']}', style: const TextStyle(fontSize: 14))]),
        ],
      );
}

class SalesReturnWizard extends StatefulWidget {
  const SalesReturnWizard({super.key});
  @override
  State<SalesReturnWizard> createState() => _SalesReturnWizardState();
}

class _Line {
  final String? productId;
  final String key, name;
  final double sold, already, free, price;
  double qty = 0;
  String reason = '';
  _Line(this.key, this.productId, this.name, this.sold, this.already, this.free, this.price);
  double get value => returnLineValue(sold: sold, already: already, free: free, price: price, qty: qty);
}

class _SalesReturnWizardState extends State<SalesReturnWizard> {
  Map<String, dynamic>? customer, sale;
  List<Map<String, dynamic>> sales = [];
  List<_Line> lines = [];
  PosBalance? balance;
  String refundType = 'due_reduction';
  final notes = TextEditingController();
  bool busy = false;
  double returnedBefore = 0;
  String requestId = uuidV4(); // one return, one number: sending it twice is still one return

  /// Loads for a tap: one at a time, and a failure is said instead of nothing happening.
  Future<void> _run(Future<void> Function() work) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _pickCustomer() => _run(() async {
        final c = await pickCustomer(context, allowAdd: false);
        if (c == null || !mounted) return;
        setState(() {
          customer = c;
          balance = null;
          sales = [];
          sale = null;
          lines = [];
        });
        final r = rows(await db
            .from('shop_sales')
            .select('id,invoice_number,created_at,subtotal,discount,total,paid_amount,due_amount,status,items')
            .eq('customer_id', c['id'])
            .eq('is_deleted', false)
            .not('status', 'in', '(fully_returned,cancelled)')
            .order('created_at', ascending: false)
            .limit(200));
        final b = await fetchCustomerBalance('${c['id']}');
        if (mounted) {
          setState(() {
            sales = r;
            balance = b;
          });
        }
      });

  Future<void> _pickSale(Map<String, dynamic> s) => _run(() async {
        final ret = <String, double>{};
        final before = rows(await db.from('sales_returns').select('return_value').eq('sale_id', s['id']));
        for (final x in rows(await db.from('sale_returned_qty_v').select('item_key,returned_qty').eq('sale_id', s['id']))) {
          ret['${x['item_key']}'] = toNum(x['returned_qty']).toDouble();
        }
        if (!mounted) return;
        setState(() {
          sale = s;
          returnedBefore = sumSar(before.map((x) => x['return_value']));
          requestId = uuidV4();
          lines = [
            for (final it in (s['items'] as List? ?? []))
              _Line('${it['product_id'] ?? it['name']}', it['product_id']?.toString(), '${it['name']}', toNum(it['qty']).toDouble(),
                  ret['${it['product_id'] ?? it['name']}'] ?? 0, toNum(it['free_qty']).toDouble(), toNum(it['price']).toDouble()),
          ];
        });
      });

  double get gross => sumSar(lines.map((l) => l.value));
  double get value => gross <= 0 && totalQty <= 0
      ? 0
      : returnNet(
          gross: gross,
          subtotal: toNum(sale?['subtotal']),
          total: toNum(sale?['total']),
          returnedBefore: returnedBefore,
          lastPieces: lines.every((l) => l.qty + l.already >= l.sold));
  double get totalQty => lines.fold(0, (s, l) => s + l.qty);
  bool get canSubmit => totalQty > 0 && lines.every((l) => l.qty == 0 || (l.qty > 0 && l.qty <= l.sold - l.already && l.reason.isNotEmpty));

  Future<void> _submit() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final items = [
        for (final l in lines.where((l) => l.qty > 0)) {'product_id': l.productId, 'name': l.name, 'qty': l.qty, 'price': l.price, 'reason': l.reason},
      ];
      final tally = <String, double>{};
      for (final l in items) {
        tally['${l['reason']}'] = (tally['${l['reason']}'] ?? 0) + toNum(l['qty']);
      }
      final header = (tally.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      await db.rpc('process_sales_return', params: {
        '_sale_id': sale!['id'],
        '_items': items,
        '_refund_type': refundType,
        '_notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        '_reason': header,
        '_request': requestId
      });
      toast('Sales return recorded');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  int step = 1;

  Widget _who() {
    final c = customer;
    if (c == null) {
      return DottedBox(
        child: InkWell(
          key: const Key('sr-customer'),
          onTap: _pickCustomer,
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              child: Row(children: [
                Icon(Lucide.search, size: 16, color: AppColors.muted),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('Pick a customer…'), style: TextStyle(fontSize: 14, color: AppColors.muted)))
              ])),
        ),
      );
    }
    final due = balance?.currentDue ?? 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: _green.withValues(alpha: .08), borderRadius: BorderRadius.circular(16), border: Border.all(color: _green.withValues(alpha: .45))),
      child: Row(children: [
        const Icon(Lucide.circleCheck, size: 18, color: _green),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            if (balance != null) TonePill('${tr('Due')}: ${sar(due)}', due > 0 ? _red : _green),
          ]),
        ),
        TextButton(onPressed: _pickCustomer, child: Text(tr('Change'))),
      ]),
    );
  }

  List<Widget> _stepOne() =>
      [Text(tr('Select the customer who is returning items.'), style: TextStyle(fontSize: 12, color: AppColors.muted)), const SizedBox(height: 12), _who()];

  List<Widget> _stepTwo() => [
        Text('${tr('Pick the invoice being returned for')} ${customer!['name']}.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 6),
        if (sales.isEmpty)
          Padding(
              padding: const EdgeInsets.all(24),
              child:
                  Text(tr('No returnable invoices for this customer.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
        for (final s in sales)
          Panel(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.all(12),
            borderColor: sale?['id'] == s['id'] ? AppColors.primary : null,
            onTap: () async {
              try {
                await _pickSale(s);
                safeSet(() => step = 3);
              } catch (e) {
                toastError(e);
              }
            },
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('INV-${s['invoice_number']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Text('${fmtDateTime(s['created_at'])} · ${(s['items'] as List? ?? []).length} ${tr('items')}',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  if (s['status'] == 'partially_returned')
                    Padding(padding: const EdgeInsets.only(top: 4), child: TonePill(tr('Partial Return'), _amber, filled: true)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(sar(s['total']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                if (toNum(s['due_amount']) > 0) Text('${tr('Due')} ${sar(s['due_amount'])}', style: const TextStyle(fontSize: 12, color: _red)),
              ]),
            ]),
          ),
      ];

  Widget _lineBox(int i, _Line l) {
    final max = l.sold - l.already;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: i == 0 ? null : BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        Text('${tr('Sold')} ${num2(l.sold)} · ${tr('Returned')} ${num2(l.already)} · ${tr('Available')} ${num2(max)} · ${sar(l.price)}',
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            flex: 10,
            child: Labeled(
              tr('Return Qty'),
              child: TextFormField(
                key: ValueKey('sr-qty-${l.key}-$i'),
                enabled: max > 0,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: numInput,
                decoration: InputDecoration(
                    hintText: '0',
                    enabledBorder: l.qty > max ? OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _red)) : null),
                onChanged: (v) => setState(() => l.qty = parseNum(v) ?? 0),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 14,
            child: Labeled(tr('Reason'),
                child: IgnorePointer(
                    ignoring: l.qty == 0,
                    child: Opacity(
                        opacity: l.qty == 0 ? .5 : 1,
                        child: SelectBox(
                            value: l.reason,
                            hint: 'Reason',
                            options: [for (final r in returnReasons) (r, r)],
                            onChanged: (v) => setState(() => l.reason = v))))),
          ),
        ]),
        if (l.qty > max)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('You can return at most')} ${num2(max)}', style: const TextStyle(fontSize: 12, color: _red)))
        else if (l.qty > 0)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('Line')}: ${sar(l.value)}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
      ]),
    );
  }

  Widget _option(String k, IconData i, Color c, String title, String sub) {
    final on = refundType == k;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => refundType = k),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: on ? AppColors.primary.withValues(alpha: .1) : AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: on ? AppColors.primary : AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 16, color: c),
            const SizedBox(height: 4),
            Text(tr(title), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            Text(tr(sub), style: TextStyle(fontSize: 12, color: AppColors.muted))
          ]),
        ),
      ),
    );
  }

  List<Widget> _stepThree() {
    final oldBal = balance?.currentDue ?? 0;
    final p = returnPreview(oldBalance: oldBal, value: value, saleDue: sale?['due_amount'], cash: refundType == 'cash');
    return [
      Panel(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(alignment: AlignmentDirectional.centerStart, child: const SmallCaps('Returning')),
          Text('${customer!['name']} · INV-${sale!['invoice_number']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          Text('${tr('Current balance')}: ${sar(oldBal)}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      BoxCard(padding: EdgeInsets.zero, children: [for (final (i, l) in lines.indexed) _lineBox(i, l)]),
      const SizedBox(height: 14),
      Align(alignment: AlignmentDirectional.centerStart, child: const SmallCaps('Settlement')),
      const SizedBox(height: 6),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _option('due_reduction', Lucide.wallet, AppColors.primary, 'Adjust Customer Due', 'Reduce outstanding balance'),
          const SizedBox(width: 8),
          _option('cash', Lucide.coins, _green, 'Cash Refund', 'Pay customer immediately'),
        ]),
      ),
      Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.primary.withValues(alpha: .3))),
        child: Column(children: [
          if (gross - value > .004) KV('Discount share', '− ${sar(diffSar(gross, value))}'),
          KV('Return Value', sar(value), bold: true),
          KV('Old Balance', sar(oldBal)),
          KV('New Balance', sar(p.newBalance), bold: true, color: p.newBalance < 0 ? _red : null),
          if (p.cashOut > 0)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                  color: _green.withValues(alpha: .08), borderRadius: BorderRadius.circular(12), border: Border.all(color: _green.withValues(alpha: .4))),
              child: KV('Cash out to customer', sar(p.cashOut), bold: true, color: _green),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Notes (optional)'))),
    ];
  }

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(
            title: Row(children: [
          const Icon(Lucide.undo2, size: 16, color: _red),
          const SizedBox(width: 8),
          Flexible(child: Text(tr('New Sales Return'), maxLines: 1, overflow: TextOverflow.ellipsis)),
          const Spacer(),
          TonePill('${tr('Step')} $step ${tr('of')} 3', AppColors.muted)
        ])),
        body: ListView(
            key: ValueKey(step),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: step == 1
                ? _stepOne()
                : step == 2
                    ? _stepTwo()
                    : _stepThree()),
        bottomNavigationBar: Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: BorderSide(color: AppColors.border))),
          child: Row(children: [
            if (step == 1)
              OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel')))
            else
              OutlinedButton.icon(onPressed: busy ? null : () => setState(() => step--), icon: const Icon(Lucide.arrowLeft, size: 16), label: Text(tr('Back'))),
            const SizedBox(width: 8),
            Expanded(
              child: step == 3
                  ? FilledButton.icon(
                      key: const Key('sr-submit'),
                      onPressed: canSubmit && !busy ? _submit : null,
                      icon: const Icon(Lucide.check, size: 16),
                      label: Text(tr('Confirm Return')))
                  : FilledButton(
                      key: const Key('sr-next'),
                      onPressed: (step == 1 ? customer == null || balance == null : sale == null) ? null : () => setState(() => step++),
                      child: Text(tr(step == 1 ? 'Next' : 'Continue'))),
            ),
          ]),
        ),
      );
}
