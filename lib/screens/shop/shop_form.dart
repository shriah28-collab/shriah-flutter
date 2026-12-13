// New / edit shop entry + delivery entry (the bottom sheet form of src/routes/_app/shop.tsx).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

const _draftKey = 'shop_entry_draft_v1';
const lastShopKey = 'shop_last_shop_v1';

class ShopEntryForm extends StatefulWidget {
  final ShopData data;
  final Map<String, dynamic>? editing;
  final Map<String, dynamic>? editingDelivery;
  final String? initialKind;
  final bool startDelivery;
  const ShopEntryForm({super.key, required this.data, this.editing, this.editingDelivery, this.initialKind, this.startDelivery = false});

  @override
  State<ShopEntryForm> createState() => _ShopEntryFormState();
}

class _ShopEntryFormState extends State<ShopEntryForm> {
  final a = AppSession.instance.access!;
  late String kind;
  bool delivery = false;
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
      .where((c) => c['shop_id'] == shopId && (editing != null || !a.rbaActive || a.canShop('shop.$kind.create', shopId: shopId, cashierId: '${c['id']}', checkCashier: true)))
      .toList();

  double n(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;
  double get totalSale => n(cash) + n(bank) + n(credit) - n(due);
  double get difference => totalSale - n(pos);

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
    delivery = widget.startDelivery;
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
      if (last != null && widget.data.shop(last) != null) setState(() => shopId = last);
      _afterShopChange();
      return;
    }
    try {
      final d = jsonDecode(raw) as Map;
      setState(() {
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
    SharedPreferences.getInstance().then((p) => p.setString(_draftKey, jsonEncode({
          'kind': kind, 'date': date, 'shopId': shopId, 'cashierId': cashierId, 'pos': pos.text, 'cashSale': cash.text,
          'bankSale': bank.text, 'creditSale': credit.text, 'purchaseAmt': purchase.text, 'expenseAmt': expense.text,
          'withdrawAmt': withdraw.text, 'notes': notes.text,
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
      if (editing == null && cashierId.isEmpty && a.rbaActive && !a.isAdmin && filteredCashiers.length == 1) {
        cashierId = '${filteredCashiers.first['id']}';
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
  ({String kind, String id, String label, Map<String, String?> details})? _findDuplicate() {
    if (shopId.isEmpty) return null;
    final ex = editing?['id'];
    final shopName = widget.data.shopName(shopId);
    final entries = widget.data.entries;
    if (kind == 'sale' && cashierId.isNotEmpty) {
      final hit = entries.where((e) => e['id'] != ex && e['shop_id'] == shopId && e['txn_date'] == date && e['cashier_id'] == cashierId && e['entry_type'] == 'sale').firstOrNull;
      if (hit != null) {
        final c = widget.data.cashierName(cashierId) ?? '—';
        return (kind: 'hard', id: '${hit['id']}', label: 'Sale · $c · $date',
            details: {'Entry': 'Sale', 'Date': date, 'Shop': shopName, 'Cashier': c, 'Amount': sar(shopEntryAmount(hit))});
      }
    }
    if (kind == 'purchase') {
      final hit = entries.where((e) => e['id'] != ex && e['shop_id'] == shopId && e['txn_date'] == date && e['entry_type'] == 'purchase').firstOrNull;
      if (hit != null) {
        return (kind: 'hard', id: '${hit['id']}', label: 'Purchase · $shopName · $date',
            details: {'Entry': 'Purchase', 'Date': date, 'Shop': shopName, 'Cashier': widget.data.cashierName(hit['cashier_id']?.toString()), 'Amount': sar(hit['purchase_amount'])});
      }
    }
    if (kind == 'withdraw' && n(withdraw) > 0) {
      final hit = entries.where((e) => e['id'] != ex && e['entry_type'] == 'withdraw' && e['txn_date'] == date && toNum(e['withdraw_amount']) == n(withdraw)).firstOrNull;
      if (hit != null) {
        return (kind: 'soft', id: '${hit['id']}', label: 'Withdraw · ${sar(n(withdraw))} · $date',
            details: {'Entry': 'Withdraw', 'Date': date, 'Shop': shopName, 'Amount': sar(n(withdraw))});
      }
    }
    return null;
  }

  Future<void> _logWarning(String type, String action, String? existingId, double? amount) async {
    try {
      final u = AppSession.instance.user!;
      await db.from('entry_warning_log').insert({
        'user_id': u.id, 'user_name': u.userMetadata?['full_name'] ?? u.email, 'shop_id': shopId.isEmpty ? null : shopId,
        'shop_name': currentShop?['name'], 'transaction_type': kind, 'warning_type': type, 'action_taken': action,
        'existing_entry_id': existingId, 'txn_date': date, 'cashier_id': cashierId.isEmpty ? null : cashierId, 'amount': amount,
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
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: hard ? AppColors.danger : AppColors.warning, size: 36),
        title: Text(hard ? '${tr('Duplicate')} ${tr(dup.details['Entry'] ?? 'Entry')} ${tr('Detected')}' : tr('Possible Duplicate Withdraw')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in dup.details.entries.where((e) => e.key != 'Entry' && e.value != null)) KV(e.key, e.value!),
          if (hard && a.isAdmin) ...[
            const SizedBox(height: 8),
            Text(tr('Admin override will be recorded in the audit log.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'cancel'), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, 'view'), child: Text(tr('View Existing'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: hard ? AppColors.danger : AppColors.warning),
            onPressed: () => Navigator.pop(c, 'continue'),
            child: Text(tr('Create Anyway')),
          ),
        ],
      ),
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
        await db.from('shop_entries').update(payload).eq('id', editing!['id']).select().single();
      } else {
        await db.from('shop_entries').insert({...payload, 'created_by': AppSession.instance.user!.id}).select().single();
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
    final legacy = [for (final l in (editingDlv?['lines'] as List? ?? [])) if (!known.contains('${l['man_id']}')) (id: '${l['man_id']}', name: '${l['name']}')];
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
        'shop_id': shopId, 'entry_date': date, 'lines': lines, 'total_count': total, 'total_amount': n(dlvAmount),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'attachment_url': url, 'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (editingDlv != null) {
        await db.from('shop_deliveries').update(payload).eq('id', editingDlv!['id']);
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
    if (!await confirm(context, 'Delete this delivery entry?', message: 'This cannot be undone. No other totals are affected.', ok: 'Delete', danger: true)) return;
    try {
      await db.from('shop_deliveries').delete().eq('id', editingDlv!['id']);
      toast('Delivery deleted');
      if (mounted) Navigator.pop(context, {'saved': true});
    } catch (e) {
      toastError(e);
    }
  }

  Widget _amount(String label, TextEditingController c, {bool big = false, String? hint, Key? key}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(label),
          TextField(
            key: key,
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            style: TextStyle(fontSize: big ? 24 : 16, fontWeight: FontWeight.w700),
            decoration: InputDecoration(prefixText: 'SAR  ', hintText: '0.00', helperText: hint == null ? null : tr(hint)),
          ),
        ],
      );

  Widget _tab(String k, String label, IconData icon, {bool isDelivery = false}) {
    final active = isDelivery ? delivery : (!delivery && kind == k);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: InkWell(
          key: Key('kind-${isDelivery ? 'delivery' : k}'),
          borderRadius: BorderRadius.circular(12),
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
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: active ? AppColors.primary : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: active ? AppColors.primary : AppColors.border),
            ),
            child: Column(children: [
              Icon(icon, size: 20, color: active ? Colors.white : AppColors.muted),
              const SizedBox(height: 2),
              Text(tr(label), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: active ? Colors.white : AppColors.foreground)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wd = WorkingDate.instance.date;
    final offDate = editing == null && editingDlv == null && date != wd;
    final diff = difference;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(editing != null || editingDlv != null ? 'Edit Entry' : 'New Entry'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(currentShop?['name']?.toString() ?? tr('Select a shop'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (offDate)
          Container(
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.warning)),
            child: Row(children: [
              Expanded(child: Text('${tr('Entry date is')} ${fmtDate(date)} — ${tr('Working date is')} ${fmtDate(wd)}', style: const TextStyle(fontSize: 12))),
              TextButton(onPressed: () => setState(() => date = wd), child: Text('${tr('Use')} ${fmtDate(wd)}')),
            ]),
          ),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FieldLabel('Date'),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(side: BorderSide(color: offDate ? AppColors.warning : AppColors.border)),
                icon: const Icon(Icons.event, size: 18),
                label: Text(fmtDate(date)),
                onPressed: () async {
                  final d = await pickDate(context, DateTime.parse(date));
                  if (d != null) setState(() => date = ymd(d));
                },
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FieldLabel('Shop'),
              DropdownButtonFormField<String>(
                key: const Key('form-shop'),
                initialValue: shopId.isEmpty ? null : shopId,
                isExpanded: true,
                items: [for (final s in shops) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}', overflow: TextOverflow.ellipsis))],
                onChanged: (v) {
                  shopId = v ?? '';
                  _afterShopChange();
                },
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: simpleMode
            ? [
                _tab('sale', 'Cash In', Icons.payments_outlined),
                if (canKind('expense', shopId)) _tab('expense', 'Expense', Icons.description_outlined),
                if (canDelivery && editing == null) _tab('', 'Delivery', Icons.two_wheeler, isDelivery: true),
              ]
            : [
                if (canKind('sale', shopId)) _tab('sale', 'Sale', Icons.shopping_cart_outlined),
                if (canKind('purchase', shopId)) _tab('purchase', 'Purchase', Icons.inventory_2_outlined),
                if (canKind('expense', shopId)) _tab('expense', 'Expense', Icons.description_outlined),
                if (canKind('withdraw', shopId)) _tab('withdraw', 'Withdraw', Icons.payments_outlined),
                if (canDelivery && editing == null) _tab('', 'Delivery', Icons.two_wheeler, isDelivery: true),
              ]),
        const SizedBox(height: 8),
        if (!delivery) ...[
          if (!simpleMode) ...[
            FieldLabel('Cashier'),
            DropdownButtonFormField<String>(
              key: ValueKey('cashier-$shopId-$kind'),
              initialValue: cashierId,
              isExpanded: true,
              hint: Text(tr(filteredCashiers.isEmpty ? 'No cashiers for this shop' : 'Select cashier')),
              items: [
                DropdownMenuItem(value: '', child: Text(tr('— None —'))),
                for (final c in filteredCashiers) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}')),
              ],
              onChanged: (v) => setState(() => cashierId = v ?? ''),
            ),
          ],
          if (kind == 'sale' && simpleMode) _amount('Cash In', cash, big: true, key: const Key('f-cash')),
          if (kind == 'sale' && !simpleMode) ...[
            Row(children: [
              Expanded(child: _amount('POS Sale', pos, hint: 'Z-report / printed POS total', key: const Key('f-pos'))),
              const SizedBox(width: 10),
              Expanded(child: _amount('Cash Sale', cash, hint: 'Paid in physical cash', key: const Key('f-cash'))),
            ]),
            Row(children: [
              Expanded(child: _amount('Bank Sale', bank, hint: 'Card / transfer', key: const Key('f-bank'))),
              const SizedBox(width: 10),
              Expanded(child: _amount('Credit Sale', credit, hint: 'Sale given on due / baki', key: const Key('f-credit'))),
            ]),
            _amount('Due Receivable', due, hint: 'Received from previous due / baki', key: const Key('f-due')),
            if (shopId.isNotEmpty)
              FutureBuilder<double?>(
                future: creditBalance(shopId),
                builder: (context, snap) {
                  final bal = snap.data;
                  if (bal == null) return const SizedBox.shrink();
                  final changes = editing == null && (n(credit) != 0 || n(due) != 0);
                  String f(double v) => num2(v);
                  return Container(
                    key: const Key('f-credit-balance'),
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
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
            const SizedBox(height: 10),
            Card(color: AppColors.primary.withValues(alpha: 0.06), child: Padding(padding: const EdgeInsets.all(12), child: KV('Total Sale', sar(totalSale), bold: true))),
            const SizedBox(height: 6),
            Card(
              color: diff == 0 ? null : (diff > 0 ? AppColors.success : AppColors.danger).withValues(alpha: 0.08),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: KV('Plus / Minus', '${diff > 0 ? '+' : ''}${sar(diff)}', bold: true, color: diff == 0 ? null : (diff > 0 ? AppColors.success : AppColors.danger)),
              ),
            ),
          ],
          if (kind == 'purchase' && !simpleMode) _amount('Total Purchase', purchase, big: true, key: const Key('f-purchase')),
          if (kind == 'expense') _amount('Expense Amount', expense, big: true, key: const Key('f-expense')),
          if (kind == 'withdraw' && !simpleMode) _amount('Withdraw Amount', withdraw, big: true, key: const Key('f-withdraw')),
        ] else ...[
          FieldLabel('Delivery By'),
          if (_dlvRows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tr(menLoading ? 'Loading…' : 'No delivery men for this shop. Admin can add them in Shop Management.'), textAlign: TextAlign.center),
            ),
          for (final r in _dlvRows)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  CircleAvatar(child: Text(r.name.trim().isEmpty ? '?' : r.name.trim()[0].toUpperCase())),
                  const SizedBox(width: 10),
                  Expanded(child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _cnt(r.id),
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                      decoration: const InputDecoration(hintText: '0'),
                    ),
                  ),
                ]),
              ),
            ),
          Card(
            color: AppColors.primary.withValues(alpha: 0.06),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: KV('Total Delivery', '${_dlvRows.fold<int>(0, (s, r) => s + (int.tryParse(_cnt(r.id).text) ?? 0))}', bold: true),
            ),
          ),
          _amount('Total Amount', dlvAmount),
        ],
        FieldLabel('Notes'),
        TextField(
          key: const Key('f-notes'),
          controller: notes,
          minLines: 2,
          maxLines: 4,
          onChanged: (_) => setState(() => notesError = null),
          decoration: InputDecoration(errorText: !delivery && ['purchase', 'expense', 'withdraw'].contains(kind) ? notesError : null),
        ),
        if (!simpleMode || delivery) ...[
          FieldLabel('Attachment (image / PDF)'),
          Row(children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.attach_file),
              label: Text(tr(file == null ? 'Choose file' : 'Change file')),
              onPressed: () async {
                final f = await pickAttachment(context);
                if (f != null) setState(() => file = f);
              },
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(file?.name ?? (attachmentUrl != null ? '${tr('Current')}: ${attachmentUrl!.split('/').last}' : ''),
                  overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
          ]),
        ],
        if (delivery && editingDlv != null && a.isAdmin) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: _deleteDelivery,
            child: Text(tr('Delete this delivery entry')),
          ),
        ],
        const SizedBox(height: 90),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                key: const Key('f-save'),
                onPressed: busy ? null : _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(busy
                    ? tr('Saving…')
                    : tr(delivery ? (editingDlv != null ? 'Save delivery changes' : 'Save delivery') : (editing != null ? 'Save changes' : 'Save entry'))),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
