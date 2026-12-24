// Employee wallet: port of employee-wallet-mine.tsx, employee-wallet-all.tsx, employee-expense-dialog.tsx,
// lib/employee-wallet.ts and routes/_app/my-expenses.tsx.
import 'package:flutter/material.dart';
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
import '../pages.dart';
import 'employees_screen.dart';
import '../../core/num_input.dart';
import '../../data/books.dart';

part 'wallet_all_wallets.dart';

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

Future<void> openEmployeePage(BuildContext context, String id, String name) => openPage(context, name, (c) => EmployeeProfile(employeeId: id, initialTab: 1));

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
            child: SegmentTabs(items: [
              ['all', 'All employees'],
              ['mine', 'My Wallet']
            ], value: tab, onChanged: (v) => setState(() => tab = v)),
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
    final r = rows(await db
        .from('employee_expenses')
        .select(walletCols)
        .eq('employee_id', emp['id'])
        .eq('is_deleted', false)
        .order('txn_date', ascending: false)
        .order('created_at', ascending: false));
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
              EmptyState('Employee profile connection needs repair.\nThis sign-in is not connected to an employee record. Please contact your administrator.',
                  icon: Lucide.receipt),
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

          Future<void> add(String kind) async {
            if (await openWalletEntry(context, '${emp['id']}', kind: kind)) reload();
          }

          Widget tile(String label, num v, Color c) => Expanded(
                child: Panel(
                  margin: EdgeInsets.zero,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [SmallCaps(label), const SizedBox(height: 3), Money(v, decimals: true, size: 16, color: c)]),
                ),
              );
          final good = t.balance >= 0, tone = good ? AppColors.primary : AppColors.danger;
          return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
            Text(tr('My Wallet'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            Text('${emp['name']}${emp['shop_name'] != null ? ' · ${emp['shop_name']}' : ''}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: tone.withValues(alpha: .05), borderRadius: BorderRadius.circular(16), border: Border.all(color: tone.withValues(alpha: .4))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SmallCaps('Wallet Balance', icon: Lucide.wallet),
                const SizedBox(height: 3),
                Money(t.balance, decimals: true, size: 22, color: tone),
                const SizedBox(height: 4),
                Text(tr(good ? 'You are still holding this much company money.' : 'The company owes you this amount.'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [tile('Total Deposit', t.deposit, AppColors.success), const SizedBox(width: 8), tile('Total Expense', t.expense, AppColors.danger)]),
            const SizedBox(height: 8),
            Row(children: [
              tile('Deposit (This Month)', t.depositMonth, AppColors.success),
              const SizedBox(width: 8),
              tile('Expense (This Month)', t.expenseMonth, AppColors.danger)
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: OutlinedButton.icon(
                      key: const Key('wallet-add-expense'),
                      onPressed: () => add('expense'),
                      icon: const Icon(Lucide.circleArrowUp, size: 17, color: AppColors.danger),
                      label: Text(tr('New Expense')))),
              const SizedBox(width: 8),
              Expanded(
                  child: OutlinedButton.icon(
                      key: const Key('wallet-add-deposit'),
                      onPressed: () => add('deposit'),
                      icon: const Icon(Lucide.circleArrowDown, size: 17, color: AppColors.success),
                      label: Text(tr('New Deposit')))),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final o in const [
                ['today', 'Today'],
                ['week', 'This Week'],
                ['month', 'This Month'],
                ['custom', 'Custom'],
                ['all', 'All']
              ])
                ChoicePill(label: Text(tr(o[1])), selected: filter == o[0], onSelected: (_) => setState(() => filter = o[0])),
            ]),
            if (filter == 'custom')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(child: DateField(label: '', value: from, onChanged: (v) => setState(() => from = v))),
                  const SizedBox(width: 8),
                  Expanded(child: DateField(label: '', value: to, onChanged: (v) => setState(() => to = v))),
                ]),
              ),
            const SizedBox(height: 8),
            if (list.isEmpty) EmptyState('No transactions in this range.'),
            for (final r in list)
              walletRow(
                context,
                r,
                boxed: true,
                onTap: () => openWalletDetail(context, r, '${emp['name']}'),
                menu: !canEdit(r)
                    ? null
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        SquareAct(Lucide.pencil, () async {
                          if (await openWalletEntry(context, '${emp['id']}', entry: r)) reload();
                        }),
                        SquareAct(Lucide.trash2, () async {
                          if (!await confirm(context, 'Delete this wallet entry?',
                              message: 'This only removes the wallet record. It does not affect any company accounting.', danger: true, ok: 'Delete')) {
                            return;
                          }
                          try {
                            await Books.wallet.remove(r['id']);
                            toast('Entry deleted');
                            reload();
                          } catch (e) {
                            toastError(e);
                          }
                        }, color: AppColors.danger),
                      ]),
              ),
          ]);
        },
      );
}

/// Icon button without a frame, small enough for list rows.
class SquareAct extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;
  const SquareAct(this.icon, this.onTap, {super.key, this.color});
  @override
  Widget build(BuildContext context) => InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(width: 34, height: 36, child: Icon(icon, size: 15, color: color ?? AppColors.muted)));
}

