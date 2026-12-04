// Port of src/routes/_app/daily-report.tsx + components/daily-report/daily-report-tabs.tsx
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'wholesale/sale_detail.dart';

/// Business date in Asia/Dhaka (UTC+6) — same as dhakaToday() on the web.
String dhakaToday() => ymd(DateTime.now().toUtc().add(const Duration(hours: 6)));

/// Reads every page of a query (1000 rows per page), like fetchAll() on the web.
Future<List<Map<String, dynamic>>> fetchAllRows(dynamic Function() build) async {
  final out = <Map<String, dynamic>>[];
  for (var offset = 0;; offset += 1000) {
    final data = await build().range(offset, offset + 999);
    final l = rows(data);
    out.addAll(l);
    if (l.length < 1000) return out;
  }
}

String timeOf(dynamic ts) {
  final d = parseTs(ts);
  return d == null ? '—' : DateFormat('hh:mm a').format(d);
}

class DailyReportScreen extends StatefulWidget {
  const DailyReportScreen({super.key});
  @override
  State<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends State<DailyReportScreen> {
  final a = AppSession.instance.access!;
  String date = dhakaToday();
  String shopSel = 'all';
  int reload = 0;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(children: [
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final today = DateTime.parse(dhakaToday());
                final d = await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate: DateTime(2020), lastDate: today);
                if (d != null) setState(() => date = ymd(d));
              },
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.calendar_today_outlined, size: 15, color: AppColors.foreground), const SizedBox(width: 8), Text(fmtDate(date), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500))]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, padding: EdgeInsets.symmetric(horizontal: 10), tabs: [
          Tab(text: 'Shop'), Tab(text: 'Wholesale'), Tab(text: 'Employee Management'), Tab(text: 'Company Transaction'),
        ]),
        Expanded(
          child: TabBarView(children: [
            _ShopTab(key: ValueKey('s$date$shopSel$reload'), date: date, shopSel: shopSel, onShop: (v) => setState(() => shopSel = v)),
            _WholesaleTab(key: ValueKey('w$date$reload'), date: date),
            _EmployeeTab(key: ValueKey('e$date$reload'), date: date),
            _CompanyTab(key: ValueKey('c$date$reload'), date: date),
          ]),
        ),
      ]),
    );
  }
}

class _StateMsg extends StatelessWidget {
  final String text;
  final IconData icon;
  const _StateMsg(this.text, {this.icon = Icons.warning_amber_rounded});
  @override
  Widget build(BuildContext context) => ListView(children: [EmptyState(text, icon: icon)]);
}

class _ShopTab extends StatelessWidget {
  final String date, shopSel;
  final ValueChanged<String> onShop;
  const _ShopTab({super.key, required this.date, required this.shopSel, required this.onShop});

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.hasPage('daily-report')) return const _StateMsg('You do not have access to the Daily Report.');
    return AsyncBody<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)>(
      load: () async {
        final shops = sortShops(rows(await db.from('shops').select('id,name').eq('is_deleted', false))).where((s) => a.canAccessShop('${s['id']}')).toList();
        final ids = shops.map((s) => s['id']).toList();
        if (ids.isEmpty) return (shops, <Map<String, dynamic>>[]);
        final entries = await fetchAllRows(() => db
            .from('shop_entries')
            .select('id,shop_id,entry_type,pos_sale,cash_sale,bank_sale,credit_sale,due_receivable,difference,expense_amount,withdraw_amount,purchase_amount')
            .eq('is_deleted', false)
            .eq('txn_date', date)
            .inFilter('shop_id', ids)
            .order('id'));
        return (shops, entries);
      },
      builder: (context, d, _) {
        final (shops, entries) = d;
        final visible = shopSel == 'all' ? shops : shops.where((s) => s['id'] == shopSel).toList();
        return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
          DropdownButtonFormField<String>(isExpanded: true, 
            initialValue: shopSel,
            items: [
              DropdownMenuItem(value: 'all', child: Text(tr('All Authorized Shops'))),
              for (final s in shops) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}')),
            ],
            onChanged: (v) => onShop(v ?? 'all'),
          ),
          const SizedBox(height: 8),
          if (visible.isEmpty) EmptyState('No authorized shops to show.', icon: Icons.storefront),
          for (final s in visible) _card('${s['name']}', summarizeShopDay('${s['id']}', entries)),
        ]);
      },
    );
  }

  Widget _card(String name, Map<String, num> s) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
              Text(fmtDate(date), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
            if (s['entryCount'] == 0) Text(tr('No entries recorded for this date.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            KV('POS Sale', sar(s['pos'])),
            KV('Cash Sale', sar(s['cash'])),
            KV('Bank Sale', sar(s['bank'])),
            KV('Credit Sale', sar(s['credit'])),
            KV('Due Receivable', sar(s['dueReceivable'])),
            Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
              child: KV('Total Sale', sar(s['totalSale']), bold: true, color: AppColors.primary),
            ),
            KV('Purchase', sar(s['purchase'])),
            KV('Withdraw', sar(s['withdraw'])),
            KV('Expense', sar(s['expense'])),
          ]),
        ),
      );
}

