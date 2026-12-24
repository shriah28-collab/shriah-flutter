// Port of src/routes/_app/shop.tsx (list, summary cards, filters, detail).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../ui/lucide.dart';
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
import 'shop_import.dart';
import '../../core/offline_query.dart';
import '../../ui/offline_bar.dart';
import '../../logic/shop_totals.dart';
import '../../ui/load_state.dart';
import '../../ui/kept_pages.dart';
import '../../data/books.dart';

const _shopTones = [
  Color(0xFFC026D3),
  Color(0xFF0891B2),
  Color(0xFF65A30D),
  Color(0xFF7C3AED),
  Color(0xFFEAB308),
  Color(0xFF0F766E),
  Color(0xFFDB2777),
  Color(0xFF475569),
];

class ShopScreen extends StatefulWidget {
  static String? openEntry;

  /// Set by the + of the bottom bar: the page opens with an empty form.
  static bool openNew = false;
  const ShopScreen({super.key});
  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> with ReloadOnShow {
  @override
  void onShown() => _load().then((_) => _openWanted());

  /// Opens the entry that was tapped in the search.
  Future<void> _openWanted() async {
    if (ShopScreen.openNew && data != null) {
      ShopScreen.openNew = false;
      return _openForm();
    }
    final id = ShopScreen.openEntry;
    ShopScreen.openEntry = null;
    if (id == null || data == null) return;
    try {
      final e = data!.entries.where((x) => '${x['id']}' == id).firstOrNull ?? await db.from('shop_entries').select().eq('id', id).maybeSingle();
      if (e != null && mounted) _detail(e);
    } catch (e) {
      toastError(e);
    }
  }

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
    _load().then((_) => _openWanted());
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
      final need = _need;
      final d = await ShopData.load(viewDays: r.viewDays, from: need);
      if (!mounted) return;
      if (need.compareTo(_need) > 0) return await _load(); // a longer period was chosen meanwhile
      setState(() {
        data = d;
        rules = r;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  /// The first day this page needs: the start of the chosen period, and at least the last 40 days.
  String get _need {
    final b = bounds.from, recent = ymd(DateTime.parse(WorkingDate.instance.date).subtract(const Duration(days: 40)));
    return b.compareTo(recent) < 0 ? b : recent;
  }

  bool _more = false;

  ({String from, String to}) get bounds => rangeBounds(range, WorkingDate.instance.date, customFrom, customTo);

  bool _inRange(String d, ({String from, String to}) b) => (b.from.isEmpty || d.compareTo(b.from) >= 0) && (b.to.isEmpty || d.compareTo(b.to) <= 0);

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
    final r = await showSheet<Map>(
      context,
      (_) => ShopEntryForm(data: data!, editing: editing, editingDelivery: delivery, initialKind: kind),
    );
    if (r?['view'] != null) {
      final e = data!.entries.where((x) => x['id'] == r!['view']).firstOrNull ?? await db.from('shop_entries').select().eq('id', r!['view']).maybeSingle();
      if (e != null && mounted) _detail(e);
    }
    if (r?['saved'] == true) await _load();
  }

  Future<void> _remove(BuildContext popup, Map<String, dynamic> e) async {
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
        await Books.shopEntries.remove(e['id'], reason: reason);
      } else {
        await softDelete('shop_entries', '${e['id']}');
      }
      toast('Moved to Recycle Bin');
      if (popup.mounted) Navigator.pop(popup);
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
    final totalSale = shopSale(e);
    final synced = switch (t) {
      'sale' => toNum(e['cash_sale']) + toNum(e['bank_sale']),
      'purchase' => -toNum(e['purchase_amount']),
      'expense' => -toNum(e['expense_amount']),
      _ => toNum(e['withdraw_amount']),
    };
    Widget money(String k) => SarText(e[k], size: 14);
    showEntryPopup<void>(
      context,
      title: '${t[0].toUpperCase()}${t.substring(1)} Entry',
      children: (c) => [
        PopRow('Date', fmtDate(e['txn_date'])),
        PopRow('Shop', data!.shopName('${e['shop_id']}')),
        PopRow('Cashier', data!.cashierName(e['cashier_id']?.toString()) ?? '—'),
        PopRow('Entered by', null, child: _enteredBy(e)),
        if (t == 'sale') ...[
          PopRow('POS Sale', null, child: money('pos_sale')),
          PopRow('Total Sale', null, child: SarText(totalSale, size: 14)),
          PopRow('Cash Sale', null, child: money('cash_sale')),
          PopRow('Bank Sale', null, child: money('bank_sale')),
          PopRow('Credit Sale', null, child: money('credit_sale')),
          PopRow('Plus / Minus', null, child: SarText(e['difference'], size: 14, sign: true)),
        ],
        if (t == 'purchase') PopRow('Purchase Amount', null, child: money('purchase_amount')),
        if (t == 'expense') PopRow('Expense Amount', null, child: money('expense_amount')),
        if (t == 'withdraw') PopRow('Withdraw Amount', null, child: money('withdraw_amount')),
        if ((e['notes'] ?? '').toString().isNotEmpty) PopRow('Notes', '${e['notes']}'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: tintBox(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Synced to Transactions'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
            const SizedBox(height: 2),
            Text(
              tr(switch (t) {
                'sale' => 'Cash sale → Cash In · Bank sale → Bank balance · Credit → no cash effect',
                'purchase' => 'Recorded as Warehouse Purchase (Cash Out)',
                'expense' => 'Recorded as Shop Expense (Cash Out)',
                _ => 'Recorded as Bank Withdraw (adds to Cash in Hand)',
              }),
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            if (synced != 0) ...[
              const SizedBox(height: 4),
              Row(children: [Text('${tr('Cash effect')}: ', style: const TextStyle(fontSize: 12)), SarText(synced, size: 13.5, sign: true)]),
            ],
          ]),
        ),
        const SizedBox(height: 6),
        AttachmentView(e['attachment_url']?.toString()),
      ],
      actions: (c) => [
        Row(children: [
          Expanded(child: _popupButton(Lucide.history, 'History', () => showEditHistory(context, 'shop_entries', '${e['id']}'))),
          if (canEdit) ...[
            const SizedBox(width: 8),
            Expanded(
              child: _popupButton(Lucide.pencil, 'Edit', () {
                Navigator.pop(c);
                _openForm(editing: e);
              }, key: const Key('entry-edit')),
            ),
          ],
          if (canDelete) ...[
            const SizedBox(width: 8),
            Expanded(child: _popupButton(Lucide.trash2, 'Delete', () => _remove(c, e), key: const Key('entry-delete'), danger: true)),
          ],
        ]),
        if (canShare) ...[const SizedBox(height: 8), _shareButton(() => _shareEntry(e))],
      ],
    );
  }

  Widget _enteredBy(Map<String, dynamic> e) => FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => Text(names.data?['${e['created_by']}'] ?? '—', style: const TextStyle(fontSize: 14)),
      );

