// New / edit shop entry + delivery entry (the bottom sheet form of src/routes/_app/shop.tsx).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/widgets.dart';
import 'shop_data.dart';
import '../../core/log.dart';
import '../../core/num_input.dart';
import '../../logic/shop_totals.dart';
import '../../data/books.dart';

const _draftKey = 'shop_entry_draft_v1';
const lastShopKey = 'shop_last_shop_v1';

class ShopEntryForm extends StatefulWidget {
  final ShopData data;
  final Map<String, dynamic>? editing;
  final Map<String, dynamic>? editingDelivery;
  final String? initialKind;
  const ShopEntryForm({super.key, required this.data, this.editing, this.editingDelivery, this.initialKind});

  @override
  State<ShopEntryForm> createState() => _ShopEntryFormState();
}

class _ShopEntryFormState extends State<ShopEntryForm> {
  final a = AppSession.instance.access!;
  late String kind;
  bool delivery = false;
  String? _autoCashierShop;
  late String date;
  String shopId = '';
  String cashierId = '';
  final pos = TextEditingController(), cash = TextEditingController(), bank = TextEditingController(), credit = TextEditingController();
  final due = TextEditingController(), purchase = TextEditingController(), expense = TextEditingController(), withdraw = TextEditingController();
  final notes = TextEditingController(), dlvAmount = TextEditingController();
  final Map<String, TextEditingController> dlvCounts = {};
  List<Map<String, dynamic>> men = [];
  bool menLoading = false;
  String? notesError;
  PickedFile? file;
  String? attachmentUrl;
  bool busy = false;

  Map<String, dynamic>? get editing => widget.editing;
  Map<String, dynamic>? get editingDlv => widget.editingDelivery;
  List<Map<String, dynamic>> get shops => widget.data.shops.where((s) => s['status'] != 'archived' || s['id'] == shopId).toList();
  Map<String, dynamic>? get currentShop => widget.data.shop(shopId);
  bool get simpleMode => isSimpleShop(currentShop);
  bool canKind(String k, String sid) => a.canShop('shop.$k.create', shopId: sid);

  List<Map<String, dynamic>> get filteredCashiers => widget.data.cashiers
      .where((c) =>
          c['shop_id'] == shopId &&
          (editing != null || !a.rbaActive || a.canShop('shop.$kind.create', shopId: shopId, cashierId: '${c['id']}', checkCashier: true)))
      .toList();

  double n(TextEditingController c) => parseNum(c.text.trim()) ?? 0;
  Map<String, double> get _sale => {'pos_sale': n(pos), 'cash_sale': n(cash), 'bank_sale': n(bank), 'credit_sale': n(credit), 'due_receivable': n(due)};
  double get totalSale => shopSale(_sale);
  double get difference => shopPlusMinus(_sale);

  // Shop's running customer baki = opening credit + all credit sales − all due received (saved entries). Same RPC as the web.
  final Map<String, Future<double?>> _creditBal = {};
  Future<double?> creditBalance(String sid) => _creditBal[sid] ??= () async {
        try {
          return toNum(await db.rpc('shop_credit_balance', params: {'_shop': sid})).toDouble();
        } catch (e, st) {
          logError('shop credit balance', e, st);
          return null;
        }
      }();

