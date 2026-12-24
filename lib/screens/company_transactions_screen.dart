// Port of src/routes/_app/company-transactions.tsx
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/widgets.dart';
import '../core/num_input.dart';
import '../ui/kept_pages.dart';
import '../data/books.dart';

const incomeCategories = ['Rent Income', 'Commission', 'Rebate', 'Other'];
const expenseCategories = ['Vehicle Expense', 'Office Expense', 'Internet Bill', 'Government Fee', 'Salary', 'Maintenance', 'Other'];

({String from, String to}) resolvePeriod(String mode, String anchor, String cf, String ct) {
  final d = DateTime.parse(anchor);
  switch (mode) {
    case 'daily':
      return (from: anchor, to: anchor);
    case 'weekly':
      final start = d.subtract(Duration(days: d.weekday % 7)); // week starts Sunday like JS getDay()
      return (from: ymd(start), to: ymd(start.add(const Duration(days: 6))));
    case 'monthly':
      return (from: ymd(DateTime(d.year, d.month, 1)), to: ymd(DateTime(d.year, d.month + 1, 0)));
  }
  return (from: cf, to: ct);
}

class CompanyTransactionsScreen extends StatefulWidget {
  /// The day to open (from the search).
  static String? openDay;
  const CompanyTransactionsScreen({super.key});
  @override
  State<CompanyTransactionsScreen> createState() => _CompanyTransactionsScreenState();
}