  Widget _popupButton(IconData icon, String label, VoidCallback onTap, {Key? key, bool danger = false}) {
    const compact = ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(40, 38)),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap);
    final child = Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 15),
      const SizedBox(width: 7),
      Flexible(child: Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
    ]);
    return danger
        ? FilledButton(key: key, style: compact.merge(solidButton(AppColors.danger)), onPressed: onTap, child: child)
        : OutlinedButton(key: key, style: compact, onPressed: onTap, child: child);
  }

  Widget _shareButton(VoidCallback onTap) => FilledButton.icon(
        style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(46), textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 16, fontWeight: FontWeight.w600)),
        onPressed: onTap,
        icon: const Icon(Lucide.share2, size: 18),
        label: Text(tr('Share as Image')),
      );

  void _shareEntry(Map<String, dynamic> e) {
    final t = '${e['entry_type']}';
    final meta = {
          'sale': ['Sale Entry', AppColors.success],
          'purchase': ['Purchase Entry', const Color(0xFFEA580C)],
          'expense': ['Expense Entry', AppColors.danger],
          'withdraw': ['Withdraw Entry', const Color(0xFF2563EB)],
        }[t] ??
        ['Entry', const Color(0xFF0F172A)];
    final amount = t == 'sale' ? toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']) : shopEntryAmount(e);
    final rowsL = <ShareRow>[ShareRow('Date', fmtDate(e['txn_date']))];
    final created = parseTs(e['created_at']);
    if (created != null) rowsL.add(ShareRow('Time', '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}'));
    ({String label, String amount, String tone})? hl;
    if (t == 'sale') {
      final pos = toNum(e['pos_sale']);
      final total = toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']) - toNum(e['due_receivable']);
      rowsL.addAll([
        ShareRow('Cash Sale', sar(e['cash_sale'])),
        ShareRow('Bank Sale', sar(e['bank_sale'])),
        ShareRow('POS Sale', sar(pos)),
        ShareRow('Credit Sale', sar(e['credit_sale']))
      ]);
      final d = total - pos;
      hl = (
        label: 'Plus / Minus (Total Sale − POS Sale)',
        amount: '${d > 0 ? '+' : (d < 0 ? '−' : '')}${sar(d.abs())}',
        tone: d > 0.001 ? 'positive' : (d < -0.001 ? 'negative' : 'neutral')
      );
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
    showEntryPopup<void>(
      context,
      title: 'Delivery entry',
      children: (c) => [
        PopRow('Date', fmtDate(r['entry_date'])),
        PopRow('Shop', data!.shopName('${r['shop_id']}')),
        PopRow('Entered by', null, child: _enteredBy(r)),
        for (final l in (r['lines'] as List? ?? [])) PopRow('${l['name']}', '${l['count']}', bold: true),
        PopRow('Total Delivery', '${r['total_count']}', bold: true),
        PopRow('Total Amount', null, child: SarText(r['total_amount'], size: 14)),
        if ((r['notes'] ?? '').toString().isNotEmpty) PopRow('Notes', '${r['notes']}'),
        const SizedBox(height: 6),
        AttachmentView(r['attachment_url']?.toString()),
      ],
      actions: (c) => [
        if (canEdit || a.isAdmin) ...[
          Row(children: [
            if (canEdit)
              Expanded(
                child: _popupButton(Lucide.pencil, 'Edit', () {
                  Navigator.pop(c);
                  _openForm(delivery: r);
                }),
              ),
            if (canEdit && a.isAdmin) const SizedBox(width: 8),
            if (a.isAdmin) Expanded(child: _popupButton(Lucide.trash2, 'Delete', () => _removeDelivery(c, r), danger: true)),
          ]),
          const SizedBox(height: 8),
        ],
        _shareButton(() => _shareDelivery(r)),
      ],
    );
  }

  Future<void> _removeDelivery(BuildContext popup, Map<String, dynamic> r) async {
    if (!await confirm(context, 'Delete this delivery entry?',
        message: 'It goes to the Recycle Bin. No other totals are affected.', ok: 'Delete', tone: ConfirmTone.warning, icon: Lucide.recycle)) return;
    try {
      await mustChange(db.from('shop_deliveries').delete().eq('id', r['id']));
      toast('Delivery deleted');
      if (popup.mounted) Navigator.pop(popup);
      await _load();
    } catch (e) {
      toastError(e);
    }
  }

  void _shareDelivery(Map<String, dynamic> r) => shareCardImage(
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
            ShareRow('Date', fmtDate(r['entry_date'])),
            for (final l in (r['lines'] as List? ?? [])) ShareRow('${l['name']}', '${l['count']} deliveries'),
            ShareRow('Total Delivery', '${r['total_count']}'),
            if (r['attachment_url'] != null) const ShareRow('Attachment', 'Yes'),
          ],
          notes: r['notes']?.toString(),
          footerNote: 'Delivery Entry By ShRiAh Group',
          caption: 'Delivery Entry By ShRiAh Group',
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (error != null && data == null) return ErrorView(error!, onRetry: _load);
    if (data == null) return const Loading();
    final d = data!;
    if (d.from.isNotEmpty && rules?.viewDays == null && _need.compareTo(d.from) < 0) {
      // The chosen period starts before what is loaded.
      if (!_more) {
        _more = true;
        _load().whenComplete(() => _more = false);
      }
      return error != null ? ErrorView(error!, onRetry: _load) : const Loading();
    }
    final b = bounds;
    final list = filtered;
    final total = _filterTotal(list);
    final shown = list.take(visible).toList();
    final dlv = filteredDeliveries;
    final label = rangeLabel(range, b);
    final pos = computeShopPositions(d.shops, d.entries, from: b.from.isEmpty ? null : b.from, to: b.to.isEmpty ? null : b.to);

    // Merge deliveries into the list when no type filter is on (same rule as web).
    final items = <Map<String, dynamic>>[
      for (final e in shown) {'t': 'e', 'e': e, 'k': '${e['txn_date']}|${e['created_at'] ?? ''}'}
    ];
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
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 100), children: [
          MissingParts(d.failed, _load),
          Row(children: [
            if (!UiPrefs.instance.aurora) ...[Pill('${tr('Shops')} · ${d.shops.length}'), const Spacer()],
            if (UiPrefs.instance.aurora)
              Expanded(
                child: SegmentTabs(
                  items: const [
                    ['today', 'Today'],
                    ['yesterday', 'Yesterday'],
                    ['week', 'Weekly'],
                    ['month', 'Monthly'],
                    ['custom', 'Custom']
                  ],
                  value: range,
                  keyPrefix: 'range-',
                  onChanged: (v) => setState(() {
                    range = v;
                    visible = 20;
                  }),
                ),
              ),
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              key: const Key('shop-menu'),
              tooltip: tr('Shop actions'),
              position: PopupMenuPosition.under,
              offset: const Offset(0, 6),
              constraints: const BoxConstraints(minWidth: 220, maxWidth: 240),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16), side: BorderSide(color: Color.lerp(AppColors.border, AppColors.primary, .14)!)),
              onSelected: (v) {
                if (v == 'new') _openForm();
                if (v == 'mgmt') goRoute(context, 'shop-management');
                if (v == 'import') showShopImport(context).then((ok) => ok ? _load() : null);
                if (v == 'report') showShopReport(context, d, list, shopFilter, label);
                if (v == 'xlsx') exportShopExcel(d, list, label).catchError((e) => toastError(e));
                if (v == 'pdf') exportShopLedgerPdf(d, list, shopFilter, label).catchError((e) => toastError(e));
                if (v == 'share') shareShopReport(context, d, list, shopFilter, label);
              },
              itemBuilder: (c) => [
                menuItem('new', Lucide.plus, 'New Entry', primary: true),
                const PopupMenuDivider(),
                menuHeading('Shop Tools'),
                menuItem('mgmt', Lucide.store, 'Shop Management'),
                const PopupMenuDivider(),
                menuItem('import', Lucide.fileSpreadsheet, 'Import Sales'),
                menuItem('report', Lucide.chartColumn, 'Generate Report'),
                if (rules?.canExport ?? true) ...[
                  const PopupMenuDivider(),
                  menuItem('xlsx', Lucide.fileDown, 'Export Excel'),
                  menuItem('pdf', Lucide.fileText, 'Export PDF'),
                  menuItem('share', Lucide.share2, 'Share Report'),
                ],
              ],
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border), boxShadow: softShadow()),
                child: Icon(Lucide.ellipsisVertical, size: 20, color: AppColors.foreground),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          if (!UiPrefs.instance.aurora)
            FadeEnd(
                child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final o in const [
                  ['today', 'Today'],
                  ['yesterday', 'Yesterday'],
                  ['week', 'Weekly'],
                  ['month', 'Monthly'],
                  ['custom', 'Custom']
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoicePill(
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
            )),
          if (range == 'custom')
            Row(children: [
              Expanded(child: _dateBtn('From', customFrom, (v) => setState(() => customFrom = v))),
              const SizedBox(width: 8),
              Expanded(child: _dateBtn('To', customTo, (v) => setState(() => customTo = v))),
            ]),
          if (UiPrefs.instance.aurora)
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (var i = 0; i < d.shops.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: AppColors.border),
                  _shopRow(d.shops[i], pos, b),
                ],
              ]),
            )
          else ...[
            const SizedBox(height: 6),
            Text(tr('Per-shop summary').toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.4, color: AppColors.muted)),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.76, // 0.78 left the card a hair too short on some phones (overflow by 0.002 px)
              children: [for (final s in d.shops) _summaryCard(s, pos, b)],
            ),
          ],
          if (shopFilter != 'all')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 5, 6, 5),
                decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: .05),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: AppColors.primary.withValues(alpha: .3))),
                child: Row(children: [
                  Icon(Lucide.store, size: 14, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Flexible(
                      child: Text(d.shopName(shopFilter),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.border)),
                    child: Text(tr(label), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                  const Spacer(),
                  InkWell(
                    key: const Key('clear-shop'),
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => shopFilter = 'all'),
                    child: Padding(padding: const EdgeInsets.all(7), child: Icon(Lucide.x, size: 14, color: AppColors.muted)),
                  ),
                ]),
              ),
            ),
          const SizedBox(height: 12),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Row(children: [
                  Icon(Lucide.wallet, size: 17, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(shopFilter == 'all' ? tr('All Shops · Recent Entries') : '${d.shopName(shopFilter)} · ${tr('Recent Entries')}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                  Text('${list.length}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              Divider(height: 1, color: AppColors.border),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(children: [
                  for (final o in const [
                    ['all', 'All'],
                    ['pos_sale', 'POS Sale'],
                    ['cash_sale', 'Cash Sale'],
                    ['bank_sale', 'Bank Sale'],
                    ['credit_sale', 'Credit Sale'],
                    ['purchase', 'Purchase'],
                    ['expense', 'Expense'],
                    ['withdraw', 'Withdraw'],
                    ['difference', 'Plus/Minus']
                  ])
                    _typePill(o[0], o[1], o[0] == 'all' ? active.isEmpty && !dlvOnly : !dlvOnly && active.contains(o[0]), () {
                      dlvOnly = false;
                      visible = 20;
                      if (o[0] == 'all') {
                        active.clear();
                      } else if (!active.remove(o[0])) {
                        active.add(o[0]);
                      }
                    }),
                  _typePill('delivery', 'Delivery', dlvOnly, () {
                    active.clear();
                    dlvOnly = !dlvOnly;
                  }),
                ]),
              ),
              if (dlvOnly) ...[
                _deliverySummary(dlv, label),
                for (final r in dlv) ...[Divider(height: 1, color: AppColors.border), _deliveryRow(r)],
              ] else ...[
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(16)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(total.label.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
                        Text('${tr(label)} · ${list.length} ${tr(list.length == 1 ? 'entry' : 'entries')}',
                            style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                    SarText(total.value, key: const Key('filter-total'), size: 20, color: total.color),
                  ]),
                ),
                if (list.isEmpty && !(active.isEmpty && dlv.isNotEmpty))
                  Padding(padding: const EdgeInsets.all(24), child: Text(tr('No entries for this filter.'), textAlign: TextAlign.center))
                else
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.border),
                    items[i]['t'] == 'd' ? _deliveryRow(items[i]['d'] as Map<String, dynamic>) : _entryRow(items[i]['e'] as Map<String, dynamic>),
                  ],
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

  Widget _typePill(String k, String label, bool on, VoidCallback change) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: GestureDetector(
          key: Key('type-$k'),
          onTap: () => setState(change),
          child: Container(
            height: 34,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              gradient: on ? primaryGradient() : null,
              color: on ? null : AppColors.card,
              borderRadius: BorderRadius.circular(UiPrefs.instance.aurora ? 13 : 99),
              border: on ? null : Border.all(color: AppColors.border),
              boxShadow: on ? [BoxShadow(color: AppColors.primary.withValues(alpha: .35), blurRadius: 12, spreadRadius: -4, offset: const Offset(0, 4))] : null,
            ),
            child: Text(tr(label), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? Colors.white : AppColors.muted)),
          ),
        ),
      );

  Widget _dateBtn(String label, String v, ValueChanged<String> on) => DateField(label: label, value: v, onChanged: on);

  /// New UI list row (styles.css "NEW UI · Shop page").
  Widget _shopRow(Map<String, dynamic> s, ShopPositions pos, ({String from, String to}) b) {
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
    void toggle() {
      setState(() => shopFilter = selected ? 'all' : id);
      _load();
    }

    if (simple) {
      final bal = t.cashIn - t.simpleExpense;
      return InkWell(
        key: Key('shop-card-$id'),
        onTap: toggle,
        child: Container(
          color: selected ? AppColors.primary.withValues(alpha: .09) : null,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(color: const Color(0x1AF59E0B), borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Lucide.store, size: 15, color: Color(0xFFF59E0B))),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
            ]),
            const SizedBox(height: 10),
            Text(tr('Balance').toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: 1.4, fontWeight: FontWeight.w600, color: AppColors.muted)),
            SarText(bal,
                size: 22,
                sign: true,
                color: bal > 0
                    ? const Color(0xFF10B981)
                    : bal < 0
                        ? const Color(0xFFF43F5E)
                        : AppColors.foreground),
            const SizedBox(height: 8),
            Divider(height: 1, color: AppColors.border.withValues(alpha: .5)),
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Lucide.trendingUp, size: 13, color: Color(0xFF10B981)),
              const SizedBox(width: 3),
              Expanded(child: Text(num2(t.cashIn), style: const TextStyle(fontSize: 13, color: Color(0xFF10B981)))),
              const Icon(Lucide.trendingDown, size: 13, color: Color(0xFFF43F5E)),
              const SizedBox(width: 3),
              Text(num2(t.simpleExpense), style: const TextStyle(fontSize: 13, color: Color(0xFFF43F5E))),
            ]),
            const SizedBox(height: 6),
            Text(last != null ? '${tr('Last activity')} · $last' : tr('No activity'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
      );
    }
    final cashPos = pos.byId[id] ?? 0;
    final expectedBank = bankTot - t.bankWithdraw;
    final small = MediaQuery.sizeOf(context).width < 380;
    Widget chip(String label, double v, bool bank) {
      final zero = v.abs() < 0.005;
      final neg = v < 0;
      final fg = zero
          ? AppColors.muted
          : neg
              ? AppColors.danger
              : bank
                  ? const Color(0xFF0B86A8)
                  : const Color(0xFF0F9F6E);
      final bg = zero
          ? AppColors.soft
          : neg
              ? const Color(0x24F43F5E)
              : bank
                  ? const Color(0x2606B6D4)
                  : const Color(0x2610B981);
      return Container(
        width: small ? 76 : 104, // small phones: keep room for the shop name
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .5, color: fg.withValues(alpha: .8))),
          Text(signedMoney(v, whole: !bank),
              maxLines: 1, style: TextStyle(fontSize: small ? 11.5 : 14, fontWeight: FontWeight.w800, color: neg && bank ? const Color(0xFFF97316) : fg)),
        ]),
      );
    }

    return InkWell(
      key: Key('shop-card-$id'),
      onTap: toggle,
      child: Container(
        color: selected ? AppColors.primary.withValues(alpha: .09) : null,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
              child: Icon(Lucide.store, size: 17, color: AppColors.primary)),
          const SizedBox(width: 8),
          Expanded(
              child: Text('${s['name']}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -.2))),
          if (viewCash) ...[chip('Cash', cashPos, false), const SizedBox(width: 6), chip('Bank', expectedBank, true)],
        ]),
      ),
    );
  }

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
    Widget box(String label, double v, Color pos, Color neg, double size) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: (v >= 0 ? pos : neg).withValues(alpha: .06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: (v >= 0 ? pos : neg).withValues(alpha: .3)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(label).toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w600, color: AppColors.muted)),
            FittedBox(fit: BoxFit.scaleDown, child: Money(v, size: size, decimals: true, color: v >= 0 ? pos : neg)),
          ]),
        );
    return InkWell(
      key: Key('shop-card-$id'),
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        setState(() => shopFilter = selected ? 'all' : id);
        _load();
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary.withValues(alpha: 0.1) : AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? AppColors.primary.withValues(alpha: .7) : AppColors.border.withValues(alpha: .6)),
          boxShadow: softShadow(),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 26,
              height: 26,
              decoration:
                  BoxDecoration(color: simple ? const Color(0x1AF59E0B) : AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
              child: Icon(Lucide.store, size: 14, color: simple ? const Color(0xFFF59E0B) : AppColors.primary),
            ),
            const SizedBox(width: 6),
            Expanded(
                child: Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
            if (selected) Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.primary)),
          ]),
          const Spacer(),
          if (simple) ...[
            Text(tr('Balance').toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w600, color: AppColors.muted)),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Money(t.cashIn - t.simpleExpense,
                    size: 20,
                    color: (t.cashIn - t.simpleExpense) > 0
                        ? const Color(0xFF10B981)
                        : (t.cashIn - t.simpleExpense) < 0
                            ? const Color(0xFFF43F5E)
                            : null)),
            const SizedBox(height: 6),
            Divider(height: 1, color: AppColors.border.withValues(alpha: .5)),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Lucide.trendingUp, size: 12, color: Color(0xFF10B981)),
              Expanded(child: Text(num2(t.cashIn), style: const TextStyle(fontSize: 12, color: Color(0xFF10B981)))),
              const Icon(Lucide.trendingDown, size: 12, color: Color(0xFFF43F5E)),
              Text(num2(t.simpleExpense), style: const TextStyle(fontSize: 12, color: Color(0xFFF43F5E))),
            ]),
          ] else if (viewCash) ...[
            box('Shop Cash Position', cashPos, AppColors.success, const Color(0xFFF43F5E), 17),
            const SizedBox(height: 6),
            box('Expected Bank Balance', expectedBank, const Color(0xFF0D9488), const Color(0xFFF97316), 13),
          ],
          const SizedBox(height: 6),
          Text(last != null ? '${tr('Last activity')} · $last' : tr('No activity'),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
    );
  }

  Widget _entryRow(Map<String, dynamic> e) {
    final t = '${e['entry_type']}';
    final def = t == 'sale' ? toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']) : shopEntryAmount(e);
    final applicable = active.where((f) => ['purchase', 'expense', 'withdraw'].contains(f) ? t == f : t == 'sale').toList();
    final shownAmt = applicable.isNotEmpty ? applicable.fold<double>(0, (s, f) => s + toNum(e[filterField[f]![0]])) : def;
    final (Color tint, Color text, Color edge, Color fill) = switch (t) {
      'sale' => (const Color(0xFF10B981), AppColors.success, const Color(0xFF86EFAC), const Color(0xFFDCFCE7)),
      'purchase' => (const Color(0xFFF59E0B), const Color(0xFFC2410C), const Color(0xFFFDBA74), const Color(0xFFFFEDD5)),
      'expense' => (const Color(0xFFF43F5E), AppColors.danger, const Color(0xFFFCA5A5), const Color(0xFFFEE2E2)),
      _ => (const Color(0xFF0EA5E9), const Color(0xFF1D4ED8), const Color(0xFF93C5FD), const Color(0xFFDBEAFE)),
    };
    final icon = switch (t) {
      'sale' => Lucide.shoppingCart,
      'purchase' => Lucide.package,
      'expense' => Lucide.fileText,
      _ => Lucide.banknote,
    };
    return _row(
      key: Key('entry-${e['id']}'),
      onTap: () => _detail(e),
      icon: icon,
      tint: tint,
      badges: [
        _shopBadge('${e['shop_id']}'),
        _badge(t.toUpperCase(), text, fill, edge),
        if (t == 'sale' && MediaQuery.sizeOf(context).width >= 350)
          Flexible(
              child:
                  _badge(data!.saleCashierLabel(e), const Color(0xFF4338CA), const Color(0xFFE0E7FF), const Color(0xFFC7D2FE), icon: Lucide.user, round: true)),
        if (isOfflinePending(e)) const OfflineTag(),
      ],
      line: '${fmtDate(e['txn_date'])}${(e['notes'] ?? '').toString().isNotEmpty ? ' · ${e['notes']}' : ''}',
      amount: shownAmt,
      under: applicable.isEmpty
          ? null
          : Text(applicable.map((f) => tr(filterField[f]![1])).join(' + ').toUpperCase(),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: .5, color: AppColors.muted)),
    );
  }

  Widget _row(
          {Key? key,
          required VoidCallback onTap,
          required IconData icon,
          required Color tint,
          required List<Widget> badges,
          required String line,
          required dynamic amount,
          Widget? under}) =>
      InkWell(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [
            Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(shape: BoxShape.circle, color: tint.withValues(alpha: .1)),
                child: Icon(icon, size: 16, color: tint)),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  for (var i = 0; i < badges.length; i++) ...[if (i > 0) const SizedBox(width: 4), badges[i]],
                ]),
                const SizedBox(height: 3),
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              SarText(amount, size: 15),
              if (under != null) ...[const SizedBox(height: 2), under],
            ]),
          ]),
        ),
      );

  /// Shop name in its own solid colour. Shares the line with the other badges, so it gives way first.
  Widget _shopBadge(String id) {
    final c = _tone(id);
    return Flexible(child: _badge(data!.shopName(id), c == const Color(0xFFEAB308) ? Colors.black : Colors.white, c, c));
  }

  Widget _badge(String text, Color c, Color fill, Color edge, {IconData? icon, bool round = false}) => Container(
        height: 18,
        constraints: const BoxConstraints(maxWidth: 96),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(round ? 99 : 6), border: Border.all(color: edge)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 10, color: c), const SizedBox(width: 2)],
          Flexible(
              child:
                  Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.1, fontWeight: FontWeight.w600, color: c))),
        ]),
      );

  Widget _deliveryRow(Map<String, dynamic> r) => CustomPaint(
        foregroundPainter: _DashedEdge(AppColors.primary.withValues(alpha: .6)),
        child: ColoredBox(
          color: AppColors.primary.withValues(alpha: .03),
          child: _row(
            onTap: () => _deliveryDetail(r),
            icon: Lucide.bike,
            tint: AppColors.primary,
            badges: [
              _shopBadge('${r['shop_id']}'),
              _badge(tr('Delivery').toUpperCase(), AppColors.primary, AppColors.primary.withValues(alpha: .15), AppColors.primary.withValues(alpha: .3))
            ],
            line: fmtDate(r['entry_date']),
            amount: r['total_amount'],
            under: Text('${r['total_count']} ${tr('deliveries')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
          ),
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
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 8, 0, 0),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      color: AppColors.primary.withValues(alpha: .05),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Total Delivery').toUpperCase(),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1.3, color: AppColors.primary)),
              const SizedBox(height: 2),
              Text('${tr(label)} · ${rowsL.length} ${tr(rowsL.length == 1 ? 'entry' : 'entries')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('$total', style: TextStyle(fontSize: 30, height: 1, fontWeight: FontWeight.w800, color: AppColors.primary)),
            const SizedBox(height: 4),
            Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
              TextSpan(text: '${tr('Amount')} '),
              TextSpan(text: sar(amount), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground))
            ])),
          ]),
        ]),
        if (list.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr('Delivery man wise').toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .6, color: AppColors.muted)),
        ],
        for (var i = 0; i < list.length; i++)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
            child: Column(children: [
              Row(children: [
                InitialCircle(list[i].name, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(
                          child: Text(list[i].name,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                      if (i == 0 && list.length > 1)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0x26F59E0B), borderRadius: BorderRadius.circular(8)),
                          child: Text(tr('Top').toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.warning)),
                        ),
                    ]),
                    Text('${list[i].days.length} ${tr(list[i].days.length == 1 ? 'day' : 'days')} · ${total == 0 ? 0 : (list[i].count * 100 / total).round()}%',
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                Text('${list[i].count}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                  value: list[i].count / max, minHeight: 6, borderRadius: BorderRadius.circular(8), backgroundColor: AppColors.soft, color: AppColors.primary),
            ]),
          ),
        if (rowsL.isEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(tr('No deliveries for this period.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
      ]),
    );
  }

  final _fabKey = GlobalKey();

  /// Tap = new sale. Long press = the web's speed dial (Purchase, Withdraw, Expense) above the button.
  Widget _fab() => HideOnScroll(
        child: GestureDetector(
          key: _fabKey,
          onLongPress: _speedDial,
          child: RoundFab(key: const Key('shop-fab'), icon: Lucide.shoppingCart, tooltip: tr('New sale'), onPressed: () => _openForm(kind: 'sale')),
        ),
      );

  Future<void> _speedDial() async {
    final box = _fabKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    HapticFeedback.mediumImpact();
    final screen = MediaQuery.sizeOf(context);
    final at = box.localToGlobal(Offset.zero);
    final anyFull = data?.shops.any((s) => !isSimpleShop(s)) ?? false;
    final actions = [
      if (anyFull) ('purchase', 'Purchase', Lucide.package, const [Color(0xFF0EA5E9), Color(0xFF4F46E5)]),
      if (anyFull) ('withdraw', 'Withdraw', Lucide.banknote, const [Color(0xFFF59E0B), Color(0xFFEA580C)]),
      ('expense', 'Expense', Lucide.wallet, const [Color(0xFFF43F5E), Color(0xFFDB2777)]),
    ];
    final k = await showDialog<String>(
      context: context,
      useSafeArea: false,
      barrierColor: Colors.black.withValues(alpha: .3),
      builder: (c) => PopupBlur(
        child: Stack(children: [
          Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => Navigator.pop(c))),
          Positioned(
            right: screen.width - at.dx - box.size.width,
            bottom: screen.height - at.dy - box.size.height,
            child: Material(
              type: MaterialType.transparency,
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final x in actions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, right: 3),
                    child: InkWell(
                      key: Key('dial-${x.$1}'),
                      onTap: () => Navigator.pop(c, x.$1),
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration:
                              BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.border)),
                          child: Text(tr(x.$2), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: x.$4)),
                          child: Icon(x.$3, size: 18, color: Colors.white),
                        ),
                      ]),
                    ),
                  ),
                const SizedBox(height: 8),
                RoundFab(icon: Lucide.shoppingCart, tooltip: '', onPressed: () => Navigator.pop(c)),
              ]),
            ),
          ),
        ]),
      ),
    );
    if (k != null && mounted) _openForm(kind: k);
  }
}

/// Dashed line on the left of a delivery row (border-dashed border-l-2).
class _DashedEdge extends CustomPainter {
  final Color color;
  _DashedEdge(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (double y = 2; y < size.height; y += 8) {
      canvas.drawLine(Offset(1, y), Offset(1, y + 5 > size.height ? size.height : y + 5), p);
    }
  }

  @override
  bool shouldRepaint(_DashedEdge old) => old.color != color;
}
