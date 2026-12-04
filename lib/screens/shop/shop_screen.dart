// Port of src/routes/_app/shop.tsx (list, summary cards, filters, detail).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/share_card.dart';
import '../../ui/widgets.dart';
import '../shell.dart';
import 'shop_data.dart';
import 'shop_export.dart';
import 'shop_form.dart';
import 'shop_report.dart';

const _shopTones = [
  Color(0xFFC026D3), Color(0xFF0891B2), Color(0xFF65A30D), Color(0xFF7C3AED),
  Color(0xFFEAB308), Color(0xFF0F766E), Color(0xFFDB2777), Color(0xFF475569),
];

class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});
  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  final a = AppSession.instance.access!;
  ShopData? data;
  EntryRules? rules;
  Object? error;
  String range = 'month';
  String customFrom = '', customTo = '';
  String shopFilter = 'all';
  final Set<String> active = {};
  bool dlvOnly = false;
  int visible = 20;
  RealtimeChannel? _channel;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    _channel = db
        .channel('shop-entries-live-flutter')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'shop_entries',
          callback: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 1500), _load);
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_channel != null) db.removeChannel(_channel!);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await myEntryRules();
      final d = await ShopData.load(viewDays: r.viewDays);
      if (mounted) setState(() {
        data = d;
        rules = r;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  ({String from, String to}) get bounds => rangeBounds(range, WorkingDate.instance.date, customFrom, customTo);

  bool _inRange(String d, ({String from, String to}) b) =>
      (b.from.isEmpty || d.compareTo(b.from) >= 0) && (b.to.isEmpty || d.compareTo(b.to) <= 0);

  List<Map<String, dynamic>> get filtered {
    final b = bounds;
    final l = data!.entries.where((e) {
      if (shopFilter != 'all' && e['shop_id'] != shopFilter) return false;
      if (!_inRange('${e['txn_date']}', b)) return false;
      if (active.isEmpty) return true;
      return active.any((f) => matchesFilter(e, f));
    }).toList();
    l.sort((x, y) {
      final c = '${y['txn_date']}'.compareTo('${x['txn_date']}');
      if (c != 0) return c;
      return '${y['created_at'] ?? ''}'.compareTo('${x['created_at'] ?? ''}');
    });
    return l;
  }

  List<Map<String, dynamic>> get filteredDeliveries {
    final b = bounds;
    return data!.deliveries.where((r) => (shopFilter == 'all' || r['shop_id'] == shopFilter) && _inRange('${r['entry_date']}', b)).toList();
  }

  ({String label, double value, Color color}) _filterTotal(List<Map<String, dynamic>> list) {
    double sum(String f) => list.fold<double>(0, (s, e) => s + toNum(e[f]));
    if (active.isEmpty) {
      final v = sum('cash_sale') + sum('bank_sale') + sum('credit_sale') + sum('withdraw_amount') - sum('purchase_amount') - sum('expense_amount');
      return (label: tr('Net Total (All Entries)'), value: v, color: v < 0 ? AppColors.danger : AppColors.success);
    }
    final parts = <String>[];
    double value = 0;
    var color = AppColors.foreground;
    for (final f in ['pos_sale', 'cash_sale', 'bank_sale', 'credit_sale', 'purchase', 'expense', 'withdraw', 'difference'].where(active.contains)) {
      final field = filterField[f]![0];
      final v = sum(field);
      parts.add(tr(f == 'difference' ? 'Plus / Minus' : filterField[f]![1]));
      value += v;
      color = switch (f) {
        'cash_sale' => AppColors.success,
        'bank_sale' || 'withdraw' => AppColors.primary,
        'credit_sale' || 'purchase' => AppColors.warning,
        'expense' => AppColors.danger,
        'difference' => v < 0 ? AppColors.danger : AppColors.success,
        _ => AppColors.foreground,
      };
    }
    return (label: '${parts.join(' + ')} ${tr('Total')}', value: value, color: color);
  }

  Color _tone(String shopId) {
    final ids = data!.shops.map((s) => '${s['id']}').toSet().toList()..sort();
    final i = ids.indexOf(shopId);
    return _shopTones[(i < 0 ? 0 : i) % _shopTones.length];
  }

  Future<void> _openForm({Map<String, dynamic>? editing, Map<String, dynamic>? delivery, String? kind}) async {
    final r = await Navigator.of(context).push<Map>(MaterialPageRoute(
      builder: (_) => ShopEntryForm(data: data!, editing: editing, editingDelivery: delivery, initialKind: kind),
    ));
    if (r?['view'] != null) {
      final e = data!.entries.where((x) => x['id'] == r!['view']).firstOrNull;
      if (e != null && mounted) _detail(e);
    }
    if (r?['saved'] == true) await _load();
  }

  Future<void> _remove(Map<String, dynamic> e) async {
    if (!await confirm(context, 'Move entry to Recycle Bin?',
        message: 'Linked transactions will be reversed. You can restore this from the Recycle Bin.', ok: 'Move to Bin', danger: true)) {
      return;
    }
    try {
      if (a.rbaActive) {
        String? reason;
        final er = await myEntryRules(fresh: true);
        if (!er.admin && er.deleteReason) {
          if (!mounted) return;
          reason = await promptText(context, 'Why are you deleting this entry?');
          if (reason == null || reason.trim().length < 3) {
            toast('Please write a reason (at least 3 letters)', error: true);
            return;
          }
        }
        await db.from('shop_entries').update({
          'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': AppSession.instance.user!.id,
          if (reason != null) 'delete_reason': reason,
        }).eq('id', e['id']).eq('is_deleted', false);
      } else {
        await softDelete('shop_entries', '${e['id']}');
      }
      toast('Moved to Recycle Bin');
      if (mounted) Navigator.of(context).pop();
      await _load();
    } catch (err) {
      showActionError(err);
    }
  }

  void _detail(Map<String, dynamic> e) {
    final t = '${e['entry_type']}';
    final canEdit = a.canShopEntry('edit', e);
    final canDelete = a.canShopEntry('delete', e);
    final canShare = a.canShop('shop.$t.share', shopId: '${e['shop_id']}');
    final totalSale = toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']) - toNum(e['due_receivable']);
    final synced = switch (t) {
      'sale' => toNum(e['cash_sale']) + toNum(e['bank_sale']),
      'purchase' => -toNum(e['purchase_amount']),
      'expense' => -toNum(e['expense_amount']),
      _ => toNum(e['withdraw_amount']),
    };
    showSheet(
      context,
      (c) => FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('${tr(t[0].toUpperCase() + t.substring(1))} ${tr('entry')}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          KV('Date', '${e['txn_date']}'),
          KV('Shop', data!.shopName('${e['shop_id']}')),
          KV('Cashier', data!.cashierName(e['cashier_id']?.toString()) ?? '—'),
          KV('Entered by', names.data?['${e['created_by']}'] ?? '—'),
          if (t == 'sale') ...[
            KV('POS Sale', sar(e['pos_sale'])),
            KV('Total Sale', sar(totalSale)),
            KV('Cash Sale', sar(e['cash_sale'])),
            KV('Bank Sale', sar(e['bank_sale'])),
            KV('Credit Sale', sar(e['credit_sale'])),
            KV('Plus / Minus', '${toNum(e['difference']) > 0 ? '+' : ''}${sar(e['difference'])}'),
          ],
          if (t == 'purchase') KV('Purchase Amount', sar(e['purchase_amount'])),
          if (t == 'expense') KV('Expense Amount', sar(e['expense_amount'])),
          if (t == 'withdraw') KV('Withdraw Amount', sar(e['withdraw_amount'])),
          if ((e['notes'] ?? '').toString().isNotEmpty) KV('Notes', '${e['notes']}'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Synced to Transactions'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary)),
              Text(tr(switch (t) {
                'sale' => 'Cash sale → Cash In · Bank sale → Bank balance · Credit → no cash effect',
                'purchase' => 'Recorded as Warehouse Purchase (Cash Out)',
                'expense' => 'Recorded as Shop Expense (Cash Out)',
                _ => 'Recorded as Bank Withdraw (adds to Cash in Hand)',
              }), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              if (synced != 0) Text('${tr('Cash effect')}: ${synced > 0 ? '+' : ''}${sar(synced)}', style: const TextStyle(fontSize: 12)),
            ]),
          ),
          const SizedBox(height: 8),
          AttachmentView(e['attachment_url']?.toString()),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => showEditHistory(context, 'shop_entries', '${e['id']}'), icon: const Icon(Icons.history, size: 18), label: Text(tr('History')))),
            if (canEdit) ...[
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('entry-edit'),
                  onPressed: () {
                    Navigator.pop(c);
                    _openForm(editing: e);
                  },
                  icon: const Icon(Icons.edit, size: 18),
                  label: Text(tr('Edit')),
                ),
              ),
            ],
            if (canDelete) ...[
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('entry-delete'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                  onPressed: () => _remove(e),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(tr('Delete')),
                ),
              ),
            ],
          ]),
          if (canShare) ...[
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: () => _shareEntry(e), icon: const Icon(Icons.share), label: Text(tr('Share as Image'))),
          ],
        ]),
      ),
    );
  }

  void _shareEntry(Map<String, dynamic> e) {
    final t = '${e['entry_type']}';
    final meta = {
      'sale': ['Sale Entry', const Color(0xFF059669)],
      'purchase': ['Purchase Entry', const Color(0xFFEA580C)],
      'expense': ['Expense Entry', const Color(0xFFDC2626)],
      'withdraw': ['Withdraw Entry', const Color(0xFF2563EB)],
    }[t] ?? ['Entry', const Color(0xFF0F172A)];
    final amount = t == 'sale' ? toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']) : shopEntryAmount(e);
    final rowsL = <ShareRow>[ShareRow('Date', '${e['txn_date']}')];
    final created = parseTs(e['created_at']);
    if (created != null) rowsL.add(ShareRow('Time', '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}'));
    ({String label, String amount, String tone})? hl;
    if (t == 'sale') {
      final pos = toNum(e['pos_sale']);
      final total = toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']) - toNum(e['due_receivable']);
      rowsL.addAll([ShareRow('Cash Sale', sar(e['cash_sale'])), ShareRow('Bank Sale', sar(e['bank_sale'])), ShareRow('POS Sale', sar(pos)), ShareRow('Credit Sale', sar(e['credit_sale']))]);
      final d = total - pos;
      hl = (label: 'Plus / Minus (Total Sale − POS Sale)', amount: '${d > 0 ? '+' : (d < 0 ? '−' : '')}${sar(d.abs())}', tone: d > 0.001 ? 'positive' : (d < -0.001 ? 'negative' : 'neutral'));
    }
    if (e['attachment_url'] != null) rowsL.add(const ShareRow('Attachment', 'Yes'));
    shareCardImage(
      context,
      ShareCardData(
        subtitle: '${data!.shopName('${e['shop_id']}')} • Accountant: AhsAN',
        subtitleSecondary: meta[0] as String,
        amount: sar(amount),
        amountLabel: t == 'sale' ? 'Total Sale' : (t == 'purchase' ? 'Purchase Amount' : (t == 'expense' ? 'Expense Amount' : 'Withdraw Amount')),
        date: fmtDate(e['txn_date']),
        badge: meta[0] as String,
        accent: meta[1] as Color,
        rows: rowsL,
        highlight: hl,
        notes: e['notes']?.toString(),
        footerNote: 'Shop Entry By ShRiAh Group',
        caption: 'Shop Entry By ShRiAh Group',
      ),
    );
  }

  void _deliveryDetail(Map<String, dynamic> r) {
    final canEdit = a.isAdmin || r['created_by'] == AppSession.instance.user!.id;
    showSheet(
      context,
      (c) => FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text(tr('Delivery entry'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          KV('Date', '${r['entry_date']}'),
          KV('Shop', data!.shopName('${r['shop_id']}')),
          KV('Entered by', names.data?['${r['created_by']}'] ?? '—'),
          for (final l in (r['lines'] as List? ?? [])) KV('${l['name']}', '${l['count']}'),
          KV('Total Delivery', '${r['total_count']}', bold: true),
          KV('Total Amount', sar(r['total_amount'])),
          if ((r['notes'] ?? '').toString().isNotEmpty) KV('Notes', '${r['notes']}'),
          AttachmentView(r['attachment_url']?.toString()),
          const SizedBox(height: 12),
          Row(children: [
            if (canEdit)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(c);
                    _openForm(delivery: r);
                  },
                  icon: const Icon(Icons.edit),
                  label: Text(tr('Edit')),
                ),
              ),
            if (a.isAdmin) ...[
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                  onPressed: () async {
                    if (!await confirm(c, 'Delete this delivery entry?', message: 'This cannot be undone. No other totals are affected.', ok: 'Delete', danger: true)) return;
                    try {
                      await db.from('shop_deliveries').delete().eq('id', r['id']);
                      toast('Delivery deleted');
                      if (c.mounted) Navigator.pop(c);
                      await _load();
                    } catch (e) {
                      toastError(e);
                    }
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('Delete')),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => shareCardImage(
              context,
              ShareCardData(
                subtitle: '${data!.shopName('${r['shop_id']}')} • Accountant: AhsAN',
                subtitleSecondary: 'Delivery Entry',
                amount: sar(r['total_amount']),
                amountLabel: 'Delivery Amount',
                date: fmtDate(r['entry_date']),
                badge: 'Delivery Entry',
                accent: const Color(0xFF6366F1),
                rows: [
                  ShareRow('Date', '${r['entry_date']}'),
                  for (final l in (r['lines'] as List? ?? [])) ShareRow('${l['name']}', '${l['count']} deliveries'),
                  ShareRow('Total Delivery', '${r['total_count']}'),
                  if (r['attachment_url'] != null) const ShareRow('Attachment', 'Yes'),
                ],
                notes: r['notes']?.toString(),
                footerNote: 'Delivery Entry By ShRiAh Group',
                caption: 'Delivery Entry By ShRiAh Group',
              ),
            ),
            icon: const Icon(Icons.share),
            label: Text(tr('Share as Image')),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (error != null && data == null) return ErrorView(error!, onRetry: _load);
    if (data == null) return const Loading();
    final d = data!;
    final b = bounds;
    final list = filtered;
    final total = _filterTotal(list);
    final shown = list.take(visible).toList();
    final dlv = filteredDeliveries;
    final label = rangeLabel(range, b);
    final pos = computeShopPositions(d.shops, d.entries, from: b.from.isEmpty ? null : b.from, to: b.to.isEmpty ? null : b.to);

    // Merge deliveries into the list when no type filter is on (same rule as web).
    final items = <Map<String, dynamic>>[for (final e in shown) {'t': 'e', 'e': e, 'k': '${e['txn_date']}|${e['created_at'] ?? ''}'}];
    if (active.isEmpty) {
      final truncated = list.length > shown.length;
      final floor = truncated && shown.isNotEmpty ? '${shown.last['txn_date']}|${shown.last['created_at'] ?? ''}' : '';
      for (final r in dlv) {
        final k = '${r['entry_date']}|${r['created_at']}';
        if (floor.isEmpty || k.compareTo(floor) >= 0) items.add({'t': 'd', 'd': r, 'k': k});
      }
      items.sort((x, y) => '${y['k']}'.compareTo('${x['k']}'));
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _fab(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 100), children: [
          Row(children: [
            Pill('${tr('Shops')} · ${d.shops.length}'),
            const Spacer(),
            PopupMenuButton<String>(
              key: const Key('shop-menu'),
              onSelected: (v) {
                if (v == 'new') _openForm();
                if (v == 'mgmt') goRoute(context, 'shop-management');
                if (v == 'report') showShopReport(context, d, list, shopFilter, label);
                if (v == 'xlsx') exportShopExcel(d, list, label).catchError((e) => toastError(e));
                if (v == 'pdf') exportShopLedgerPdf(d, list, shopFilter, label).catchError((e) => toastError(e));
              },
              itemBuilder: (c) => [
                PopupMenuItem(value: 'new', child: Text(tr('New Entry'))),
                PopupMenuItem(value: 'mgmt', child: Text(tr('Shop Management'))),
                if (rules?.canExport ?? true) ...[
                  PopupMenuItem(value: 'report', child: Text(tr('Generate Report'))),
                  PopupMenuItem(value: 'xlsx', child: Text(tr('Export Excel'))),
                  PopupMenuItem(value: 'pdf', child: Text(tr('Export PDF'))),
                ],
              ],
            ),
          ]),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final o in const [['today', 'Today'], ['yesterday', 'Yesterday'], ['week', 'Weekly'], ['month', 'Monthly'], ['custom', 'Custom']])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: Key('range-${o[0]}'),
                    label: Text(tr(o[1])),
                    selected: range == o[0],
                    onSelected: (_) => setState(() {
                      range = o[0];
                      visible = 20;
                    }),
                  ),
                ),
            ]),
          ),
          if (range == 'custom')
            Row(children: [
              Expanded(child: _dateBtn('From', customFrom, (v) => setState(() => customFrom = v))),
              const SizedBox(width: 8),
              Expanded(child: _dateBtn('To', customTo, (v) => setState(() => customTo = v))),
            ]),
          const SizedBox(height: 8),
          Text(tr('Per-shop summary').toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted)),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.95,
            children: [for (final s in d.shops) _summaryCard(s, pos, b)],
          ),
          if (shopFilter != 'all')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: InputChip(
                label: Text('${d.shopName(shopFilter)} · ${tr(label)}'),
                onDeleted: () => setState(() => shopFilter = 'all'),
              ),
            ),
          const SizedBox(height: 12),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined, color: AppColors.primary),
                title: Text(shopFilter == 'all' ? tr('All Shops · Recent Entries') : '${d.shopName(shopFilter)} · ${tr('Recent Entries')}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                trailing: Text('${list.length}'),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(children: [
                  for (final o in const [['all', 'All'], ['pos_sale', 'POS Sale'], ['cash_sale', 'Cash Sale'], ['bank_sale', 'Bank Sale'], ['credit_sale', 'Credit Sale'],
                    ['purchase', 'Purchase'], ['expense', 'Expense'], ['withdraw', 'Withdraw'], ['difference', 'Plus/Minus']])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: FilterChip(
                        key: Key('type-${o[0]}'),
                        label: Text(tr(o[1]), style: const TextStyle(fontSize: 12)),
                        selected: o[0] == 'all' ? active.isEmpty && !dlvOnly : !dlvOnly && active.contains(o[0]),
                        onSelected: (_) => setState(() {
                          dlvOnly = false;
                          visible = 20;
                          if (o[0] == 'all') {
                            active.clear();
                          } else if (!active.remove(o[0])) {
                            active.add(o[0]);
                          }
                        }),
                      ),
                    ),
                  FilterChip(
                    label: Text(tr('Delivery'), style: const TextStyle(fontSize: 12)),
                    selected: dlvOnly,
                    onSelected: (_) => setState(() {
                      active.clear();
                      dlvOnly = !dlvOnly;
                    }),
                  ),
                ]),
              ),
              const Divider(),
              if (dlvOnly) ...[
                _deliverySummary(dlv, label),
                for (final r in dlv) _deliveryRow(r),
              ] else ...[
                Container(
                  color: AppColors.primary.withValues(alpha: 0.05),
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(total.label.toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primary)),
                        Text('${tr(label)} · ${list.length} ${tr(list.length == 1 ? 'entry' : 'entries')}', style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                      ]),
                    ),
                    Text(sar(total.value), key: const Key('filter-total'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: total.color)),
                  ]),
                ),
                if (list.isEmpty && !(active.isEmpty && dlv.isNotEmpty))
                  Padding(padding: const EdgeInsets.all(24), child: Text(tr('No entries for this filter.'), textAlign: TextAlign.center))
                else
                  for (final it in items) it['t'] == 'd' ? _deliveryRow(it['d'] as Map<String, dynamic>) : _entryRow(it['e'] as Map<String, dynamic>),
                if (list.length > shown.length)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: OutlinedButton(
                      onPressed: () => setState(() => visible += 20),
                      child: Text('${tr('Load More')} (${list.length - shown.length} ${tr('remaining')})'),
                    ),
                  ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _dateBtn(String label, String v, ValueChanged<String> on) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FieldLabel(label),
        OutlinedButton(
          onPressed: () async {
            final d = await pickDate(context, v.isEmpty ? DateTime.now() : DateTime.parse(v));
            if (d != null) on(ymd(d));
          },
          child: Text(v.isEmpty ? tr('Pick date') : v),
        ),
      ]);

  Widget _summaryCard(Map<String, dynamic> s, ShopPositions pos, ({String from, String to}) b) {
    final id = '${s['id']}';
    final simple = isSimpleShop(s);
    final t = pos.totalsById[id] ?? ShopTotals();
    String? last;
    double bankTot = 0;
    for (final e in data!.entries) {
      if (e['shop_id'] != id || !_inRange('${e['txn_date']}', b)) continue;
      if (last == null || '${e['txn_date']}'.compareTo(last) > 0) last = '${e['txn_date']}';
      if (!simple) bankTot += toNum(e['bank_sale']);
    }
    final selected = shopFilter == id;
    final viewCash = rules?.viewCash ?? true;
    final cashPos = pos.byId[id] ?? 0;
    final expectedBank = bankTot - t.bankWithdraw;
    return InkWell(
      key: Key('shop-card-$id'),
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        setState(() => shopFilter = selected ? 'all' : id);
        _load();
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.storefront, size: 16, color: simple ? AppColors.warning : AppColors.primary),
            const SizedBox(width: 4),
            Expanded(child: Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
          ]),
          const Spacer(),
          if (simple) ...[
            Text(tr('Balance').toUpperCase(), style: const TextStyle(fontSize: 9, color: AppColors.muted)),
            Text(sar(t.cashIn - t.simpleExpense), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: t.position >= 0 ? AppColors.success : AppColors.danger)),
            const Divider(),
            Row(children: [
              const Icon(Icons.trending_up, size: 12, color: AppColors.success),
              Expanded(child: Text(num2(t.cashIn), style: const TextStyle(fontSize: 11, color: AppColors.success))),
              const Icon(Icons.trending_down, size: 12, color: AppColors.danger),
              Text(num2(t.simpleExpense), style: const TextStyle(fontSize: 11, color: AppColors.danger)),
            ]),
          ] else if (viewCash) ...[
            Text(tr('Shop Cash Position').toUpperCase(), style: const TextStyle(fontSize: 9, color: AppColors.muted)),
            Text('${cashPos > 0 ? '+' : ''}${sar(cashPos)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cashPos >= 0 ? AppColors.success : AppColors.danger)),
            const SizedBox(height: 4),
            Text(tr('Expected Bank Balance').toUpperCase(), style: const TextStyle(fontSize: 9, color: AppColors.muted)),
            Text('${expectedBank > 0 ? '+' : ''}${sar(expectedBank)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: expectedBank >= 0 ? AppColors.primary : AppColors.warning)),
          ],
          const SizedBox(height: 4),
          Text(last != null ? '${tr('Last activity')} · $last' : tr('No activity'), style: const TextStyle(fontSize: 9, color: AppColors.muted)),
        ]),
      ),
    );
  }

  Widget _entryRow(Map<String, dynamic> e) {
    final t = '${e['entry_type']}';
    final def = t == 'sale' ? toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']) : shopEntryAmount(e);
    final applicable = active.where((f) => ['purchase', 'expense', 'withdraw'].contains(f) ? t == f : t == 'sale').toList();
    final shownAmt = applicable.isNotEmpty ? applicable.fold<double>(0, (s, f) => s + toNum(e[filterField[f]![0]])) : def;
    final color = switch (t) {
      'sale' => const Color(0xFF15803D),
      'purchase' => const Color(0xFFC2410C),
      'expense' => const Color(0xFFB91C1C),
      _ => const Color(0xFF1D4ED8),
    };
    final icon = switch (t) {
      'sale' => Icons.shopping_cart_outlined,
      'purchase' => Icons.inventory_2_outlined,
      'expense' => Icons.description_outlined,
      _ => Icons.payments_outlined,
    };
    return InkWell(
      key: Key('entry-${e['id']}'),
      onTap: () => _detail(e),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          CircleAvatar(radius: 18, backgroundColor: color.withValues(alpha: 0.1), child: Icon(icon, size: 18, color: color)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 4, runSpacing: 2, children: [
                _badge(data!.shopName('${e['shop_id']}'), _tone('${e['shop_id']}'), solid: true),
                _badge(t.toUpperCase(), color),
                if (t == 'sale') _badge(data!.saleCashierLabel(e), const Color(0xFF4338CA)),
              ]),
              const SizedBox(height: 2),
              Text('${e['txn_date']}${(e['notes'] ?? '').toString().isNotEmpty ? ' · ${e['notes']}' : ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(sar(shownAmt), style: const TextStyle(fontWeight: FontWeight.w700)),
            if (applicable.isNotEmpty)
              Text(applicable.map((f) => tr(filterField[f]![1])).join(' + ').toUpperCase(), style: const TextStyle(fontSize: 9, color: AppColors.muted)),
          ]),
        ]),
      ),
    );
  }

  Widget _badge(String text, Color c, {bool solid = false}) => Container(
        constraints: const BoxConstraints(maxWidth: 110),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: solid ? c : c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: solid ? Colors.white : c)),
      );

  Widget _deliveryRow(Map<String, dynamic> r) => InkWell(
        onTap: () => _deliveryDetail(r),
        child: Container(
          color: AppColors.primary.withValues(alpha: 0.03),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            const CircleAvatar(radius: 18, child: Icon(Icons.two_wheeler, size: 18)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 4, children: [_badge(data!.shopName('${r['shop_id']}'), _tone('${r['shop_id']}'), solid: true), _badge('DELIVERY', AppColors.primary)]),
                Text('${r['entry_date']}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(sar(r['total_amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${r['total_count']} ${tr('deliveries')}', style: const TextStyle(fontSize: 11, color: AppColors.primary)),
            ]),
          ]),
        ),
      );

  Widget _deliverySummary(List<Map<String, dynamic>> rowsL, String label) {
    final total = rowsL.fold<int>(0, (s, r) => s + toNum(r['total_count']).toInt());
    final amount = rowsL.fold<double>(0, (s, r) => s + toNum(r['total_amount']));
    final byMan = <String, ({String name, int count, Set<String> days})>{};
    for (final r in rowsL) {
      for (final l in (r['lines'] as List? ?? [])) {
        final k = '${l['name']}'.trim().toLowerCase();
        final cur = byMan[k] ?? (name: '${l['name']}', count: 0, days: <String>{});
        cur.days.add('${r['entry_date']}');
        byMan[k] = (name: cur.name, count: cur.count + toNum(l['count']).toInt(), days: cur.days);
      }
    }
    final list = byMan.values.toList()..sort((x, y) => y.count - x.count);
    final max = list.isEmpty ? 1 : (list.first.count == 0 ? 1 : list.first.count);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${tr('Total Delivery')}\n${tr(label)} · ${rowsL.length} ${tr(rowsL.length == 1 ? 'entry' : 'entries')}', style: const TextStyle(fontSize: 11))),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('$total', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.primary)),
            Text('${tr('Amount')} ${sar(amount)}', style: const TextStyle(fontSize: 11)),
          ]),
        ]),
        for (var i = 0; i < list.length; i++)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(children: [
                Row(children: [
                  CircleAvatar(radius: 16, child: Text(list[i].name.trim().isEmpty ? '?' : list[i].name.trim()[0].toUpperCase())),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('${list[i].name}${i == 0 && list.length > 1 ? '  ★ ${tr('Top')}' : ''}\n${list[i].days.length} ${tr(list[i].days.length == 1 ? 'day' : 'days')} · ${total == 0 ? 0 : (list[i].count * 100 / total).round()}%',
                        style: const TextStyle(fontSize: 12)),
                  ),
                  Text('${list[i].count}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                ]),
                const SizedBox(height: 4),
                LinearProgressIndicator(value: list[i].count / max, minHeight: 5, borderRadius: BorderRadius.circular(4)),
              ]),
            ),
          ),
        if (rowsL.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(tr('No deliveries for this period.'), textAlign: TextAlign.center)),
      ]),
    );
  }

  Widget _fab() {
    final shops = data?.shops ?? [];
    final anyFull = shops.any((s) => !isSimpleShop(s));
    return FloatingActionButton.extended(heroTag: null, 
      key: const Key('shop-fab'),
      onPressed: () => _openForm(kind: 'sale'),
      icon: const Icon(Icons.add),
      label: Text(tr('Sale')),
    ).let((fab) => GestureDetector(
          onLongPress: () async {
            final k = await showModalBottomSheet<String>(
              context: context,
              builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (anyFull) ListTile(leading: const Icon(Icons.inventory_2_outlined), title: Text(tr('Purchase')), onTap: () => Navigator.pop(c, 'purchase')),
                  if (anyFull) ListTile(leading: const Icon(Icons.payments_outlined), title: Text(tr('Withdraw')), onTap: () => Navigator.pop(c, 'withdraw')),
                  ListTile(leading: const Icon(Icons.account_balance_wallet_outlined), title: Text(tr('Expense')), onTap: () => Navigator.pop(c, 'expense')),
                ]),
              ),
            );
            if (k != null) _openForm(kind: k);
          },
          child: fab,
        ));
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