  @override
  void initState() {
    super.initState();
    date = WorkingDate.instance.date;
    kind = widget.initialKind ?? 'sale';
    final e = editing;
    final d = editingDlv;
    if (e != null) {
      kind = '${e['entry_type']}';
      date = '${e['txn_date']}';
      shopId = '${e['shop_id']}';
      cashierId = '${e['cashier_id'] ?? ''}';
      String s(dynamic v) => toNum(v) == 0 ? '' : '$v';
      pos.text = s(e['pos_sale']);
      cash.text = s(e['cash_sale']);
      bank.text = s(e['bank_sale']);
      credit.text = s(e['credit_sale']);
      due.text = s(e['due_receivable']);
      purchase.text = s(e['purchase_amount']);
      expense.text = s(e['expense_amount']);
      withdraw.text = s(e['withdraw_amount']);
      notes.text = '${e['notes'] ?? ''}';
      attachmentUrl = e['attachment_url']?.toString();
    } else if (d != null) {
      delivery = true;
      shopId = '${d['shop_id']}';
      date = '${d['entry_date']}';
      for (final l in (d['lines'] as List? ?? [])) {
        dlvCounts['${l['man_id']}'] = TextEditingController(text: '${l['count']}');
      }
      dlvAmount.text = toNum(d['total_amount']) == 0 ? '' : '${d['total_amount']}';
      notes.text = '${d['notes'] ?? ''}';
      attachmentUrl = d['attachment_url']?.toString();
    } else {
      _loadDraft();
    }
    if (shopId.isEmpty && shops.isNotEmpty) shopId = '${shops.first['id']}';
    for (final c in [pos, cash, bank, credit, due, purchase, expense, withdraw, notes]) {
      c.addListener(_changed);
    }
    _afterShopChange();
  }