class _CompanyTransactionsScreenState extends State<CompanyTransactionsScreen> {
  final a = AppSession.instance.access!;
  late String mode = CompanyTransactionsScreen.openDay == null ? 'monthly' : 'daily';
  late String anchor = CompanyTransactionsScreen.openDay ?? WorkingDate.instance.date, cf = anchor, ct = anchor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    PageShown.of(context);
    final d = CompanyTransactionsScreen.openDay;
    CompanyTransactionsScreen.openDay = null;
    if (d == null) return;
    mode = 'daily';
    anchor = d;
  }

  int reload = 0;

  @override
  Widget build(BuildContext context) {
    final p = resolvePeriod(mode, anchor, cf, ct);
    final monthKey = '${p.from.substring(0, 7)}-01';
    return AsyncBody<List<dynamic>>(
      key: ValueKey('${p.from}${p.to}$reload'),
      load: () => Future.wait<dynamic>([
        fetchAllRows(
            () => db
                .from('company_transactions')
                .select()
                .eq('is_deleted', false)
                .gte('txn_date', p.from)
                .lte('txn_date', p.to)
                .order('txn_date', ascending: false)
                .order('created_at', ascending: false)
                .order('id'),
            complete: true),
        db.from('company_opening_balances').select('amount').eq('month', monthKey).maybeSingle(),
      ]),
      builder: (context, d, _) {
        final list = rows(d[0]);
        final opening = toNum((d[1] as Map?)?['amount']).toDouble();
        final income = list.where((r) => r['txn_type'] == 'income').fold<double>(0, (s, r) => s + toNum(r['amount']));
        final expense = list.where((r) => r['txn_type'] == 'expense').fold<double>(0, (s, r) => s + toNum(r['amount']));
        final current = opening + income - expense;
        Widget tinted({required Color c, required IconData icon, required String title, Widget? trailing, required List<Widget> body}) => Panel(
              gradient: LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: .10), AppColors.card), AppColors.card]),
              borderColor: c.withValues(alpha: .25),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(icon, size: 14, color: c),
                  const SizedBox(width: 6),
                  Expanded(
                      child: Text(tr(title).toUpperCase(),
                          style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.foreground))),
                  if (trailing != null) trailing,
                ]),
                const SizedBox(height: 6),
                ...body,
              ]),
            );
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
            if (!UiPrefs.instance.aurora)
              Text(tr('Head office income & expenses — not linked to any shop.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Row(children: [
              Expanded(
                  child: OutlinedButton.icon(
                      key: const Key('ct-pdf'), onPressed: _exportPdf, icon: const Icon(Lucide.fileText, size: 17), label: Text(tr('Export PDF')))),
              const SizedBox(width: 8),
              Expanded(
                child: GradientButton('Add', key: const Key('ct-add'), icon: Lucide.plus, height: 46, onPressed: () async {
                  if (await _form(context)) safeSet(() => reload++);
                }),
              ),
            ]),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('Period').toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .4, color: AppColors.muted)),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  icon: const Icon(Lucide.chevronDown, size: 16),
                  isExpanded: true,
                  initialValue: mode,
                  items: [
                    for (final o in [
                      ['daily', 'Daily'],
                      ['weekly', 'Weekly'],
                      ['monthly', 'Monthly'],
                      ['custom', 'Custom Range']
                    ])
                      DropdownMenuItem(value: o[0], child: Text(tr(o[1])))
                  ],
                  onChanged: (v) => setState(() => mode = v ?? 'monthly'),
                ),
                const SizedBox(height: 10),
                if (mode != 'custom')
                  DateField(label: 'Anchor date', value: anchor, onChanged: (v) => setState(() => anchor = v))
                else
                  Row(children: [
                    Expanded(child: DateField(label: 'From', value: cf, onChanged: (v) => setState(() => cf = v))),
                    const SizedBox(width: 8),
                    Expanded(child: DateField(label: 'To', value: ct, onChanged: (v) => setState(() => ct = v))),
                  ]),
                const SizedBox(height: 6),
                Text('${tr('Showing')} ${p.from} → ${p.to}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            tinted(
              c: const Color(0xFFF59E0B),
              icon: Lucide.piggyBank,
              title: 'Opening Balance',
              trailing: a.isAdmin ? InkWell(onTap: () => _opening(monthKey, opening), child: Icon(Lucide.pencil, size: 17, color: AppColors.foreground)) : null,
              body: [
                Text(sar(opening), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFFC2410C))),
                Text('${tr('Carried forward · Month of')} ${monthKey.substring(0, 7)}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
            tinted(
              c: AppColors.primary,
              icon: Lucide.wallet,
              title: 'Final Business Profit',
              body: [
                Text('—', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.muted)),
                const SizedBox(height: 6),
                Row(children: [
                  for (final l in ['Shop Profit', 'Company Net']) ...[
                    if (l == 'Company Net') const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(8)),
                        child: Row(children: [
                          Expanded(child: Text(tr(l), style: TextStyle(fontSize: 12, color: AppColors.muted))),
                          Text('—', style: TextStyle(fontSize: 12, color: AppColors.muted))
                        ]),
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: 6),
                Text('${tr('Coming Soon')} · ${p.from} → ${p.to}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
            tinted(
              c: const Color(0xFF10B981),
              icon: Lucide.landmark,
              title: 'Current Company Balance',
              body: [
                Text(sar(current),
                    key: const Key('ct-current'),
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: current >= 0 ? AppColors.success : AppColors.danger)),
                Text(tr('Opening + Company Income − Company Expense'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
            Row(children: [
              for (final (i, x) in [
                ('Income', income, AppColors.success, Lucide.trendingUp),
                ('Expense', expense, AppColors.danger, Lucide.trendingDown),
                ('Net', income - expense, income - expense >= 0 ? AppColors.success : AppColors.danger, Lucide.wallet)
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Panel(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.all(10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [Icon(x.$4, size: 13, color: x.$3), const SizedBox(width: 5), Flexible(child: SmallCaps(x.$1))]),
                      const SizedBox(height: 4),
                      Money(x.$2, size: 14.5, color: x.$3),
                    ]),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 10),
            if (list.isEmpty)
              Panel(
                padding: const EdgeInsets.all(28),
                child: Column(children: [
                  Icon(Lucide.building2, size: 24, color: AppColors.muted.withValues(alpha: .6)),
                  const SizedBox(height: 8),
                  Text(tr('No company transactions in this period'),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 3),
                  Text(tr('Click Add to record income or expense.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
            MoreRows(
                count: list.length,
                row: (i) {
                  final r = list[i];
                  return _row(r);
                }),
          ]),
        );
      },
    );
  }

  Future<void> _edit(Map<String, dynamic> r) async {
    if (await _form(context, editing: r)) safeSet(() => reload++);
  }

  Future<bool> _delete(BuildContext c, Map<String, dynamic> r) async {
    if (!await confirm(c, 'Delete this transaction?',
        message: tr('The record will be moved to the recycle bin. Admins can restore it.'), danger: true, ok: 'Delete')) return false;
    try {
      await softDelete('company_transactions', '${r['id']}');
      toast('Deleted');
      safeSet(() => reload++);
      return true;
    } catch (e) {
      showActionError(e);
      return false;
    }
  }

  Widget _row(Map<String, dynamic> r) {
    final inc = r['txn_type'] == 'income', c = inc ? AppColors.success : AppColors.danger;
    Widget act(IconData icon, VoidCallback onTap, [Color? col]) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(width: 34, height: 32, child: Icon(icon, size: 15, color: col ?? AppColors.foreground)));
    return Panel(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      onTap: () => _open(r),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              TonePill(tr(inc ? 'Income' : 'Expense').toUpperCase(), c, filled: true, icon: inc ? Lucide.trendingUp : Lucide.trendingDown),
              const SizedBox(width: 8),
              Flexible(child: Text(fmtDate(r['txn_date']), maxLines: 1, style: TextStyle(fontSize: 12, color: AppColors.muted))),
            ]),
            const SizedBox(height: 6),
            Text(tr('${r['category']}'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            if ('${r['notes'] ?? ''}'.isNotEmpty)
              Text('${r['notes']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            if ('${r['attachment_url'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Lucide.paperclip, size: 12, color: AppColors.primary),
                  const SizedBox(width: 4),
                  Text(tr('Attachment'), style: TextStyle(fontSize: 12, color: AppColors.primary))
                ]),
              ),
          ]),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(sar(r['amount']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c)),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [act(Lucide.pencil, () => _edit(r)), act(Lucide.trash2, () => _delete(context, r), AppColors.danger)]),
        ]),
      ]),
    );
  }

  void _open(Map<String, dynamic> r) => showSheet(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          MoneyHead(r['txn_type'] == 'income' ? 'Income' : 'Expense', toNum(r['amount']), isIn: r['txn_type'] == 'income'),
          BoxCard(children: [
            IconFact(Lucide.calendarDays, 'Date', fmtDate(r['txn_date'])),
            IconFact(Lucide.tags, 'Category', tr('${r['category']}')),
            if ('${r['notes'] ?? ''}'.isNotEmpty) IconFact(Lucide.fileText, 'Notes', '${r['notes']}'),
          ]),
          const SizedBox(height: 10),
          AttachmentView(r['attachment_url']?.toString()),
          Wrap(spacing: 2, children: [
            TextButton.icon(
                onPressed: () => showEditHistory(context, 'company_transactions', '${r['id']}'),
                icon: const Icon(Lucide.history, size: 15),
                label: Text(tr('History'))),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(c);
                _edit(r);
              },
              icon: const Icon(Lucide.pencil, size: 15),
              label: Text(tr('Edit')),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                if (await _delete(c, r) && c.mounted) Navigator.pop(c);
              },
              icon: const Icon(Lucide.trash2, size: 15),
              label: Text(tr('Delete')),
            ),
          ]),
        ]),
      );

  Future<void> _opening(String monthKey, double current) async {
    final v = await askOpeningBalance(context, monthKey, current, note: "Carried forward from the previous month's Final Business Profit. Admins only.");
    if (v == null) return;
    final amt = parseNum(v.isEmpty ? '0' : v);
    if (amt == null) return toast('Enter a valid amount', error: true);
    try {
      await Books.openingBalances.put({'month': monthKey, 'amount': amt}, key: 'month');
      toast('Opening balance saved');
      safeSet(() => reload++);
    } catch (e) {
      toastError(e);
    }
  }

  bool _exporting = false;
  Future<void> _exportPdf() async {
    if (_exporting) return;
    _exporting = true;
    try {
      final r = rows(await fetchAllRows(
          () => db.from('company_transactions').select().eq('is_deleted', false).order('txn_date').order('created_at').order('id'),
          complete: true));
      final names = await profileNames();
      double inc = 0, exp = 0;
      final body = <List<String>>[];
      for (var i = 0; i < r.length; i++) {
        final x = r[i];
        final amt = toNum(x['amount']).toDouble();
        final isInc = x['txn_type'] == 'income';
        if (isInc) {
          inc += amt;
        } else {
          exp += amt;
        }
        final t = DateTime.tryParse('${x['created_at']}')?.toUtc().add(const Duration(hours: 3));
        body.add([
          '${i + 1}',
          '${x['txn_date']}',
          t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
          isInc ? 'Income' : 'Expense',
          '${x['category'] ?? ''}',
          '${x['notes'] ?? ''}',
          names['${x['created_by']}'] ?? '—',
          isInc ? xMoney(amt) : '',
          isInc ? '' : xMoney(amt)
        ]);
      }
      if (r.isEmpty) toast('No data available.');
      await sharePdf(
          'Company_Transactions_${riyadhToday()}.pdf',
          [
            pdfHeader('Company Transaction Details Report'),
            if (r.isEmpty)
              ptext('No data available.', size: 11)
            else
              pdfTable(['#', 'Date', 'Time', 'Type', 'Category', 'Notes', 'User', 'Income', 'Expense'], body,
                  right: {7, 8}, widths: {0: .5, 1: 1.3, 2: .8, 3: 1, 4: 1.4, 5: 2.4, 6: 1.2, 7: 1.2, 8: 1.2}),
            if (r.isNotEmpty)
              pdfSummary([
                ['Total Number of Transactions', '${r.length}'],
                ['Total Income', xMoney(inc)],
                ['Total Expense', xMoney(exp)],
                ['Net (Income − Expense)', xMoney(inc - exp)]
              ]),
          ],
          text: 'Company Transactions');
    } catch (e) {
      toastError(e);
    } finally {
      _exporting = false;
    }
  }

  Future<bool> _form(BuildContext context, {Map<String, dynamic>? editing}) async => await pushSheet<bool>(context, (_) => _CtForm(editing)) == true;
}

