// Port of src/routes/_app/activity.tsx (business activity feed from entity_history).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show CountOption;

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import '../core/log.dart';

const _entityLabel = {
  'rba_user_roles': 'Employee Role Access', 'employee_login': 'Employee Login Account', 'vault_documents': 'Vault Document', 'vault_transactions': 'Vault Transaction',
  'transactions': 'Transaction', 'shop_entries': 'Shop Entry', 'shop_sales': 'Sale', 'shop_purchases': 'Purchase', 'shop_products': 'Product',
  'warehouse_ledger': 'Warehouse Entry', 'warehouse_items': 'Stock Item', 'employee_entries': 'Employee Payment', 'employees': 'Employee', 'shops': 'Shop',
  'cashiers': 'Cashier', 'categories': 'Category', 'sub_categories': 'Sub-category', 'parties': 'Party', 'daily_closings': 'Daily Closing',
  'monthly_closings': 'Monthly Closing', 'company_transactions': 'Company Transaction', 'pos_payments': 'Customer Payment', 'pos_customers': 'Customer',
};

const _fieldLabel = {
  'amount': 'Amount', 'type': 'Type', 'category': 'Category', 'subcategory': 'Sub-category', 'notes': 'Notes', 'note': 'Note', 'txn_date': 'Date',
  'payment_method': 'Payment', 'shop_id': 'Shop', 'cashier_id': 'Cashier', 'attachment_url': 'Attachment', 'name': 'Name', 'phone': 'Phone',
  'entry_type': 'Entry type', 'cash_sale': 'Cash sale', 'pos_sale': 'POS sale', 'bank_sale': 'Bank sale', 'credit_sale': 'Credit sale',
  'purchase_amount': 'Purchase amount', 'withdraw_amount': 'Withdraw amount', 'expense_amount': 'Expense amount', 'paid_amount': 'Paid', 'due_amount': 'Due',
  'price': 'Price', 'stock': 'Stock', 'status': 'Status', 'is_deleted': 'Deleted', 'customer_name': 'Customer', 'supplier_name': 'Supplier',
  'invoice_number': 'Invoice', 'total': 'Total', 'discount': 'Discount', 'tax': 'Tax', 'items': 'Products', 'salary': 'Salary', 'kind': 'Kind', 'method': 'Method',
};