  Future<void> _loadDraft() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_draftKey);
    if (raw == null) {
      final last = p.getString(lastShopKey);
      if (last != null && widget.data.shop(last) != null) safeSet(() => shopId = last);
      _afterShopChange();
      return;
    }
    try {
      final d = jsonDecode(raw) as Map;
      safeSet(() {
        if (widget.initialKind == null && d['kind'] != null) kind = '${d['kind']}';
        if (d['shopId'] != null && widget.data.shop('${d['shopId']}') != null) shopId = '${d['shopId']}';
        cashierId = '${d['cashierId'] ?? ''}';
        pos.text = '${d['pos'] ?? ''}';
        cash.text = '${d['cashSale'] ?? ''}';
        bank.text = '${d['bankSale'] ?? ''}';
        credit.text = '${d['creditSale'] ?? ''}';
        purchase.text = '${d['purchaseAmt'] ?? ''}';
        expense.text = '${d['expenseAmt'] ?? ''}';
        withdraw.text = '${d['withdrawAmt'] ?? ''}';
        notes.text = '${d['notes'] ?? ''}';
      });
    } catch (e, st) {
      logError('shop_form:134', e, st);
    }
    _afterShopChange();
  }

  void _changed() {
    setState(() {});
    if (editing != null || editingDlv != null) return;
    SharedPreferences.getInstance().then((p) => p.setString(
        _draftKey,
        jsonEncode({
          'kind': kind,
          'date': date,
          'shopId': shopId,
          'cashierId': cashierId,
          'pos': pos.text,
          'cashSale': cash.text,
          'bankSale': bank.text,
          'creditSale': credit.text,
          'purchaseAmt': purchase.text,
          'expenseAmt': expense.text,
          'withdrawAmt': withdraw.text,
          'notes': notes.text,
        })));
  }

  void _afterShopChange() {
    if (!mounted) return;
    setState(() {
      if (simpleMode && kind != 'sale' && kind != 'expense') kind = 'sale';
      if (editing == null && shopId.isNotEmpty && a.rbaActive && !canKind(kind, shopId)) {
        final first = ['sale', 'expense', 'purchase', 'withdraw'].where((k) => canKind(k, shopId)).firstOrNull;
        if (first != null) kind = first;
      }
      if (cashierId.isNotEmpty && !filteredCashiers.any((c) => c['id'] == cashierId)) cashierId = '';
      // New entry: pre-select the shop's cashier (the most-used one when there are several), once per shop, so it can still be changed.
      final cashiers = filteredCashiers;
      if (editing == null && editingDlv == null && shopId.isNotEmpty && cashiers.isNotEmpty && _autoCashierShop != shopId) {
        _autoCashierShop = shopId;
        if (cashierId.isEmpty) {
          final used = <String, int>{};
          for (final e in widget.data.entries) {
            if (e['shop_id'] == shopId && e['cashier_id'] != null) used.update('${e['cashier_id']}', (n) => n + 1, ifAbsent: () => 1);
          }
          var best = cashiers.first;
          for (final c in cashiers) {
            if ((used['${c['id']}'] ?? 0) > (used['${best['id']}'] ?? 0)) best = c;
          }
          cashierId = '${best['id']}';
        }
      }
    });
    _loadMen();
  }

  Future<void> _loadMen() async {
    if (shopId.isEmpty) return;
    setState(() => menLoading = true);
    try {
      final m = await deliveryMen(shopId);
      if (mounted) setState(() => men = m);
    } catch (e, st) {
      logError('shop_form:170', e, st);
    }
    if (mounted) setState(() => menLoading = false);
  }

  bool get canDelivery => shopId.isNotEmpty && (a.isAdmin || ['sale', 'expense', 'purchase', 'withdraw'].any((k) => canKind(k, shopId)));

  Future<void> _clearDraft() async => (await SharedPreferences.getInstance()).remove(_draftKey);

  // ---------- duplicate detection (same rules as web) ----------
  List<Map<String, dynamic>>? _sameDay;

  /// That day's entries as they are now: also what somebody else saved a minute ago, and old days the page did not load.
  Future<void> _readSameDay() async {
    try {
      _sameDay = rows(await db.from('shop_entries').select().eq('is_deleted', false).eq('txn_date', date));
    } catch (e, st) {
      _sameDay = null;
      logError('shop-form:same-day', e, st);
    }
  }

  ({String kind, String id, String label, Map<String, String?> details})? _findDuplicate() {
    if (shopId.isEmpty) return null;
    final ex = editing?['id'];
    final shopName = widget.data.shopName(shopId);
    final entries = _sameDay ?? widget.data.entries;
    if (kind == 'sale' && cashierId.isNotEmpty) {
      final hit = entries
          .where((e) => e['id'] != ex && e['shop_id'] == shopId && e['txn_date'] == date && e['cashier_id'] == cashierId && e['entry_type'] == 'sale')
          .firstOrNull;
      if (hit != null) {
        final c = widget.data.cashierName(cashierId) ?? '—';
        return (
          kind: 'hard',
          id: '${hit['id']}',
          label: 'Sale · $c · $date',
          details: {'Entry': 'Sale', 'Date': date, 'Shop': shopName, 'Cashier': c, 'Amount': sar(shopEntryAmount(hit))}
        );
      }
    }
    if (kind == 'purchase') {
      final hit = entries.where((e) => e['id'] != ex && e['shop_id'] == shopId && e['txn_date'] == date && e['entry_type'] == 'purchase').firstOrNull;
      if (hit != null) {
        return (
          kind: 'hard',
          id: '${hit['id']}',
          label: 'Purchase · $shopName · $date',
          details: {
            'Entry': 'Purchase',
            'Date': date,
            'Shop': shopName,
            'Cashier': widget.data.cashierName(hit['cashier_id']?.toString()),
            'Amount': sar(hit['purchase_amount'])
          }
        );
      }
    }
    if (kind == 'withdraw' && n(withdraw) > 0) {
      final hit = entries
          .where((e) => e['id'] != ex && e['entry_type'] == 'withdraw' && e['txn_date'] == date && toNum(e['withdraw_amount']) == n(withdraw))
          .firstOrNull;
      if (hit != null) {
        return (
          kind: 'soft',
          id: '${hit['id']}',
          label: 'Withdraw · ${sar(n(withdraw))} · $date',
          details: {'Entry': 'Withdraw', 'Date': date, 'Shop': shopName, 'Amount': sar(n(withdraw))}
        );
      }
    }
    return null;
  }

  Future<void> _logWarning(String type, String action, String? existingId, double? amount) async {
    try {
      final u = AppSession.instance.user!;
      await db.from('entry_warning_log').insert({
        'user_id': u.id,
        'user_name': u.userMetadata?['full_name'] ?? u.email,
        'shop_id': shopId.isEmpty ? null : shopId,
        'shop_name': currentShop?['name'],
        'transaction_type': kind,
        'warning_type': type,
        'action_taken': action,
        'existing_entry_id': existingId,
        'txn_date': date,
        'cashier_id': cashierId.isEmpty ? null : cashierId,
        'amount': amount,
        'meta': {'editing_id': editing?['id']},
      });
    } catch (e, st) {
      logError('shop_form:218', e, st);
    }
  }

  Future<void> _submit() async {
    if (shopId.isEmpty) return toast('Select a shop', error: true);
    if (delivery) return _saveDelivery();
    if (editing == null && !canKind(kind, shopId)) {
      return toast('Permission denied: you are not allowed to create this entry for this shop', error: true);
    }
    if (editing == null && !simpleMode && a.rbaActive && !a.isAdmin && filteredCashiers.isNotEmpty && cashierId.isEmpty) {
      return toast('Select a cashier', error: true);
    }
    if (kind == 'sale' && n(pos) + n(cash) + n(bank) + n(credit) <= 0) return toast('Enter sale amounts', error: true);
    if (kind == 'purchase' && n(purchase) <= 0) return toast('Enter purchase amount', error: true);
    if (kind == 'expense' && n(expense) <= 0) return toast('Enter expense amount', error: true);
    if (kind == 'withdraw' && n(withdraw) <= 0) return toast('Enter withdraw amount', error: true);
    if (['purchase', 'expense', 'withdraw'].contains(kind) && notes.text.trim().isEmpty) {
      setState(() => notesError = tr('Notes is required.'));
      return toast('Notes is required.', error: true);
    }
    await _readSameDay();
    if (!mounted) return;
    final dup = _findDuplicate();
    if (dup != null) {
      final amount = kind == 'withdraw' ? n(withdraw) : (kind == 'sale' ? n(pos) + n(cash) + n(bank) + n(credit) : (kind == 'purchase' ? n(purchase) : 0.0));
      final hardType = dup.kind == 'hard' ? 'Hard Warning' : 'Soft Warning';
      _logWarning(hardType, 'Shown', dup.id, amount);
      final choice = await _duplicateDialog(dup);
      if (choice == 'view') {
        _logWarning(hardType, 'Viewed existing', dup.id, null);
        if (mounted) Navigator.pop(context, {'view': dup.id});
        return;
      }
      if (choice != 'continue') {
        _logWarning(hardType, 'Cancelled', dup.id, null);
        return;
      }
      _logWarning(dup.kind == 'hard' ? (a.isAdmin ? 'Admin Override' : 'Hard Warning') : 'Soft Warning',
          dup.kind == 'hard' && a.isAdmin ? 'Overrode block & saved' : 'Continued save', dup.id, null);
    }
    await _performSave();
  }

  Future<String?> _duplicateDialog(({String kind, String id, String label, Map<String, String?> details}) dup) {
    final hard = dup.kind == 'hard';
    final color = hard ? AppColors.danger : AppColors.warning;
    final type = tr(dup.details['Entry'] ?? 'Entry');
    final details = dup.details.entries.where((e) => e.key != 'Entry' && e.value != null).toList();
    return showSheet<String>(
      context,
      (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: color,
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x33FFFFFF)),
                child: Icon(hard ? Lucide.shieldAlert : Lucide.triangleAlert, size: 20, color: Colors.white)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('⚠ ${(hard ? '${tr('Duplicate')} $type ${tr('Detected')}' : tr('Possible Duplicate Withdraw')).toUpperCase()}',
                    style: const TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 3),
                Text(tr(hard ? 'Verify before creating another entry' : 'Please verify before continuing'),
                    style: const TextStyle(fontSize: 12, color: Color(0xE6FFFFFF))),
              ]),
            ),
            IconButton(
                tooltip: tr('Close'),
                visualDensity: VisualDensity.compact,
                onPressed: () => Navigator.pop(c, 'cancel'),
                icon: const Icon(Lucide.x, size: 17, color: Colors.white)),
          ]),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('A {x} entry already exists for this shop and date.').replaceFirst('{x}', type), style: const TextStyle(fontSize: 14, height: 1.45)),
              const SizedBox(height: 10),
              Text(tr('Creating multiple {x} entries may cause incorrect financial calculations.').replaceFirst('{x}', type),
                  style: TextStyle(fontSize: 14, height: 1.45, color: AppColors.muted)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                    color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(tr('Existing entry').toUpperCase(),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .6, color: AppColors.muted)),
                  for (final e in details)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Row(children: [
                        Text(tr(e.key), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        const SizedBox(width: 12),
                        Expanded(child: Text(e.value!, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                      ]),
                    ),
                ]),
              ),
              if (hard && a.isAdmin)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: .05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.danger.withValues(alpha: .4))),
                  child: Text(tr('Admin override will be recorded in the audit log.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ),
            ]),
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(c).bottom),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), border: Border(top: BorderSide(color: AppColors.border))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton(
                key: const Key('dup-continue'), style: solidButton(color), onPressed: () => Navigator.pop(c, 'continue'), child: Text(tr('Create Anyway'))),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                key: const Key('dup-view'),
                onPressed: () => Navigator.pop(c, 'view'),
                icon: const Icon(Lucide.eye, size: 16),
                label: Text(tr('View Existing'))),
            const SizedBox(height: 8),
            OutlinedButton(key: const Key('dup-cancel'), onPressed: () => Navigator.pop(c, 'cancel'), child: Text(tr('Cancel'))),
          ]),
        ),
      ]),
    );
  }

  Future<void> _performSave() async {
    setState(() => busy = true);
    try {
      var url = attachmentUrl;
      if (file != null) url = await uploadAttachment(file!, 'shop');
      final payload = {
        'txn_date': date,
        'shop_id': shopId,
        'cashier_id': cashierId.isEmpty ? null : cashierId,
        'entry_type': kind,
        'pos_sale': kind == 'sale' ? n(pos) : 0,
        'cash_sale': kind == 'sale' ? n(cash) : 0,
        'bank_sale': kind == 'sale' ? n(bank) : 0,
        'credit_sale': kind == 'sale' ? n(credit) : 0,
        'due_receivable': kind == 'sale' ? n(due) : 0,
        'difference': kind == 'sale' ? difference : 0,
        'purchase_amount': kind == 'purchase' ? n(purchase) : 0,
        'expense_amount': kind == 'expense' ? n(expense) : 0,
        'withdraw_amount': kind == 'withdraw' ? n(withdraw) : 0,
        'notes': notes.text.isEmpty ? null : notes.text,
        'attachment_url': url,
      };
      if (editing != null) {
        await Books.shopEntries.changeGet(editing!['id'], payload);
      } else {
        await Books.shopEntries.addGet({...payload, 'created_by': AppSession.instance.user!.id});
      }
      toast(editing != null ? 'Updated' : 'Saved');
      (await SharedPreferences.getInstance()).setString(lastShopKey, shopId);
      await _clearDraft();
      if (mounted) Navigator.pop(context, {'saved': true});
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  List<({String id, String name})> get _dlvRows {
    final known = men.map((m) => '${m['id']}').toSet();
    final legacy = [
      for (final l in (editingDlv?['lines'] as List? ?? []))
        if (!known.contains('${l['man_id']}')) (id: '${l['man_id']}', name: '${l['name']}')
    ];
    return [for (final m in men) (id: '${m['id']}', name: '${m['name']}'), ...legacy];
  }

  TextEditingController _cnt(String id) => dlvCounts.putIfAbsent(id, () => TextEditingController()..addListener(() => setState(() {})));

  Future<void> _saveDelivery() async {
    final lines = [
      for (final r in _dlvRows)
        if ((int.tryParse(_cnt(r.id).text) ?? 0) > 0 && r.name.isNotEmpty) {'man_id': r.id, 'name': r.name, 'count': int.parse(_cnt(r.id).text)},
    ];
    final total = lines.fold<int>(0, (s, l) => s + (l['count'] as int));
    if (total <= 0) return toast('Enter delivery count for at least one delivery man', error: true);
    setState(() => busy = true);
    try {
      var url = editingDlv?['attachment_url']?.toString();
      if (file != null) url = await uploadAttachment(file!, 'delivery');
      final payload = {
        'shop_id': shopId,
        'entry_date': date,
        'lines': lines,
        'total_count': total,
        'total_amount': n(dlvAmount),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'attachment_url': url,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (editingDlv != null) {
        await mustChange(db.from('shop_deliveries').update(payload).eq('id', editingDlv!['id']));
      } else {
        await db.from('shop_deliveries').insert({...payload, 'created_by': AppSession.instance.user!.id});
      }
      toast(editingDlv != null ? 'Delivery updated' : 'Delivery saved');
      if (mounted) Navigator.pop(context, {'saved': true});
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _deleteDelivery() async {
    if (!await confirm(context, 'Delete this delivery entry?',
        message: 'It goes to the Recycle Bin. No other totals are affected.', ok: 'Delete', tone: ConfirmTone.warning, icon: Lucide.recycle)) return;
    try {
      await mustChange(db.from('shop_deliveries').delete().eq('id', editingDlv!['id']));
      toast('Delivery deleted');
      if (mounted) Navigator.pop(context, {'saved': true});
    } catch (e) {
      toastError(e);
    }
  }

  Widget _amount(String label, TextEditingController c, {bool big = false, Key? key}) => SarField(label, c, big: big, fieldKey: key);

  Widget _tab(String k, String label, IconData icon, {bool isDelivery = false}) {
    final active = isDelivery ? delivery : (!delivery && kind == k);
    final fg = active ? Colors.white : AppColors.muted;
    return Expanded(
      child: GestureDetector(
        key: Key('kind-${isDelivery ? 'delivery' : k}'),
        onTap: () => setState(() {
          if (isDelivery) {
            delivery = true;
          } else {
            delivery = false;
            kind = k;
            _afterShopChange();
          }
        }),
        child: Container(
          padding: const EdgeInsets.fromLTRB(2, 11, 2, 11),
          decoration: BoxDecoration(
            gradient: active ? primaryGradient() : null,
            color: active ? null : AppColors.soft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: active ? Colors.transparent : AppColors.border),
            boxShadow:
                active ? [BoxShadow(color: AppColors.primary.withValues(alpha: .4), blurRadius: 18, spreadRadius: -6, offset: const Offset(0, 8))] : null,
          ),
          child: Column(children: [
            Icon(icon, size: 20, color: fg),
            const SizedBox(height: 5),
            Text(tr(label),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: TextStyle(
                    fontSize: switch (MediaQuery.sizeOf(context).width) { < 350 => 9, < 380 => 10.5, _ => 12 }, fontWeight: FontWeight.w600, color: fg)),
          ]),
        ),
      ),
    );
  }

  /// White select box of the web forms.
  InputDecoration get _select => InputDecoration(fillColor: AppColors.card, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12));

  Widget _strip(String label, Widget value, {BoxDecoration? box, Color? color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: box ?? tintBox(),
        child: Row(children: [
          Expanded(
              child: Text(tr(label).toUpperCase(),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .5, color: color ?? AppColors.primary))),
          value,
        ]),
      );

  List<Widget> _saleFields() {
    final diff = difference;
    final tone = diff == 0 ? null : (diff > 0 ? AppColors.success : AppColors.danger);
    Widget pair(Widget x, Widget y) => Row(children: [Expanded(child: x), const SizedBox(width: 12), Expanded(child: y)]);
    return [
      pair(_amount('POS Sale', pos, key: const Key('f-pos')), _amount('Cash Sale', cash, key: const Key('f-cash'))),
      pair(_amount('Bank Sale', bank, key: const Key('f-bank')), _amount('Credit Sale', credit, key: const Key('f-credit'))),
      _amount('Due Receivable', due, key: const Key('f-due')),
      if (shopId.isNotEmpty)
        FutureBuilder<double?>(
          future: creditBalance(shopId),
          builder: (context, snap) {
            final bal = snap.data;
            if (bal == null) return const SizedBox.shrink();
            final changes = editing == null && (n(credit) != 0 || n(due) != 0);
            String f(double v) => NumberFormat('#,##0.##').format(v);
            return Container(
              key: const Key('f-credit-balance'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                  color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Row(children: [
                Expanded(child: Text(tr('Total customer baki (opening + credit − received)'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
                const SizedBox(width: 8),
                Text.rich(TextSpan(style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600), children: [
                  TextSpan(text: 'SAR ${f(bal)}'),
                  if (changes) TextSpan(text: ' → ${f(bal + n(credit) - n(due))}', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800)),
                ])),
              ]),
            );
          },
        ),
      _strip('Total Sale', SarText(totalSale, size: 20)),
      _strip(
        'Plus / Minus',
        SarText(diff, size: 24, sign: true, color: tone),
        color: tone ?? AppColors.foreground,
        box: BoxDecoration(
          color: tone?.withValues(alpha: .1) ?? AppColors.soft.withValues(alpha: .4),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tone?.withValues(alpha: .4) ?? AppColors.border),
        ),
      ),
    ];
  }

  Widget _deliveryBy() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Delivery By').toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .6, color: AppColors.muted)),
        const SizedBox(height: 8),
        if (_dlvRows.isEmpty)
          DottedBox(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(tr(menLoading ? 'Loading…' : 'No delivery men for this shop. Admin can add them in Shop Management.'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.45, color: AppColors.muted)),
            ),
          ),
        for (final r in _dlvRows)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              InitialCircle(r.name),
              const SizedBox(width: 12),
              Expanded(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _cnt(r.id),
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(hintText: '0', contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7)),
                ),
              ),
            ]),
          ),
      ]);

  @override
  void dispose() {
    for (final c in [pos, cash, bank, credit, due, purchase, expense, withdraw, notes, dlvAmount]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wd = WorkingDate.instance.date;
    final fixed = editing != null || editingDlv != null;
    final offDate = !fixed && date != wd;
    final needNotes = !delivery && ['purchase', 'expense', 'withdraw'].contains(kind);
    final dateColor = date == wd ? AppColors.success : AppColors.warning;
    final fields = <Widget>[
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FormLabel('Date'),
            InkWell(
              key: const Key('form-date'),
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                final d =
                    await pickDate(context, DateTime.parse(date), last: kind == 'purchase' ? DateTime.parse(riyadhToday()).add(const Duration(days: 1)) : null);
                if (d != null) safeSet(() => date = ymd(d));
              },
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                    color: AppColors.soft.withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: offDate ? AppColors.warning : AppColors.border, width: offDate ? 1.6 : 1)),
                child: Row(children: [
                  Expanded(child: Text(date.split('-').reversed.join('/'), maxLines: 1, style: const TextStyle(fontSize: 16))),
                  const Icon(Lucide.calendar, size: 16),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FormLabel('Shop'),
            DropdownButtonFormField<String>(
              key: const Key('form-shop'),
              initialValue: shopId.isEmpty ? null : shopId,
              isExpanded: true,
              decoration: _select,
              icon: Icon(Lucide.chevronDown, size: 16, color: AppColors.muted),
              items: [
                for (final s in shops)
                  DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)))
              ],
              onChanged: (v) {
                shopId = v ?? '';
                _afterShopChange();
              },
            ),
          ]),
        ),
      ]),
      Row(children: [
        for (final (i, t) in _tabs.indexed) ...[if (i > 0) const SizedBox(width: 8), t],
      ]),
      if (!delivery) ...[
        if (!simpleMode)
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FormLabel('Cashier'),
            DropdownButtonFormField<String>(
              key: ValueKey('cashier-$shopId-$kind-$cashierId'),
              initialValue: cashierId,
              isExpanded: true,
              decoration: _select,
              icon: Icon(Lucide.chevronDown, size: 16, color: AppColors.muted),
              items: [
                DropdownMenuItem(value: '', child: Text(tr('— None —'), style: const TextStyle(fontSize: 15))),
                for (final c in filteredCashiers) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}', style: const TextStyle(fontSize: 15))),
              ],
              onChanged: (v) => setState(() => cashierId = v ?? ''),
            ),
          ]),
        if (kind == 'sale' && simpleMode) _amount('Cash In', cash, big: true, key: const Key('f-cash')),
        if (kind == 'sale' && !simpleMode) ..._saleFields(),
        if (kind == 'purchase' && !simpleMode) _amount('Total Purchase', purchase, big: true, key: const Key('f-purchase')),
        if (kind == 'expense') _amount('Expense Amount', expense, big: true, key: const Key('f-expense')),
        if (kind == 'withdraw' && !simpleMode) _amount('Withdraw Amount', withdraw, big: true, key: const Key('f-withdraw')),
      ] else ...[
        _deliveryBy(),
        _strip(
            'Total Delivery',
            Text('${_dlvRows.fold<int>(0, (s, r) => s + (int.tryParse(_cnt(r.id).text) ?? 0))}',
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
        _amount('Total Amount', dlvAmount),
      ],
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormLabel('Notes'),
        TextField(
          key: const Key('f-notes'),
          controller: notes,
          minLines: 2,
          maxLines: 4,
          onChanged: (_) => setState(() => notesError = null),
          decoration: InputDecoration(errorText: needNotes ? notesError : null),
        ),
      ]),
      if (!simpleMode || delivery)
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FormLabel('Attachment (image / PDF)'),
          FileBox(
            fileName: file?.name,
            onTap: () async {
              final f = await pickAttachment(context);
              if (f != null) safeSet(() => file = f);
            },
          ),
          if (attachmentUrl != null && file == null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('Current')}: ${attachmentUrl!.split('/').last}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
        ]),
      if (delivery && editingDlv != null && a.isAdmin)
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, side: BorderSide(color: AppColors.danger.withValues(alpha: .4))),
          onPressed: _deleteDelivery,
          child: Text(tr('Delete this delivery entry')),
        ),
    ];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr(fixed ? 'Edit Entry' : 'New Entry'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.4)),
                Text(currentShop?['name']?.toString() ?? tr('Select a shop'),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                  color: dateColor.withValues(alpha: .1), borderRadius: BorderRadius.circular(99), border: Border.all(color: dateColor.withValues(alpha: .35))),
              child: Text(DateFormat('d MMM yyyy').format(DateTime.parse(date)), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: dateColor)),
            ),
          ]),
          if (offDate)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.warning.withValues(alpha: .5))),
              child: Row(children: [
                Expanded(
                    child: Text('${tr('Entry date is')} ${fmtDate(date)} — ${tr('Working date is')} ${fmtDate(wd)}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.warning))),
                TextButton(onPressed: () => setState(() => date = wd), child: Text('${tr('Use')} ${fmtDate(wd)}', style: const TextStyle(fontSize: 12))),
              ]),
            ),
        ]),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, f) in fields.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 14), child: f),
          ]),
        ),
      ),
      Container(
        padding: EdgeInsets.fromLTRB(20, 11, 20, 11 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
        child: Row(children: [
          OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(44, 48)), onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              key: const Key('f-save'),
              style: FilledButton.styleFrom(
                  minimumSize: const Size(44, 48), textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 15, fontWeight: FontWeight.w700)),
              onPressed: busy ? null : _submit,
              icon: const Icon(Lucide.save, size: 17),
              label: Text(busy
                  ? tr('Saving…')
                  : tr(delivery ? (editingDlv != null ? 'Save delivery changes' : 'Save delivery') : (editing != null ? 'Save changes' : 'Save entry'))),
            ),
          ),
        ]),
      ),
    ]);
  }

  List<Widget> get _tabs => simpleMode
      ? [
          _tab('sale', 'Cash In', Lucide.banknote),
          if (canKind('expense', shopId)) _tab('expense', 'Expense', Lucide.fileText),
          if (canDelivery && editing == null) _tab('', 'Delivery', Lucide.bike, isDelivery: true),
        ]
      : [
          if (canKind('sale', shopId)) _tab('sale', 'Sale', Lucide.shoppingCart),
          if (canKind('purchase', shopId)) _tab('purchase', 'Purchase', Lucide.package),
          if (canKind('expense', shopId)) _tab('expense', 'Expense', Lucide.fileText),
          if (canKind('withdraw', shopId)) _tab('withdraw', 'Withdraw', Lucide.banknote),
          if (canDelivery && editing == null) _tab('', 'Delivery', Lucide.bike, isDelivery: true),
        ];
}
