// Employee wallet: port of employee-wallet-mine.tsx, employee-wallet-all.tsx, employee-expense-dialog.tsx,
// lib/employee-wallet.ts and routes/_app/my-expenses.tsx.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/widgets.dart';
import '../../ui/offline_bar.dart';

String riyadhMonth() => riyadhToday().substring(0, 7);
String addDaysYmd(String d, int n) => ymd(DateTime.parse(d).add(Duration(days: n)));

class WalletTotals {
  double deposit = 0, expense = 0, depositMonth = 0, expenseMonth = 0;
  double get balance => deposit - expense;
}

WalletTotals computeWalletTotals(List<Map<String, dynamic>> rowsL) {
  final m = riyadhMonth();
  final t = WalletTotals();
  for (final r in rowsL) {
    final a = toNum(r['amount']).toDouble();
    if (r['kind'] == 'deposit') {
      if (r['status'] == 'verified') {
        t.deposit += a;
        if ('${r['txn_date']}'.startsWith(m)) t.depositMonth += a;
      }
    } else {
      // A rejected expense was not accepted, so it must not reduce the balance.
      if (r['status'] == 'rejected') continue;
      t.expense += a;
      if ('${r['txn_date']}'.startsWith(m)) t.expenseMonth += a;
    }
  }
  return t;
}

const walletCols = 'id, employee_id, kind, status, amount, category, note, txn_date, attachment_url, created_at, created_by';

/// /my-expenses route.
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});
  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final a = AppSession.instance.access!;
  String tab = 'all';
  @override
  Widget build(BuildContext context) {
    final reviewer = a.isAdmin || a.isManager;
    if (!reviewer) return const MyWallet();
    return FutureBuilder<Map<String, dynamic>?>(
      future: db.from('employees').select('id, name, shop_name').eq('user_id', AppSession.instance.user!.id).maybeSingle(),
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Loading();
        if (s.data == null) return const AllWallets();
        return Column(children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: SegmentedButton<String>(
              segments: [ButtonSegment(value: 'all', label: Text(tr('All employees'))), ButtonSegment(value: 'mine', label: Text(tr('My Wallet')))],
              selected: {tab},
              onSelectionChanged: (v) => setState(() => tab = v.first),
            ),
          ),
          Expanded(child: tab == 'all' ? const AllWallets() : const MyWallet()),
        ]);
      },
    );
  }
}

class MyWallet extends StatefulWidget {
  const MyWallet({super.key});
  @override
  State<MyWallet> createState() => _MyWalletState();
}

class _MyWalletState extends State<MyWallet> {
  String filter = 'month';
  String from = riyadhToday(), to = riyadhToday();
  final key = GlobalKey<AsyncBodyState<(Map<String, dynamic>?, List<Map<String, dynamic>>)>>();

  Future<(Map<String, dynamic>?, List<Map<String, dynamic>>)> _load() async {
    final emp = await db.from('employees').select('id, name, shop_name').eq('user_id', AppSession.instance.user!.id).maybeSingle();
    if (emp == null) return (null, <Map<String, dynamic>>[]);
    final r = rows(await db.from('employee_expenses').select(walletCols).eq('employee_id', emp['id']).eq('is_deleted', false).order('txn_date', ascending: false).order('created_at', ascending: false));
    return (emp, r);
  }