Map<String, num> summarizeShopDay(String shopId, List<Map<String, dynamic>> entries) {
  final s = <String, num>{'cash': 0, 'bank': 0, 'credit': 0, 'pos': 0, 'dueReceivable': 0, 'plus': 0, 'minus': 0, 'totalSale': 0, 'expense': 0, 'withdraw': 0, 'purchase': 0, 'entryCount': 0};
  final seen = <String>{};
  for (final e in entries) {
    if (e['shop_id'] != shopId || !seen.add('${e['id']}')) continue;
    s['entryCount'] = s['entryCount']! + 1;
    s['pos'] = s['pos']! + toNum(e['pos_sale']);
    s['cash'] = s['cash']! + toNum(e['cash_sale']);
    s['bank'] = s['bank']! + toNum(e['bank_sale']);
    s['credit'] = s['credit']! + toNum(e['credit_sale']);
    s['dueReceivable'] = s['dueReceivable']! + toNum(e['due_receivable']);
    final d = toNum(e['difference']);
    if (d > 0) s['plus'] = s['plus']! + d;
    if (d < 0) s['minus'] = s['minus']! - d;
    if (e['entry_type'] == 'expense') s['expense'] = s['expense']! + toNum(e['expense_amount']);
    s['withdraw'] = s['withdraw']! + toNum(e['withdraw_amount']);
    s['purchase'] = s['purchase']! + toNum(e['purchase_amount']);
  }
  s['totalSale'] = s['pos']! + s['cash']! + s['bank']! + s['credit']!;
  return s;
}

Color _toneColor(String t) => t == 'success' ? AppColors.success : (t == 'danger' ? AppColors.danger : AppColors.warning);

class _Section extends StatelessWidget {
  final String label;
  final IconData icon;
  final double total;
  final int count;
  final String tone;
  final List<Widget> children;
  const _Section({required this.label, required this.icon, required this.total, required this.count, required this.tone, required this.children});
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ExpansionTile(
          shape: const Border(),
          leading: Icon(icon, color: _toneColor(tone)),
          title: Row(children: [
            Flexible(child: Text(tr(label), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14))),
            const SizedBox(width: 6),
            Pill('$count', color: AppColors.muted),
          ]),
          trailing: Text(sar(total), style: TextStyle(fontWeight: FontWeight.w700, color: _toneColor(tone))),
          children: count == 0 ? [Padding(padding: const EdgeInsets.all(12), child: Text(tr('No transactions for this date.')))] : children,
        ),
      );
}

Widget _txn(String title, num amount, String time, String? ref, String? by, String tone, {VoidCallback? onTap}) => ListTile(
      dense: true,
      onTap: onTap,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('$time${ref != null ? ' · $ref' : ''}${by != null ? ' · ${tr('by')} $by' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(sar(amount), style: TextStyle(color: _toneColor(tone), fontWeight: FontWeight.w600)),
    );

Widget _group(String name, num total, String tone, List<Widget> children) => ExpansionTile(
      dense: true,
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      trailing: Text(sar(total), style: TextStyle(color: _toneColor(tone), fontWeight: FontWeight.w600)),
      children: children,
    );

Map<String, List<Map<String, dynamic>>> _groupBy(List<Map<String, dynamic>> l, String Function(Map<String, dynamic>) k) {
  final m = <String, List<Map<String, dynamic>>>{};
  for (final r in l) {
    m.putIfAbsent(k(r), () => []).add(r);
  }
  return m;
}

double _sum(List<Map<String, dynamic>> l, String f) => l.fold(0, (s, r) => s + toNum(r[f]));

class _WholesaleTab extends StatelessWidget {
  final String date;
  const _WholesaleTab({super.key, required this.date});
  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.allowed.contains('store-admin')) return const _StateMsg('You do not have access to WholeSale data.');
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait<dynamic>([
        fetchAllRows(() => db.from('shop_sales').select('id,invoice_number,customer_name,total,status,txn_date,created_at,created_by').eq('is_deleted', false).eq('txn_date', date).neq('status', 'cancelled').order('created_at')),
        fetchAllRows(() => db.from('shop_purchases').select('id,invoice_number,supplier_name,total,status,txn_date,created_at,created_by').eq('is_deleted', false).eq('txn_date', date).neq('status', 'cancelled').order('created_at')),
        fetchAllRows(() => db.from('wholesale_expenses').select('id,category,amount,notes,reference_no,expense_date,created_at,created_by').eq('is_deleted', false).eq('expense_date', date).order('created_at')),
        profileNames(),
      ]),
      builder: (context, r, _) {
        final sales = r[0] as List<Map<String, dynamic>>, purchases = r[1] as List<Map<String, dynamic>>, expenses = r[2] as List<Map<String, dynamic>>;
        final names = r[3] as Map<String, String>;
        return ListView(padding: const EdgeInsets.all(12), children: [
          Text(tr('Each row shows name, amount, time, invoice/reference and entry creator'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
          const SizedBox(height: 6),
          _Section(label: 'Sale', icon: Icons.trending_up, total: _sum(sales, 'total'), count: sales.length, tone: 'success', children: [
            for (final s in sales)
              _txn(or(s['customer_name'], 'Walk-in Customer'), toNum(s['total']), timeOf(s['created_at']), s['invoice_number'] != null ? 'Invoice #${s['invoice_number']}' : null,
                  names['${s['created_by']}'], 'success', onTap: () => showSaleDetail(context, '${s['id']}')),
          ]),
          _Section(label: 'Purchase', icon: Icons.local_shipping_outlined, total: _sum(purchases, 'total'), count: purchases.length, tone: 'warning', children: [
            for (final p in purchases)
              _txn(or(p['supplier_name'], 'Supplier'), toNum(p['total']), timeOf(p['created_at']), p['invoice_number'] != null ? 'Invoice #${p['invoice_number']}' : null,
                  names['${p['created_by']}'], 'warning', onTap: () => showPurchaseDetail(context, '${p['id']}')),
          ]),
          _Section(label: 'Expense', icon: Icons.account_balance_wallet_outlined, total: _sum(expenses, 'amount'), count: expenses.length, tone: 'danger', children: [
            for (final e in expenses)
              _txn(or(e['category'], 'Expense'), toNum(e['amount']), timeOf(e['created_at']), or(e['reference_no'], '').isNotEmpty ? 'Ref ${e['reference_no']}' : (or(e['notes'], '').isEmpty ? null : '${e['notes']}'),
                  names['${e['created_by']}'], 'danger'),
          ]),
        ]);
      },
    );
  }
}

