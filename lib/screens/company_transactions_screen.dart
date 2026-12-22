// Port of src/routes/_app/company-transactions.tsx
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/widgets.dart';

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
  const CompanyTransactionsScreen({super.key});
  @override
  State<CompanyTransactionsScreen> createState() => _CompanyTransactionsScreenState();
}

class _CompanyTransactionsScreenState extends State<CompanyTransactionsScreen> {
  final a = AppSession.instance.access!;
  String mode = 'monthly';
  late String anchor = WorkingDate.instance.date, cf = anchor, ct = anchor;
  int reload = 0;

  @override
  Widget build(BuildContext context) {
    final p = resolvePeriod(mode, anchor, cf, ct);
    final monthKey = '${p.from.substring(0, 7)}-01';
    return AsyncBody<List<dynamic>>(
      key: ValueKey('${p.from}${p.to}$reload'),
      load: () => Future.wait<dynamic>([
        fetchAllRows(() => db.from('company_transactions').select().eq('is_deleted', false).gte('txn_date', p.from).lte('txn_date', p.to).order('txn_date', ascending: false).order('created_at', ascending: false).order('id')),
        db.from('company_opening_balances').select('amount').eq('month', monthKey).maybeSingle(),
      ]),
      builder: (context, d, _) {
        final list = rows(d[0]);
        final opening = toNum((d[1] as Map?)?['amount']).toDouble();
        final income = list.where((r) => r['txn_type'] == 'income').fold<double>(0, (s, r) => s + toNum(r['amount']));
        final expense = list.where((r) => r['txn_type'] == 'expense').fold<double>(0, (s, r) => s + toNum(r['amount']));
        final current = opening + income - expense;
        Widget tinted({required Color c, required IconData icon, required String title, Widget? trailing, required List<Widget> body}) => Panel(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: .10), AppColors.card), AppColors.card]),
              borderColor: c.withValues(alpha: .25),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(icon, size: 14, color: c),
                  const SizedBox(width: 6),
                  Expanded(child: Text(tr(title).toUpperCase(), style: TextStyle(fontSize: 10.5, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.foreground))),
                  if (trailing != null) trailing,
                ]),
                const SizedBox(height: 6),
                ...body,
              ]),
            );
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
            if (!UiPrefs.instance.aurora) Text(tr('Head office income & expenses — not linked to any shop.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Row(children: [
              Expanded(child: OutlinedButton.icon(key: const Key('ct-pdf'), onPressed: _exportPdf, icon: const Icon(Icons.description_outlined, size: 17), label: Text(tr('Export PDF')))),
              const SizedBox(width: 8),
              Expanded(
                child: GradientButton('Add', key: const Key('ct-add'), icon: Icons.add, height: 46, onPressed: () async {
                  if (await _form(context)) setState(() => reload++);
                }),
              ),
            ]),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('Period').toUpperCase(), style: TextStyle(fontSize: 10.5, letterSpacing: .4, color: AppColors.muted)),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: mode,
                  items: [for (final o in [['daily', 'Daily'], ['weekly', 'Weekly'], ['monthly', 'Monthly'], ['custom', 'Custom Range']]) DropdownMenuItem(value: o[0], child: Text(tr(o[1])))],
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
                Text('${tr('Showing')} ${p.from} → ${p.to}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
            tinted(
              c: const Color(0xFFF59E0B),
              icon: Icons.savings_outlined,
              title: 'Opening Balance',
              trailing: a.isAdmin ? InkWell(onTap: () => _opening(monthKey, opening), child: Icon(Icons.edit_outlined, size: 17, color: AppColors.foreground)) : null,
              body: [
                Text(sar(opening), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFFC2410C))),
                Text('${tr('Carried forward · Month of')} ${monthKey.substring(0, 7)}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ],
            ),
            tinted(
              c: AppColors.primary,
              icon: Icons.account_balance_wallet_outlined,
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
                        child: Row(children: [Expanded(child: Text(tr(l), style: TextStyle(fontSize: 11, color: AppColors.muted))), Text('—', style: TextStyle(fontSize: 11, color: AppColors.muted))]),
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: 6),
                Text('${tr('Coming Soon')} · ${p.from} → ${p.to}', style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ],
            ),
            tinted(
              c: const Color(0xFF10B981),
              icon: Icons.account_balance_outlined,
              title: 'Current Company Balance',
              body: [
                Text(sar(current), key: const Key('ct-current'), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: current >= 0 ? const Color(0xFF059669) : AppColors.danger)),
                Text(tr('Opening + Company Income − Company Expense'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ],
            ),
            Row(children: [
              Expanded(child: StatTile('Income', income, color: AppColors.success)),
              const SizedBox(width: 6),
              Expanded(child: StatTile('Expense', expense, color: AppColors.danger)),
              const SizedBox(width: 6),
              Expanded(child: StatTile('Net', income - expense)),
            ]),
            const SizedBox(height: 8),
            if (list.isEmpty) EmptyState('No company transactions in this period', icon: Icons.apartment),
            for (final r in list)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  title: Text('${r['category']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${r['txn_type'].toString().toUpperCase()} · ${r['txn_date']}${'${r['notes'] ?? ''}'.isNotEmpty ? '\n${r['notes']}' : ''}'),
                  isThreeLine: '${r['notes'] ?? ''}'.isNotEmpty,
                  trailing: Text(sar(r['amount']), style: TextStyle(fontWeight: FontWeight.w700, color: r['txn_type'] == 'income' ? AppColors.success : AppColors.danger)),
                  onTap: () => showSheet(context, (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
                        Text('${r['category']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        KV('Type', tr(r['txn_type'] == 'income' ? 'Income' : 'Expense')),
                        KV('Date', '${r['txn_date']}'),
                        KV('Amount', sar(r['amount']), bold: true),
                        if ('${r['notes'] ?? ''}'.isNotEmpty) KV('Notes', '${r['notes']}'),
                        AttachmentView(r['attachment_url']?.toString()),
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(child: OutlinedButton.icon(onPressed: () => showEditHistory(context, 'company_transactions', '${r['id']}'), icon: const Icon(Icons.history), label: Text(tr('History')))),
                          const SizedBox(width: 6),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                Navigator.pop(c);
                                if (await _form(context, editing: r)) setState(() => reload++);
                              },
                              icon: const Icon(Icons.edit),
                              label: Text(tr('Edit')),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                              onPressed: () async {
                                if (!await confirm(c, 'Delete this transaction?', danger: true, ok: 'Delete')) return;
                                try {
                                  await softDelete('company_transactions', '${r['id']}');
                                  toast('Deleted');
                                  if (c.mounted) Navigator.pop(c);
                                  setState(() => reload++);
                                } catch (e) {
                                  showActionError(e);
                                }
                              },
                              icon: const Icon(Icons.delete_outline),
                              label: Text(tr('Delete')),
                            ),
                          ),
                        ]),
                      ])),
                ),
              ),
          ]),
        );
      },
    );
  }

  Future<void> _opening(String monthKey, double current) async {
    final v = await promptText(context, '${tr('Set Opening Balance')} · ${monthKey.substring(0, 7)}', initial: current == 0 ? '' : '$current');
    if (v == null) return;
    final amt = double.tryParse(v);
    if (amt == null) return toast('Enter a valid amount', error: true);
    try {
      await db.from('company_opening_balances').upsert({'month': monthKey, 'amount': amt}, onConflict: 'month');
      toast('Opening balance saved');
      setState(() => reload++);
    } catch (e) {
      toastError(e);
    }
  }

  bool _exporting = false;
  Future<void> _exportPdf() async {
    if (_exporting) return;
    _exporting = true;
    try {
      final r = rows(await fetchAllRows(() => db.from('company_transactions').select().eq('is_deleted', false).order('txn_date').order('created_at').order('id')));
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
        body.add(['${i + 1}', '${x['txn_date']}', t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}', isInc ? 'Income' : 'Expense',
          '${x['category'] ?? ''}', '${x['notes'] ?? ''}', names['${x['created_by']}'] ?? '—', isInc ? xMoney(amt) : '', isInc ? '' : xMoney(amt)]);
      }
      if (r.isEmpty) toast('No data available.');
      await sharePdf('Company_Transactions_${riyadhToday()}.pdf', [
        pdfHeader('Company Transaction Details Report'),
        if (r.isEmpty) ptext('No data available.', size: 11)
        else pdfTable(['#', 'Date', 'Time', 'Type', 'Category', 'Notes', 'User', 'Income', 'Expense'], body, right: {7, 8}, widths: {0: .5, 1: 1.3, 2: .8, 3: 1, 4: 1.4, 5: 2.4, 6: 1.2, 7: 1.2, 8: 1.2}),
        if (r.isNotEmpty) pdfSummary([['Total Number of Transactions', '${r.length}'], ['Total Income', xMoney(inc)], ['Total Expense', xMoney(exp)], ['Net (Income − Expense)', xMoney(inc - exp)]]),
      ], text: 'Company Transactions');
    } catch (e) {
      toastError(e);
    } finally {
      _exporting = false;
    }
  }

  Future<bool> _form(BuildContext context, {Map<String, dynamic>? editing}) async =>
      await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _CtForm(editing))) == true;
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
    final amt = double.tryParse(amount.text) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    if (category.trim().isEmpty) return toast('Pick a category', error: true);
    setState(() => saving = true);
    try {
      if (file != null) url = await uploadAttachment(file!, 'company');
      final payload = {'txn_date': date, 'txn_type': type, 'category': category, 'amount': amt, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'attachment_url': (url ?? '').isEmpty ? null : url};
      if (widget.editing != null) {
        await db.from('company_transactions').update(payload).eq('id', widget.editing!['id']);
        toast('Updated');
      } else {
        await db.from('company_transactions').insert({...payload, 'created_by': AppSession.instance.user!.id});
        toast('Saved');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final cats = type == 'income' ? incomeCategories : expenseCategories;
    if (!cats.contains(category)) category = 'Other';
    return Scaffold(
      appBar: AppBar(title: Text(tr(widget.editing != null ? 'Edit transaction' : 'New transaction'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: [ButtonSegment(value: 'income', label: Text(tr('Income'))), ButtonSegment(value: 'expense', label: Text(tr('Expense')))],
          selected: {type},
          onSelectionChanged: (v) => setState(() => type = v.first),
        ),
        FieldLabel('Date'),
        OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.parse(date)); if (x != null) setState(() => date = ymd(x)); }, child: Text(fmtDate(date))),
        FieldLabel('Category'),
        DropdownButtonFormField<String>(isExpanded: true, 
          key: ValueKey(type),
          initialValue: category,
          items: [for (final c in cats) DropdownMenuItem(value: c, child: Text(tr(c)))],
          onChanged: (v) => setState(() => category = v ?? 'Other'),
        ),
        FieldLabel('Amount'),
        TextField(
          key: const Key('ct-amount'),
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          decoration: const InputDecoration(prefixText: 'SAR  '),
        ),
        FieldLabel('Notes'),
        TextField(controller: notes, minLines: 2, maxLines: 4),
        FieldLabel('Attachment'),
        OutlinedButton.icon(
          icon: const Icon(Icons.attach_file),
          label: Text(file?.name ?? ((url ?? '').isNotEmpty ? tr('Change file') : tr('Choose file'))),
          onPressed: () async {
            final f = await pickAttachment(context);
            if (f != null) setState(() => file = f);
          },
        ),
      ]),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('ct-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save'))))),
    );
  }
}