String businessName(String entity, Map? snap) {
  dynamic get(String k) {
    final v = snap?[k];
    if (v is Map && v.containsKey('to')) return v['to'] ?? v['from'];
    return v;
  }

  String t(String k) => '${get(k) ?? ''}'.toLowerCase();
  switch (entity) {
    case 'transactions':
      return const {'cash_in': 'Cash In', 'cash_out': 'Cash Out', 'bank_withdraw': 'Bank Withdraw', 'purchase': 'Warehouse Purchase', 'expense': 'Expense', 'supervisor_payment': 'Supervisor Payment', 'adjustment': 'Adjustment'}[t('type')] ?? 'Transaction';
    case 'shop_entries':
      return const {'sale': 'Shop Sale', 'purchase': 'Shop Purchase', 'withdraw': 'Bank Withdraw', 'expense': 'Shop Expense'}[t('entry_type')] ?? 'Shop Entry';
    case 'warehouse_ledger':
      return const {'warehouse_sale': 'Warehouse Sale', 'warehouse_purchase': 'Warehouse Purchase', 'payment_received': 'Payment Received', 'supplier_payment': 'Supplier Payment'}[t('entry_type')] ?? 'Warehouse Entry';
    case 'employee_entries':
      return t('entry_type') == 'given' ? 'Employee Payment Given' : t('entry_type') == 'received' ? 'Employee Payment Received' : 'Employee Payment';
    case 'company_transactions':
      return t('type') == 'income' ? 'Company Income' : t('type') == 'expense' ? 'Company Expense' : 'Company Transaction';
    case 'pos_payments':
      return t('kind') == 'payment_in' ? 'Payment In' : t('kind') == 'payment_out' ? 'Payment Out' : 'Customer Payment';
  }
  return _entityLabel[entity] ?? entity;
}

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  String period = 'today', action = 'all', q = '';
  int retention = 0, reloadKey = 0;
  bool savingRet = false, clearing = false;
  final selected = <String>{};
  final customDays = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRetention();
  }

  Future<void> _loadRetention() async {
    try {
      final r = await db.rpc('get_activity_retention');
      if (mounted) setState(() => retention = toNum(r).toInt());
    } catch (e, st) {
      logError('activity_screen:78', e, st);
    }
  }

  Future<void> _applyRetention(int days) async {
    if (days == retention || savingRet) return;
    var msg = days == 0 ? tr('Keep all history forever?') : '${tr('Keep history for')} $days ${tr('days')}? ${tr('Older entries will be deleted and cannot be restored.')}';
    try {
      if (days > 0) {
        final pv = await db.rpc('activity_purge_preview', params: {'_days': days});
        msg = '${tr('Keep history for')} $days ${tr('days')}? ${toNum(pv).toInt()} ${tr('older entries will be deleted now and cannot be restored. After that, older entries are removed automatically every day.')}';
      }
      if (!mounted || !await confirm(context, 'Change history retention?', message: msg, ok: 'Yes, change')) return;
      setState(() => savingRet = true);
      final r = await db.rpc('set_activity_retention', params: {'_days': days});
      toast(days == 0 ? 'History is kept forever' : '${tr('Saved.')} ${toNum(r).toInt()} ${tr('old entries deleted')}');
      await _loadRetention();
      setState(() => reloadKey++);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => savingRet = false);
  }

  Future<void> _deleteIds(List<String> ids) async {
    if (ids.isEmpty) return;
    if (!AppSession.instance.access!.isAdmin) return toast('Only an admin can delete history.', error: true);
    if (!await confirm(context, '${tr('Delete')} ${ids.length} ${tr(ids.length == 1 ? 'log entry' : 'log entries')}?', message: 'This cannot be undone. The business records themselves are not deleted.', ok: 'Delete', danger: true)) return;
    try {
      final r = await db.rpc('delete_activity_entries', params: {'_ids': ids});
      toast('${toNum(r).toInt()} ${tr('deleted')}');
      selected.clear();
      setState(() => reloadKey++);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _clearAll() async {
    if (!AppSession.instance.access!.isAdmin) return toast('Only an admin can delete history.', error: true);
    int count = 0;
    try {
      count = (await db.from('entity_history').select('id').count(CountOption.exact)).count;
    } catch (e, st) {
      logError('activity_screen:120', e, st);
    }
    if (!mounted || !await confirm(context, 'Delete ALL activity logs?', message: '${tr('All')} $count ${tr('log entries will be deleted. This cannot be undone. The business records themselves are not deleted.')}', ok: 'Delete all', danger: true)) return;
    setState(() => clearing = true);
    try {
      final r = await db.rpc('delete_all_activity');
      toast('${toNum(r).toInt()} ${tr('deleted')}');
      selected.clear();
      reloadKey++;
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => clearing = false);
  }

  Widget _retentionBar() {
    final admin = AppSession.instance.access!.isAdmin;
    const opts = [0, 7, 15, 30, 60, 90, 180, 365];
    String lbl(int d) => d == 0 ? tr('Forever') : d == 365 ? tr('1 year') : '$d ${tr('days')}';
    return Panel(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(10),
      child: SizedBox(width: double.infinity, child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(tr('Keep history for'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        if (admin) ...[
          DropdownButton<int>(
            key: const Key('act-retention'),
            value: opts.contains(retention) ? retention : -1,
            isDense: true,
            items: [
              if (!opts.contains(retention)) DropdownMenuItem(value: -1, child: Text('$retention ${tr('days')}')),
              for (final o in opts) DropdownMenuItem(value: o, child: Text(lbl(o))),
            ],
            onChanged: savingRet ? null : (v) => v != null && v >= 0 ? _applyRetention(v) : null,
          ),
          SizedBox(
            width: 92,
            child: TextField(controller: customDays, keyboardType: TextInputType.number, decoration: InputDecoration(isDense: true, hintText: tr('Custom days'))),
          ),
          OutlinedButton(
            onPressed: savingRet
                ? null
                : () {
                    final n = int.tryParse(customDays.text.trim());
                    if (n == null) return;
                    customDays.clear();
                    _applyRetention(n);
                  },
            child: Text(tr('Set')),
          ),
          OutlinedButton.icon(
            key: const Key('act-clear-all'),
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: clearing ? null : _clearAll,
            icon: const Icon(Icons.delete_outline, size: 16),
            label: Text(tr(clearing ? 'Deleting…' : 'Delete All Logs')),
          ),
        ] else
          Text(lbl(retention), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
      ])),
    );
  }

  (String?, String?) get _range {
    final wd = WorkingDate.instance.date;
    String start(String d) => DateTime.parse('${d}T00:00:00+03:00').toUtc().toIso8601String();
    String end(String d) => DateTime.parse('${d}T23:59:59.999+03:00').toUtc().toIso8601String();
    final d = DateTime.parse(wd);
    switch (period) {
      case 'today':
        return (start(wd), end(wd));
      case 'yesterday':
        final y = ymd(d.subtract(const Duration(days: 1)));
        return (start(y), end(y));
      case 'week':
        return (start(ymd(d.subtract(const Duration(days: 6)))), end(wd));
      case 'month':
        return (start(ymd(DateTime(d.year, d.month, 1))), end(wd));
    }
    return (null, null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _retentionBar(),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Row(children: [
          for (final p in const [['today', 'Today'], ['yesterday', 'Yesterday'], ['week', 'Last 7 days'], ['month', 'This month'], ['all', 'All']])
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(tr(p[1])), selected: period == p[0], onSelected: (_) => setState(() => period = p[0]))),
        ]),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          for (final p in const [['all', 'All actions'], ['create', 'Added'], ['update', 'Edited'], ['soft_delete', 'Deleted'], ['restore', 'Restored']])
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(tr(p[1])), selected: action == p[0], onSelected: (_) => setState(() => action = p[0]))),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search')), onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
      ),
      Expanded(
        child: AsyncBody<(List<Map<String, dynamic>>, Map<String, String>, Map<String, String>)>(
          key: ValueKey('$period-$reloadKey'),
          load: () async {
            final (f, t) = _range;
            var qq = db.from('entity_history').select();
            if (f != null) qq = qq.gte('changed_at', f);
            if (t != null) qq = qq.lte('changed_at', t);
            final r = await Future.wait<dynamic>([qq.order('changed_at', ascending: false).limit(500), profileNames(), db.from('shops').select('id,name')]);
            return (rows(r[0]), r[1] as Map<String, String>, {for (final s in rows(r[2])) '${s['id']}': '${s['name']}'});
          },
          builder: (context, d, reload) {
            final (hist, names, shops) = d;
            final list = hist.where((h) {
              if (action != 'all' && h['action'] != action) return false;
              if (q.isEmpty) return true;
              return '${businessName('${h['entity_type']}', h['changes'] as Map?)} ${names['${h['changed_by']}'] ?? ''} ${h['changes'] ?? ''}'.toLowerCase().contains(q);
            }).toList();
            final admin = AppSession.instance.access!.isAdmin;
            int cnt(bool Function(String) f) => hist.where((h) => f('${h['action']}')).length;
            Widget sum(String label, int v, String key, Color? c) => Expanded(
                  child: InkWell(
                    onTap: () => setState(() => action = action == key ? 'all' : key),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: action == key ? AppColors.primary : AppColors.border)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 9.5, color: AppColors.muted)),
                        Text('$v', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c ?? AppColors.foreground)),
                      ]),
                    ),
                  ),
                );
            final visibleIds = [for (final h in list) '${h['id']}'];
            final allSel = visibleIds.isNotEmpty && visibleIds.every(selected.contains);
            final headers = <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 8, 9, 4),
                child: Row(children: [
                  sum('All', hist.length, 'all', null),
                  sum('Created', cnt((a) => a == 'create'), 'create', const Color(0xFF059669)),
                  sum('Edited', cnt((a) => a == 'update'), 'update', const Color(0xFF2563EB)),
                  sum('Deleted', cnt((a) => a == 'soft_delete' || a == 'restore'), 'soft_delete', const Color(0xFFE11D48)),
                ]),
              ),
              if (admin && list.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    TextButton.icon(
                      onPressed: () => setState(() => allSel ? selected.removeAll(visibleIds) : selected.addAll(visibleIds)),
                      icon: Icon(allSel ? Icons.check_box : Icons.check_box_outline_blank, size: 18),
                      label: Text(tr('Select Visible')),
                    ),
                    Text('${selected.length} ${tr('selected')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                      onPressed: selected.isEmpty ? null : () => _deleteIds(selected.toList()),
                      icon: const Icon(Icons.delete_outline, size: 16),
                      label: Text(tr('Delete Selected')),
                    ),
                  ]),
                ),
            ];
            return ListView.builder(
                itemCount: headers.length + (list.isEmpty ? 1 : list.length),
                itemBuilder: (c, i0) {
                  if (i0 < headers.length) return headers[i0];
                  if (list.isEmpty) return EmptyState('No activity in this period.');
                  final i = i0 - headers.length;
                  final h = list[i];
                  final ch = (h['changes'] as Map?) ?? {};
                  final act = '${h['action']}';
                  final (color, icon) = switch (act) {
                    'create' => (AppColors.success, Icons.add_circle_outline),
                    'soft_delete' => (AppColors.danger, Icons.delete_outline),
                    'restore' => (AppColors.success, Icons.restore),
                    _ => (Colors.blue, Icons.edit_outlined),
                  };
                  dynamic val(String k) {
                    final v = ch[k];
                    return v is Map && v.containsKey('to') ? (v['to'] ?? v['from']) : v;
                  }

                  final amount = val('amount') ?? val('total');
                  final shop = shops['${val('shop_id')}'];
                  final hid = '${h['id']}';
                  return ListTile(
                    leading: admin && selected.isNotEmpty
                        ? Checkbox(value: selected.contains(hid), onChanged: (v) => setState(() => v == true ? selected.add(hid) : selected.remove(hid)))
                        : CircleAvatar(backgroundColor: color.withValues(alpha: .12), child: Icon(icon, color: color, size: 20)),
                    onLongPress: admin ? () => setState(() => selected.contains(hid) ? selected.remove(hid) : selected.add(hid)) : null,
                    title: Text(tr(businessName('${h['entity_type']}', ch))),
                    subtitle: Text('${names['${h['changed_by']}'] ?? '—'} · ${fmtDateTime(h['changed_at'])}${shop != null ? ' · $shop' : ''}'),
                    trailing: amount != null && toNum(amount) != 0 ? Text(sar(amount), style: const TextStyle(fontWeight: FontWeight.w700)) : null,
                    onTap: () => selected.isNotEmpty ? setState(() => selected.contains(hid) ? selected.remove(hid) : selected.add(hid)) : _detail(h, names, shops),
                  );
                },
            );
          },
        ),
      ),
    ]);
  }

  void _detail(Map<String, dynamic> h, Map<String, String> names, Map<String, String> shops) {
    final ch = (h['changes'] as Map?) ?? {};
    String fmt(String k, dynamic v) {
      if (v == null) return '—';
      if (k == 'shop_id') return shops['$v'] ?? '$v';
      if (k.endsWith('_by')) return names['$v'] ?? '$v';
      if (k == 'items' && v is List) return v.map((e) => e is Map ? '${e['name']} × ${e['qty']}' : '$e').join(', ');
      if (v is Map || v is List) return '$v';
      return '$v';
    }

    showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        Text(tr(businessName('${h['entity_type']}', ch)), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        KV('Action', '${h['action']}'),
        KV('By', names['${h['changed_by']}'] ?? '—'),
        KV('When', fmtDateTime(h['changed_at'])),
        if (AppSession.instance.access!.isAdmin)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () {
                Navigator.pop(c);
                _deleteIds(['${h['id']}']);
              },
              icon: const Icon(Icons.delete_outline, size: 16),
              label: Text(tr('Delete activity log')),
            ),
          ),
        const Divider(),
        for (final e in ch.entries.where((e) => !['id', 'created_at', 'updated_at', 'created_by', 'updated_by', 'search_text'].contains(e.key)))
          if (e.value is Map && (e.value as Map).containsKey('to') && (e.value as Map).containsKey('from'))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text.rich(TextSpan(style: const TextStyle(fontSize: 13), children: [
                TextSpan(text: '${tr(_fieldLabel[e.key] ?? e.key)}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                if ((e.value as Map)['from'] != null) TextSpan(text: fmt('${e.key}', (e.value as Map)['from']), style: const TextStyle(color: AppColors.danger, decoration: TextDecoration.lineThrough)),
                if ((e.value as Map)['from'] != null) const TextSpan(text: ' → '),
                TextSpan(text: fmt('${e.key}', (e.value as Map)['to']), style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600)),
              ])),
            )
          else
            KV(tr(_fieldLabel[e.key] ?? '${e.key}'), fmt('${e.key}', e.value)),
      ]),
    );
  }
}