class _EmployeeTab extends StatelessWidget {
  final String date;
  const _EmployeeTab({super.key, required this.date});
  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.allowed.contains('employees')) return const _StateMsg('You do not have access to Employee Management data.');
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait<dynamic>([
        fetchAllRows(() => db.from('employee_entries').select('id,employee_id,entry_type,amount,txn_date,notes,created_at,created_by, employees(name)').eq('is_deleted', false).eq('txn_date', date).order('created_at')),
        profileNames(),
      ]),
      builder: (context, r, _) {
        final entries = r[0] as List<Map<String, dynamic>>;
        final names = r[1] as Map<String, String>;
        final given = entries.where((e) => e['entry_type'] == 'given').toList();
        final received = entries.where((e) => e['entry_type'] == 'received').toList();
        List<Widget> groups(List<Map<String, dynamic>> l, String tone) => [
              for (final g in _groupBy(l, (e) => '${e['employee_id']}').entries)
                _group(or((g.value.first['employees'] as Map?)?['name'], 'Unknown Employee'), _sum(g.value, 'amount'), tone, [
                  for (final e in g.value)
                    _txn(or(e['notes'], tone == 'danger' ? 'Money Given' : 'Money Received'), toNum(e['amount']), timeOf(e['created_at']), null, names['${e['created_by']}'], tone),
                ]),
            ];
        return ListView(padding: const EdgeInsets.all(12), children: [
          _Section(label: 'Today Given', icon: Icons.volunteer_activism_outlined, total: _sum(given, 'amount'), count: given.length, tone: 'danger', children: groups(given, 'danger')),
          _Section(label: 'Today Receivable', icon: Icons.payments_outlined, total: _sum(received, 'amount'), count: received.length, tone: 'success', children: groups(received, 'success')),
        ]);
      },
    );
  }
}

class _CompanyTab extends StatelessWidget {
  final String date;
  const _CompanyTab({super.key, required this.date});
  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.allowed.contains('company-transactions')) return const _StateMsg('You do not have access to Company Transaction data.');
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait<dynamic>([
        fetchAllRows(() => db.from('company_transactions').select('id,txn_type,category,amount,notes,txn_date,created_at,created_by').eq('is_deleted', false).eq('txn_date', date).order('created_at')),
        profileNames(),
      ]),
      builder: (context, r, _) {
        final txns = r[0] as List<Map<String, dynamic>>;
        final names = r[1] as Map<String, String>;
        final income = txns.where((t) => t['txn_type'] == 'income').toList();
        final expense = txns.where((t) => t['txn_type'] == 'expense').toList();
        List<Widget> groups(List<Map<String, dynamic>> l, String tone) => [
              for (final g in _groupBy(l, (t) => or(t['category'], 'Other')).entries)
                _group(g.key, _sum(g.value, 'amount'), tone, [
                  for (final t in g.value) _txn(or(t['notes'], g.key), toNum(t['amount']), timeOf(t['created_at']), null, names['${t['created_by']}'], tone),
                ]),
            ];
        return ListView(padding: const EdgeInsets.all(12), children: [
          _Section(label: 'Income', icon: Icons.trending_up, total: _sum(income, 'amount'), count: income.length, tone: 'success', children: groups(income, 'success')),
          _Section(label: 'Expense', icon: Icons.trending_down, total: _sum(expense, 'amount'), count: expense.length, tone: 'danger', children: groups(expense, 'danger')),
        ]);
      },
    );
  }
}