  @override
  Widget build(BuildContext context) => AsyncBody(
        key: key,
        load: _load,
        builder: (context, d, reload) {
          final (emp, all) = d;
          if (emp == null) {
            return ListView(children: [
              EmptyState('Employee profile connection needs repair.\nThis sign-in is not connected to an employee record. Please contact your administrator.', icon: Lucide.receipt),
            ]);
          }
          final t = computeWalletTotals(all);
          final today = riyadhToday();
          final list = switch (filter) {
            'all' => all,
            'custom' => all.where((r) => '${r['txn_date']}'.compareTo(from) >= 0 && '${r['txn_date']}'.compareTo(to) <= 0).toList(),
            'week' => all.where((r) => '${r['txn_date']}'.compareTo(addDaysYmd(today, -7)) >= 0).toList(),
            'today' => all.where((r) => '${r['txn_date']}'.compareTo(today) >= 0).toList(),
            _ => all.where((r) => '${r['txn_date']}'.compareTo('${today.substring(0, 7)}-01') >= 0).toList(),
          };
          final uid = AppSession.instance.user!.id;
          bool canEdit(Map r) {
            final c = DateTime.tryParse('${r['created_at']}');
            return c != null && DateTime.now().difference(c) < const Duration(hours: 24) && r['created_by'] == uid;
          }

          return Scaffold(
            backgroundColor: Colors.transparent,
            floatingActionButton: FloatingActionButton.extended(heroTag: null, 
              key: const Key('wallet-add-expense'),
              onPressed: () async {
                final k = await showModalBottomSheet<String>(
                  context: context,
                  builder: (c) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(leading: const Icon(Lucide.receipt), title: Text(tr('Add Expense')), onTap: () => Navigator.pop(c, 'expense')),
                      ListTile(leading: const Icon(Lucide.piggyBank), title: Text(tr('Add Deposit')), onTap: () => Navigator.pop(c, 'deposit')),
                    ]),
                  ),
                );
                if (k != null && context.mounted && await openWalletEntry(context, '${emp['id']}', kind: k)) reload();
              },
              icon: const Icon(Lucide.plus),
              label: Text(tr('Add')),
            ),
            body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 100), children: [
              Text(tr('My Wallet'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              Text('${emp['name']}${emp['shop_name'] != null ? ' · ${emp['shop_name']}' : ''}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: StatTile('Balance', t.balance, icon: Lucide.wallet)),
                const SizedBox(width: 8),
                Expanded(child: StatTile('Deposit this month', t.depositMonth, color: AppColors.success)),
                const SizedBox(width: 8),
                Expanded(child: StatTile('Expense this month', t.expenseMonth, color: AppColors.danger)),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                for (final o in const [['today', 'Today'], ['week', 'Week'], ['month', 'Month'], ['all', 'All'], ['custom', 'Custom']])
                  ChoicePill(label: Text(tr(o[1])), selected: filter == o[0], onSelected: (_) => setState(() => filter = o[0])),
              ]),
              if (filter == 'custom')
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.parse(from)); if (x != null) setState(() => from = ymd(x)); }, child: Text(from))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.parse(to)); if (x != null) setState(() => to = ymd(x)); }, child: Text(to))),
                ]),
              const SizedBox(height: 8),
              if (list.isEmpty) EmptyState('No wallet entries yet.'),
              for (final r in list) walletRow(context, r, onTap: () => _detail(context, r, emp, canEdit(r), reload)),
            ]),
          );
        },
      );

  void _detail(BuildContext context, Map<String, dynamic> r, Map emp, bool canEdit, Future<void> Function() reload) => showSheet(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text(tr(r['kind'] == 'deposit' ? 'Deposit' : 'Expense'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          KV('Date', '${r['txn_date']}'),
          KV('Amount', sar(r['amount']), bold: true),
          if (r['category'] != null) KV('Category', '${r['category']}'),
          KV('Status', '${r['status']}'),
          if ('${r['note'] ?? ''}'.isNotEmpty) KV('Note', '${r['note']}'),
          AttachmentView(r['attachment_url']?.toString()),
          if (canEdit) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(c);
                    if (await openWalletEntry(context, '${emp['id']}', entry: r)) reload();
                  },
                  icon: const Icon(Lucide.pencil),
                  label: Text(tr('Edit')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: solidButton(AppColors.danger),
                  onPressed: () async {
                    if (!await confirm(c, 'Delete this entry?', danger: true, ok: 'Delete')) return;
                    try {
                      await db.from('employee_expenses').delete().eq('id', r['id']);
                      toast('Entry deleted');
                      if (c.mounted) Navigator.pop(c);
                      reload();
                    } catch (e) {
                      toastError(e);
                    }
                  },
                  icon: const Icon(Lucide.trash2),
                  label: Text(tr('Delete')),
                ),
              ),
            ]),
          ],
        ]),
      );
}

Widget walletRow(BuildContext context, Map<String, dynamic> r, {VoidCallback? onTap, String? who, Widget? trailing}) {
  final dep = r['kind'] == 'deposit';
  final pending = r['status'] == 'pending';
  return Card(
    margin: const EdgeInsets.only(bottom: 6),
    child: ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: (dep ? AppColors.success : AppColors.danger).withValues(alpha: 0.1),
        child: Icon(dep ? Lucide.arrowDownLeft : Lucide.arrowUpRight, color: dep ? AppColors.success : AppColors.danger, size: 18),
      ),
      title: Text(who ?? tr(dep ? 'Deposit' : (r['category']?.toString() ?? 'Expense')), maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${r['txn_date']}${'${r['note'] ?? ''}'.isNotEmpty ? ' · ${r['note']}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing ??
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(sar(r['amount']), style: TextStyle(fontWeight: FontWeight.w700, color: dep ? AppColors.success : AppColors.danger)),
            if (pending) const Pill('Pending', color: AppColors.warning),
            offlineTagFor(r),
          ]),
    ),
  );
}