class _CtForm extends StatefulWidget {
  final Map<String, dynamic>? editing;
  const _CtForm(this.editing);
  @override
  State<_CtForm> createState() => _CtFormState();
}

class _CtFormState extends State<_CtForm> {
  late String date = widget.editing?['txn_date']?.toString() ?? WorkingDate.instance.date;
  late String type = widget.editing?['txn_type']?.toString() ?? 'expense';
  late String category = widget.editing?['category']?.toString() ?? 'Other';
  late final amount = TextEditingController(text: widget.editing == null ? '' : '${widget.editing!['amount']}');
  late final notes = TextEditingController(text: '${widget.editing?['notes'] ?? ''}');
  late String? url = widget.editing?['attachment_url']?.toString();
  PickedFile? file;
  bool saving = false;

  Future<void> _save() async {
    final amt = parseNum(amount.text) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    if (category.trim().isEmpty) return toast('Pick a category', error: true);
    setState(() => saving = true);
    try {
      if (file != null) url = await uploadAttachment(file!, 'company');
      final payload = {
        'txn_date': date,
        'txn_type': type,
        'category': category,
        'amount': amt,
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'attachment_url': (url ?? '').isEmpty ? null : url
      };
      if (widget.editing != null) {
        await Books.companyTransactions.change(widget.editing!['id'], payload);
        toast('Updated');
      } else {
        await Books.companyTransactions.add({...payload, 'created_by': AppSession.instance.user!.id});
        toast('Saved');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  void dispose() {
    for (final c in [amount, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = type == 'income' ? incomeCategories : expenseCategories;
    if (!cats.contains(category)) category = 'Other';
    return Scaffold(
      appBar: SheetBar(title: Text(tr(widget.editing != null ? 'Edit Company Transaction' : 'Add Company Transaction'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Labeled('Date', child: DateField(label: '', value: date, onChanged: (v) => setState(() => date = v)))),
          const SizedBox(width: 10),
          Expanded(
            child: Labeled('Type',
                child: SelectBox(
                    value: type,
                    options: const [('income', 'Income'), ('expense', 'Expense')],
                    onChanged: (v) => setState(() {
                          type = v;
                          category = 'Other';
                        }))),
          ),
        ]),
        Labeled('Category', child: SelectBox(value: category, options: [for (final c in cats) (c, c)], onChanged: (v) => setState(() => category = v))),
        const SizedBox(height: 14),
        SarField('Amount (SAR)', amount, fieldKey: const Key('ct-amount')),
        Labeled('Notes', child: TextField(controller: notes, minLines: 2, maxLines: 4)),
        Labeled('Attachment',
            child: PickFileRow(
                file: file, hasOld: (url ?? '').isNotEmpty, onPick: (f) => setState(() => file = f), onRemoveOld: () => setState(() => url = null))),
      ]),
      bottomNavigationBar: FormFooter(FilledButton(key: const Key('ct-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save')))),
    );
  }
}