void openWalletDetail(BuildContext context, Map<String, dynamic> r, String who) => showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        MoneyHead(r['kind'] == 'deposit' ? 'Deposit' : 'Expense', toNum(r['amount']), isIn: r['kind'] == 'deposit', tag: who),
        BoxCard(children: [
          IconFact(Lucide.calendarDays, 'Date', fmtDate(r['txn_date'])),
          if (r['category'] != null) IconFact(Lucide.fileText, 'Category', '${r['category']}'),
          IconFact(Lucide.badgeCheck, 'Status', tr('${r['status']}'.isEmpty ? '—' : '${'${r['status']}'[0].toUpperCase()}${'${r['status']}'.substring(1)}')),
          if ('${r['note'] ?? ''}'.isNotEmpty) IconFact(Lucide.fileText, 'Note', '${r['note']}'),
        ]),
        const SizedBox(height: 12),
        AttachmentView(r['attachment_url']?.toString()),
      ]),
    );

/// One wallet line. [boxed]: own card (wallet pages), otherwise a plain divided row (employee page).
Widget walletRow(BuildContext context, Map<String, dynamic> r, {VoidCallback? onTap, String? who, Widget? menu, bool boxed = false}) {
  final dep = r['kind'] == 'deposit', c = dep ? AppColors.success : AppColors.danger;
  final row = Row(children: [
    Container(
      width: boxed ? 40 : 32,
      height: boxed ? 40 : 32,
      decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(boxed ? 13 : 11)),
      child: Icon(dep ? Lucide.circleArrowDown : Lucide.circleArrowUp, size: boxed ? 20 : 16, color: c),
    ),
    const SizedBox(width: 10),
    Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(
              child: Text(who ?? tr(dep ? 'Deposit' : or(r['category'], 'Expense')),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
          if (r['attachment_url'] != null) Padding(padding: const EdgeInsets.only(left: 5), child: Icon(Lucide.paperclip, size: 12, color: AppColors.muted)),
          if (r['status'] == 'pending')
            Padding(padding: const EdgeInsets.only(left: 6), child: TonePill(tr('Pending'), AppColors.warning, filled: true, icon: Lucide.clock)),
          offlineTagFor(r),
        ]),
        const SizedBox(height: 2),
        Text(
          [if (who != null) tr(dep ? 'Deposit' : or(r['category'], 'Expense')), fmtDate(r['txn_date']), if ('${r['note'] ?? ''}'.isNotEmpty) '${r['note']}']
              .join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ]),
    ),
    const SizedBox(width: 8),
    Money(r['amount'], decimals: true, size: boxed ? 15 : 13.5, color: c),
    if (menu != null) menu,
  ]);
  return boxed
      ? Panel(margin: const EdgeInsets.only(bottom: 6), onTap: onTap, child: row)
      : InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
            child: row,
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
    final amt = parseNum(amount.text) ?? 0;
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
        'employee_id': widget.employeeId,
        'kind': kind,
        'status': status,
        'amount': amt,
        'category': kind == 'expense' ? category : null,
        'note': note.text.trim(),
        'txn_date': date,
        'attachment_url': url,
      };
      final uid = AppSession.instance.user!.id;
      if (widget.entry != null) {
        await Books.wallet.change(widget.entry!['id'], payload);
      } else {
        await Books.wallet.addGet({...payload, 'created_by': uid, 'user_id': uid});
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
  void dispose() {
    for (final c in [amount, note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr(widget.entry != null ? 'Edit wallet entry' : (kind == 'deposit' ? 'New deposit' : 'New expense')))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), children: [
          if (widget.entry == null) ...[
            InOutTiles(outItem: const ('expense', 'Expense'), inItem: const ('deposit', 'Deposit'), value: kind, onChanged: (v) => setState(() => kind = v)),
            const SizedBox(height: 14),
          ],
          SarField('Amount (SAR) *', amount, fieldKey: const Key('w-amount')),
          if (kind == 'expense') ...[
            const SizedBox(height: 14),
            const FormLabel('Category *'),
            SelectBox(
                value: category,
                hint: 'Select category',
                options: [for (final c in cats) ('${c['name']}', '${c['name']}')],
                onChanged: (v) => setState(() => category = v)),
            if (cats.isEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(tr('No active categories. Ask admin to add some in Wallet → ⋮ → Expense Categories.'),
                      style: TextStyle(fontSize: 12, color: AppColors.muted))),
          ],
          const SizedBox(height: 14),
          const FormLabel('Date'),
          DateField(label: '', value: date, onChanged: (v) => setState(() => date = v)),
          const SizedBox(height: 14),
          const FormLabel('Note (optional)'),
          TextField(
              controller: note,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              decoration:
                  InputDecoration(counterText: '', hintText: tr(kind == 'deposit' ? 'Who gave you this money and why?' : 'What was this expense for?'))),
          const SizedBox(height: 14),
          const FormLabel('Receipt photo * (camera or gallery only)'),
          if (file != null)
            Align(
                alignment: Alignment.centerLeft,
                child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(file!.bytes, height: 150, fit: BoxFit.contain)))
          else if (keepUrl != null)
            AttachmentView(keepUrl),
          const SizedBox(height: 8),
          Row(children: [
            for (final (i, o) in const [('camera', Lucide.camera, 'Camera'), ('gallery', Lucide.images, 'Gallery')].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: Icon(o.$2, size: 16),
                  label: Text(tr(o.$3)),
                  onPressed: () async {
                    final f = await pickAttachmentFrom(o.$1);
                    if (f != null) safeSet(() => file = f);
                  },
                ),
              ),
            ],
          ]),
        ]),
        bottomNavigationBar: FormFooter(FilledButton(
            key: const Key('w-save'),
            onPressed: busy ? null : _save,
            child: Text(tr(busy
                ? 'Saving…'
                : widget.entry != null
                    ? 'Save changes'
                    : 'Save entry')))),
      );
}