/// employee-expense-dialog.tsx — receipt photo required, deposits by non-admins are pending.
Future<bool> openWalletEntry(BuildContext context, String employeeId, {String kind = 'expense', Map<String, dynamic>? entry}) async {
  final r = await pushSheet<bool>(context, (_) => _WalletEntryForm(employeeId, kind, entry));
  return r == true;
}

class _WalletEntryForm extends StatefulWidget {
  final String employeeId, initialKind;
  final Map<String, dynamic>? entry;
  const _WalletEntryForm(this.employeeId, this.initialKind, this.entry);
  @override
  State<_WalletEntryForm> createState() => _WalletEntryFormState();
}

class _WalletEntryFormState extends State<_WalletEntryForm> {
  late String kind = widget.entry?['kind']?.toString() ?? widget.initialKind;
  late final amount = TextEditingController(text: widget.entry == null ? '' : '${widget.entry!['amount']}');
  late final note = TextEditingController(text: '${widget.entry?['note'] ?? ''}');
  late String date = widget.entry?['txn_date']?.toString() ?? riyadhToday();
  late String? category = widget.entry?['category']?.toString();
  late String? keepUrl = widget.entry?['attachment_url']?.toString();
  PickedFile? file;
  List<Map<String, dynamic>> cats = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    db.from('employee_expense_categories').select('id, name, is_active').eq('is_active', true).order('sort_order').order('name').then((c) {
      if (!mounted) return;
      setState(() {
        cats = rows(c);
        if (widget.entry == null && kind == 'expense' && category == null && cats.isNotEmpty) category = '${cats.first['name']}';
      });
    });
  }

  Future<void> _save() async {
    final amt = double.tryParse(amount.text) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    if (kind == 'expense' && (category == null || category!.isEmpty)) return toast('Select a category', error: true);
    if (file == null && keepUrl == null) return toast('Receipt photo is required', error: true);
    if (file != null && file!.ext == 'pdf') return toast('Only images are allowed', error: true);
    setState(() => busy = true);
    try {
      var url = keepUrl;
      if (file != null) url = await uploadAttachment(file!, 'employee-expenses');
      final isAdmin = AppSession.instance.access!.isAdmin;
      final status = kind == 'deposit' && !isAdmin ? 'pending' : 'verified';
      final payload = {
        'employee_id': widget.employeeId, 'kind': kind, 'status': status, 'amount': amt,
        'category': kind == 'expense' ? category : null, 'note': note.text.trim(), 'txn_date': date, 'attachment_url': url,
      };
      final uid = AppSession.instance.user!.id;
      if (widget.entry != null) {
        await db.from('employee_expenses').update(payload).eq('id', widget.entry!['id']);
      } else {
        await db.from('employee_expenses').insert({...payload, 'created_by': uid, 'user_id': uid}).select('id').single();
      }
      toast(widget.entry != null
          ? 'Wallet entry updated'
          : (status == 'pending' ? 'Deposit submitted — pending admin verification' : (kind == 'deposit' ? 'Deposit saved' : 'Expense saved')));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr(widget.entry != null ? 'Edit wallet entry' : (kind == 'deposit' ? 'Add Deposit' : 'Add Expense')))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<String>(
            segments: [ButtonSegment(value: 'expense', label: Text(tr('Expense'))), ButtonSegment(value: 'deposit', label: Text(tr('Deposit')))],
            selected: {kind},
            onSelectionChanged: (v) => setState(() => kind = v.first),
          ),
          FieldLabel('Amount'),
          TextField(
            key: const Key('w-amount'),
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(prefixText: 'SAR  '),
          ),
          if (kind == 'expense') ...[
            FieldLabel('Category'),
            DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, 
              initialValue: cats.any((c) => c['name'] == category) ? category : null,
              items: [for (final c in cats) DropdownMenuItem(value: '${c['name']}', child: Text('${c['name']}'))],
              onChanged: (v) => setState(() => category = v),
            ),
          ],
          FieldLabel('Date'),
          OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.parse(date)); if (x != null) setState(() => date = ymd(x)); }, child: Text(fmtDate(date))),
          FieldLabel('Note'),
          TextField(controller: note, minLines: 2, maxLines: 4),
          FieldLabel('Receipt photo'),
          OutlinedButton.icon(
            icon: const Icon(Lucide.camera),
            label: Text(file?.name ?? (keepUrl != null ? tr('Change photo') : tr('Take or choose photo'))),
            onPressed: () async {
              final f = await pickAttachment(context, allowPdf: false);
              if (f != null) setState(() => file = f);
            },
          ),
          if (file != null) Padding(padding: const EdgeInsets.only(top: 8), child: Image.memory(file!.bytes, height: 180, fit: BoxFit.contain)),
          if (file == null && keepUrl != null) AttachmentView(keepUrl),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(key: const Key('w-save'), onPressed: busy ? null : _save, child: Text(tr(busy ? 'Saving…' : 'Save'))),
          ),
        ),
      );
}

/// Admin/manager view of every linked employee's wallet.
class AllWallets extends StatefulWidget {
  const AllWallets({super.key});
  @override
  State<AllWallets> createState() => _AllWalletsState();
}

class _AllWalletsState extends State<AllWallets> {
  bool showFilters = false;
  String preset = 'month', emp = 'all', shop = 'all', cat = 'all', kind = 'all', search = '';
  late String from, to;
  int reload = 0;

  @override
  void initState() {
    super.initState();
    _apply('month');
  }

  void _apply(String p) {
    preset = p;
    final today = riyadhToday();
    if (p == 'custom') return;
    if (p == 'today') {
      from = today;
      to = today;
    } else if (p == 'yesterday') {
      from = to = addDaysYmd(today, -1);
    } else if (p == 'week') {
      from = addDaysYmd(today, -6);
      to = today;
    } else {
      from = '${today.substring(0, 7)}-01';
      to = today;
    }
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<List<Map<String, dynamic>>>>(
        key: ValueKey('$from$to$reload'),
        load: () async {
          final r = await Future.wait<dynamic>([
            db.from('employees').select('id, name, shop_id, shop_name, user_id').eq('is_deleted', false).not('user_id', 'is', null).order('name'),
            db.from('employee_expense_categories').select('id, name').order('sort_order'),
            db.from('employee_expenses').select(walletCols).eq('is_deleted', false).gte('txn_date', from).lte('txn_date', to).order('txn_date', ascending: false).order('created_at', ascending: false),
          ]);
          return [rows(r[0]), rows(r[1]), rows(r[2])];
        },
        builder: (context, d, reloadFn) {
          final emps = {for (final e in d[0]) '${e['id']}': e};
          final shops = <String, String>{for (final e in d[0]) if (e['shop_id'] != null && e['shop_name'] != null) '${e['shop_id']}': '${e['shop_name']}'};
          final q = search.trim().toLowerCase();
          final list = d[2].where((x) {
            final e = emps['${x['employee_id']}'];
            if (e == null) return false;
            if (emp != 'all' && x['employee_id'] != emp) return false;
            if (shop != 'all' && e['shop_id'] != shop) return false;
            if (cat != 'all' && x['category'] != cat) return false;
            if (kind != 'all' && x['kind'] != kind) return false;
            if (q.isNotEmpty && !'${e['name']} ${x['note']} ${x['amount']}'.toLowerCase().contains(q)) return false;
            return true;
          }).toList();
          final t = computeWalletTotals(list);
          String nameOf(dynamic id) => '${emps['$id']?['name'] ?? '—'}';
          return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
            Align(
              alignment: Alignment.centerRight,
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(tr('BALANCE'), style: TextStyle(fontSize: 10, letterSpacing: .5, color: AppColors.muted)),
                Money(t.balance, size: 18, color: t.balance >= 0 ? AppColors.primary : AppColors.danger),
              ]),
            ),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final o in const [['today', 'Today'], ['yesterday', 'Yesterday'], ['week', 'This Week'], ['month', 'This Month'], ['custom', 'Custom']])
                    ChoicePill(label: Text(tr(o[1])), selected: preset == o[0], onSelected: (_) => setState(() => _apply(o[0]))),
                ]),
              ),
              PopupMenuButton<String>(
                onSelected: (v) => v == 'filters' ? setState(() => showFilters = !showFilters) : _export(v, list, nameOf),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'filters', child: Text(tr('Filter'))),
                  PopupMenuItem(value: 'pdf', child: Text(tr('Export PDF'))),
                  PopupMenuItem(value: 'xlsx', child: Text(tr('Export Excel'))),
                  PopupMenuItem(value: 'share', child: Text(tr('Share Report'))),
                ],
                child: Container(width: 34, height: 34, decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)), child: Icon(Lucide.ellipsisVertical, size: 18, color: AppColors.foreground)),
              ),
            ]),
            if (preset == 'custom') ...[
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: DateField(label: 'From', value: from, onChanged: (v) => setState(() => from = v))),
                const SizedBox(width: 8),
                Expanded(child: DateField(label: 'To', value: to, onChanged: (v) => setState(() => to = v))),
              ]),
            ],
            if (showFilters) ...[
              const SizedBox(height: 6),
              TextField(decoration: InputDecoration(prefixIcon: const Icon(Lucide.search), hintText: tr('Search')), onChanged: (v) => setState(() => search = v)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: _dd('Employee', emp, {'all': 'All', for (final e in d[0]) '${e['id']}': '${e['name']}'}, (v) => setState(() => emp = v))),
                const SizedBox(width: 6),
                Expanded(child: _dd('Type', kind, const {'all': 'All', 'expense': 'Expense', 'deposit': 'Deposit'}, (v) => setState(() => kind = v))),
              ]),
              Row(children: [
                Expanded(child: _dd('Shop', shop, {'all': 'All', ...shops}, (v) => setState(() => shop = v))),
                const SizedBox(width: 6),
                Expanded(child: _dd('Category', cat, {'all': 'All', for (final c in d[1]) '${c['name']}': '${c['name']}'}, (v) => setState(() => cat = v))),
              ]),
            ],
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: StatTile('Deposit', t.deposit, color: AppColors.success)),
              const SizedBox(width: 6),
              Expanded(child: StatTile('Expense', t.expense, color: AppColors.danger)),
              const SizedBox(width: 6),
              Expanded(child: StatTile('Records', list.length, money: false)),
            ]),
            const SizedBox(height: 8),
            ...() {
              final wal = <String, ({double dep, double exp, int pending})>{};
              for (final r in d[2]) {
                final k = '${r['employee_id']}';
                final c = wal[k] ?? (dep: 0.0, exp: 0.0, pending: 0);
                wal[k] = r['kind'] == 'deposit'
                    ? (dep: c.dep + (r['status'] == 'verified' ? toNum(r['amount']).toDouble() : 0), exp: c.exp, pending: c.pending + (r['status'] == 'pending' ? 1 : 0))
                    : (dep: c.dep, exp: c.exp + toNum(r['amount']).toDouble(), pending: c.pending);
              }
              final per = <String, ({double total, int count})>{};
              for (final x in list) {
                final c = per['${x['employee_id']}'] ?? (total: 0.0, count: 0);
                per['${x['employee_id']}'] = (total: c.total + toNum(x['amount']).toDouble(), count: c.count + 1);
              }
              final order = per.entries.toList()..sort((a, b) => b.value.total.compareTo(a.value.total));
              if (order.isEmpty) return <Widget>[];
              return <Widget>[
                const Eyebrow('By employee'),
                for (final e in order)
                  () {
                    final em = emps[e.key];
                    final w = wal[e.key] ?? (dep: 0.0, exp: 0.0, pending: 0);
                    final bal = w.dep - w.exp;
                    return Panel(
                      padding: EdgeInsets.zero,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        leading: CircleAvatar(backgroundColor: AppColors.primary.withValues(alpha: .1), child: Text('${em?['name'] ?? '?'}'.characters.first, style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700))),
                        title: Row(children: [
                          Flexible(child: Text('${em?['name'] ?? 'Unknown'}', overflow: TextOverflow.ellipsis)),
                          if (w.pending > 0) Padding(padding: const EdgeInsets.only(left: 6), child: Pill('${w.pending} ${tr('pending')}', color: AppColors.warning)),
                        ]),
                        subtitle: Text('${em?['shop_name'] ?? '—'} · ${e.value.count} ${tr('in range')}', style: const TextStyle(fontSize: 11)),
                        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(tr('WALLET'), style: TextStyle(fontSize: 9, color: AppColors.muted)),
                          Text(sar(bal), style: TextStyle(fontWeight: FontWeight.w700, color: bal >= 0 ? AppColors.primary : AppColors.danger)),
                        ]),
                        onTap: () => setState(() => emp = e.key),
                      ),
                    );
                  }(),
                const SizedBox(height: 8),
              ];
            }(),
            Eyebrow('${tr('All transactions')} (${list.length})'),
            if (list.isEmpty) EmptyState('No transactions match these filters.'),
            for (final x in list)
              walletRow(
                context,
                x,
                who: '${emps['${x['employee_id']}']?['name']} · ${tr(x['kind'] == 'deposit' ? 'Deposit' : or(x['category'], 'Expense'))}',
                onTap: () => showSheet(context, (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
                      Text('${emps['${x['employee_id']}']?['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      KV('Date', '${x['txn_date']}'),
                      KV('Type', tr(x['kind'] == 'deposit' ? 'Deposit' : 'Expense')),
                      KV('Amount', sar(x['amount']), bold: true),
                      if (x['category'] != null) KV('Category', '${x['category']}'),
                      KV('Status', '${x['status']}'),
                      if ('${x['note'] ?? ''}'.isNotEmpty) KV('Note', '${x['note']}'),
                      AttachmentView(x['attachment_url']?.toString()),
                    ])),
                trailing: x['kind'] == 'deposit' && x['status'] == 'pending'
                    ? IconButton(
                        tooltip: tr('Verify'),
                        icon: const Icon(Lucide.badgeCheck, color: AppColors.success),
                        onPressed: () async {
                          try {
                            await db.from('employee_expenses').update({
                              'status': 'verified', 'verified_by': AppSession.instance.user!.id, 'verified_at': DateTime.now().toUtc().toIso8601String(),
                            }).eq('id', x['id']);
                            toast('Deposit verified');
                            setState(() => reload++);
                          } catch (e) {
                            toastError(e);
                          }
                        },
                      )
                    : null,
              ),
          ]);
        },
      );

  Future<void> _export(String how, List<Map<String, dynamic>> list, String Function(dynamic) nameOf) async {
    final t = computeWalletTotals(list);
    try {
      if (how == 'pdf') {
        await sharePdf('employee-wallet-$from-$to.pdf', [
          pdfHeader('Employee Wallet Report', subtitle: '$from → $to'),
          pdfTable(['Date', 'Employee', 'Type', 'Category', 'Amount', 'Note'], [
            for (final r in list) ['${r['txn_date']}', nameOf(r['employee_id']), r['kind'] == 'deposit' ? 'Deposit' : 'Expense', '${r['category'] ?? '-'}', xMoney(r['amount']), '${r['note'] ?? ''}'],
          ], right: {4}, widths: {0: 1.2, 1: 1.6, 2: 1, 3: 1.2, 4: 1, 5: 2.5}),
          pdfSummary([['Total Deposit', 'SAR ${xMoney(t.deposit)}'], ['Total Expense', 'SAR ${xMoney(t.expense)}'], ['Wallet Balance', 'SAR ${xMoney(t.balance)}']]),
        ]);
      } else if (how == 'xlsx') {
        await shareExcel('employee-wallet-$from-$to.xlsx', {
          'Wallet': [
            ['Date', 'Employee', 'Type', 'Category', 'Amount', 'Status', 'Note'],
            for (final r in list) [r['txn_date'], nameOf(r['employee_id']), r['kind'] == 'deposit' ? 'Deposit' : 'Expense', r['category'], toNum(r['amount']), r['status'], r['note']],
          ],
        });
      } else {
        final b = StringBuffer('*Employee Wallet Report*\n$from → $to\n\n');
        for (final r in list) {
          b.writeln('${r['txn_date']} · ${nameOf(r['employee_id'])} · ${r['kind'] == 'deposit' ? 'Deposit' : (r['category'] ?? 'Expense')} · SAR ${xMoney(r['amount'])}');
        }
        b.writeln('\nDeposit: SAR ${xMoney(t.deposit)}\nExpense: SAR ${xMoney(t.expense)}\nBalance: SAR ${xMoney(t.balance)}');
        await Share.share(b.toString());
      }
    } catch (e) {
      toastError(e);
    }
  }

  Widget _dd(String label, String v, Map<String, String> items, ValueChanged<String> on) => Labeled(tr(label), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
        key: ValueKey('$label/$v'),
        initialValue: items.containsKey(v) ? v : 'all',
        isExpanded: true,
        decoration: InputDecoration(),
        items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value), overflow: TextOverflow.ellipsis))],
        onChanged: (x) => on(x ?? 'all'),
      ));
}
