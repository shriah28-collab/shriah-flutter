// Port of web src/routes/_app/ahsan-account.tsx + lib/ahsan-account-pdf.ts: the owner's own income / expense book.
// Admin only (the database checks it too). Shop and employee are labels: their balances never change here.
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/ahsan_account.dart';
import '../logic/money.dart';
import '../ui/attachments.dart';
import '../ui/widgets.dart';
import 'company_transactions_screen.dart' show resolvePeriod;
import '../core/num_input.dart';
import '../data/books.dart';

const ahsanFilesBucket = 'ahsan-account-files';
const _green = AppColors.success, _red = AppColors.danger;

typedef _Lists = ({List<Map<String, dynamic>> categories, List<Map<String, dynamic>> shops, List<Map<String, dynamic>> employees});

Text _eyebrow(String s, {Color? color}) =>
    Text(tr(s).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w600, color: color ?? AppColors.muted));

class AhsanAccountScreen extends StatefulWidget {
  const AhsanAccountScreen({super.key});
  @override
  State<AhsanAccountScreen> createState() => _AhsanAccountScreenState();
}

class _AhsanAccountScreenState extends State<AhsanAccountScreen> {
  String mode = 'monthly';
  late String anchor = WorkingDate.instance.date, cf = anchor, ct = anchor;
  String cat = 'all', shop = 'all', emp = 'all', type = 'all';
  int reload = 0;

  void _refresh() => safeSet(() => reload++);

  Future<_Lists> _lists() async {
    final r = await Future.wait<dynamic>([
      db.from('ahsan_account_categories').select('id, kind, name').eq('is_active', true).order('created_at'),
      db.from('shops').select('id, name').eq('is_deleted', false).neq('status', 'archived').order('name'),
      db.from('employees').select('id, name').eq('is_deleted', false).order('name'),
    ]);
    return (categories: rows(r[0]), shops: rows(r[1]), employees: rows(r[2]));
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Admins only', icon: Lucide.lock);
    final p = resolvePeriod(mode, anchor, cf, ct);
    final monthKey = '${p.from.substring(0, 7)}-01';
    return AsyncBody<List<dynamic>>(
      key: ValueKey('${p.from}${p.to}$reload'),
      load: () => Future.wait<dynamic>([
        fetchAllRows(() => db
            .from('ahsan_account_entries')
            .select('id, txn_date, txn_type, category, amount, notes, attachment_url, created_at, shop_id, employee_id')
            .eq('is_deleted', false)
            .gte('txn_date', p.from)
            .lte('txn_date', p.to)
            .order('txn_date', ascending: false)
            .order('created_at', ascending: false)
            .order('id')),
        db.from('ahsan_account_openings').select('amount').eq('month', monthKey).maybeSingle(),
        _lists(),
      ]),
      builder: (context, d, _) => _page(context, rows(d[0]), toNum((d[1] as Map?)?['amount']).toDouble(), d[2] as _Lists, p, monthKey),
    );
  }

  Widget _page(BuildContext context, List<Map<String, dynamic>> all, double opening, _Lists lists, ({String from, String to}) p, String monthKey) {
    final shopNames = {for (final s in lists.shops) '${s['id']}': '${s['name']}'};
    final empNames = {for (final e in lists.employees) '${e['id']}': '${e['name']}'};
    String? party(Map r) => r['shop_id'] != null
        ? shopNames['${r['shop_id']}'] ?? tr('Shop')
        : r['employee_id'] != null
            ? empNames['${r['employee_id']}'] ?? tr('Employee')
            : null;
    final list = filterAhsan(all, category: cat, shopId: shop, employeeId: emp);
    final total = ahsanTotals(all), t = ahsanTotals(list);
    final shown = type == 'all' ? list : list.where((r) => r['txn_type'] == type).toList();
    final current = sumSar([opening, total.income, -total.expense]);
    final catNames = {
      for (final c in lists.categories) '${c['name']}',
      for (final r in all)
        if (r['category'] != null) '${r['category']}'
    }.toList()
      ..sort();

    Future<void> openForm([Map<String, dynamic>? row]) async {
      final ok = await pushSheet<bool>(context, (_) => _EntryForm(row: row, date: anchor, lists: lists));
      if (ok == true) _refresh();
    }

    final strip = switch (type) {
      'income' => ('Income total', t.income, _green),
      'expense' => ('Expense total', t.expense, _red),
      _ => ('Net', diffSar(t.income, t.expense), t.income >= t.expense ? _green : _red),
    };

    Widget totalCard(String k, String label, double v, Color c) => Expanded(
          child: GestureDetector(
            key: Key('aa-$k'),
            onTap: () => setState(() => type = type == k ? 'all' : k),
            child: Panel(
              borderColor: type == k ? c : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _eyebrow(label),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: 'SAR ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.withValues(alpha: .7))),
                    TextSpan(text: num2(v), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c)),
                  ])),
                ),
              ]),
            ),
          ),
        );

    Widget filter(String k, String value, List<(String, String)> items, ValueChanged<String> on) => Expanded(
          child: DropdownButtonFormField<String>(
            icon: const Icon(Lucide.chevronDown, size: 16),
            key: ValueKey('aa-f-$k-$value'),
            isExpanded: true,
            isDense: true,
            initialValue: items.any((i) => i.$1 == value) ? value : 'all',
            style: TextStyle(fontSize: 12, color: AppColors.foreground),
            decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
            items: [for (final i in items) DropdownMenuItem(value: i.$1, child: Text(i.$2, maxLines: 1, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => on(v ?? 'all'),
          ),
        );

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: AddFab(key: const Key('aa-add'), tooltip: tr('Add entry'), onPressed: () => openForm()),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 96), children: [
        if (!UiPrefs.instance.aurora)
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${tr('Admin only')} · ${tr('Income & expenses')}', style: TextStyle(fontSize: 12, color: AppColors.muted))),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    for (final m in const [('daily', 'Daily'), ('weekly', 'Weekly'), ('monthly', 'Monthly'), ('custom', 'Custom')])
                      Expanded(
                        child: GestureDetector(
                          key: Key('aa-mode-${m.$1}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => mode = m.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            alignment: Alignment.center,
                            decoration:
                                mode == m.$1 ? BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(8), boxShadow: softShadow()) : null,
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(tr(m.$2),
                                    maxLines: 1,
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: mode == m.$1 ? AppColors.foreground : AppColors.muted))),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
              PopupMenuButton<String>(
                key: const Key('aa-menu'),
                icon: const Icon(Lucide.ellipsisVertical, size: 18),
                onSelected: (v) async {
                  if (v == 'pdf') await _pdf(list, p, opening, party);
                  if (v == 'cats' && context.mounted) {
                    await pushSheet<void>(context, (_) => Scaffold(appBar: SheetBar(title: Text(tr('Manage categories'))), body: const _Categories()));
                    _refresh();
                  }
                },
                itemBuilder: (_) => [
                  menuItem('pdf', Lucide.fileText, 'Export PDF'),
                  menuItem('cats', Lucide.settings2, 'Manage categories'),
                ],
              ),
            ]),
            if (mode == 'custom') ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: DateField(label: 'From', value: cf, onChanged: (v) => setState(() => cf = v))),
                const SizedBox(width: 8),
                Expanded(child: DateField(label: 'To', value: ct, onChanged: (v) => setState(() => ct = v))),
              ]),
            ],
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text('${tr('Showing')} ${p.from} → ${p.to}', style: TextStyle(fontSize: 12, color: AppColors.muted))),
              if (mode != 'custom')
                TextButton(
                  key: const Key('aa-anchor'),
                  onPressed: () async {
                    final x = await pickDate(context, DateTime.parse(anchor));
                    if (x != null) safeSet(() => anchor = ymd(x));
                  },
                  child: Text(ahsanDayLabel(anchor), style: const TextStyle(fontSize: 12)),
                ),
            ]),
          ]),
        ),
        Panel(
          borderColor: const Color(0x33F59E0B),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _eyebrow('${tr('Opening balance')} · ${monthKey.substring(0, 7)}', color: AppColors.warning),
                Text(sar(opening), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ]),
            ),
            TextButton(key: const Key('aa-opening'), onPressed: () => _opening(monthKey, opening), child: Text(tr('Edit'))),
          ]),
        ),
        Panel(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.alphaBlend(AppColors.primary.withValues(alpha: .15), AppColors.card), AppColors.card]),
          borderColor: AppColors.primary.withValues(alpha: .2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _eyebrow('Current balance'),
            const SizedBox(height: 4),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(sar(current),
                    key: const Key('aa-current'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: current >= 0 ? AppColors.primary : _red))),
            Text(tr('Opening + Income − Expense'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        Row(children: [totalCard('income', 'Income', t.income, _green), const SizedBox(width: 8), totalCard('expense', 'Expense', t.expense, _red)]),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              filter('cat', cat, [('all', tr('All categories')), (noCategory, tr('No category')), for (final c in catNames) (c, tr(c))],
                  (v) => setState(() => cat = v)),
              const SizedBox(width: 8),
              filter('shop', shop, [('all', tr('All shops')), for (final s in shopNames.entries) (s.key, s.value)], (v) => setState(() => shop = v)),
              const SizedBox(width: 8),
              filter('emp', emp, [('all', tr('All employees')), for (final e in empNames.entries) (e.key, e.value)], (v) => setState(() => emp = v)),
            ]),
            if (cat != 'all' || shop != 'all' || emp != 'all')
              TextButton(
                onPressed: () => setState(() => cat = shop = emp = 'all'),
                child: Text(tr('Clear filters'), style: const TextStyle(fontSize: 12)),
              ),
          ]),
        ),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Lucide.wallet, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('Recent Entries'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
              Text('${shown.length} ${tr(shown.length == 1 ? 'entry' : 'entries')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .08), borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _eyebrow(strip.$1, color: AppColors.primary),
                    Text('${p.from} → ${p.to} · ${shown.length} ${tr(shown.length == 1 ? 'entry' : 'entries')}',
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                Text(sar(strip.$2), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: strip.$3)),
              ]),
            ),
            if (shown.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(28),
                  child: Text(tr('No entries for this filter. Tap + to add one.'),
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)))
            else
              for (final (i, r) in shown.indexed) ...[
                if (i > 0) Divider(height: 1, color: AppColors.border),
                _row(context, r, party(r), () => openForm(r)),
              ],
          ]),
        ),
      ]),
    );
  }

  Widget _row(BuildContext context, Map<String, dynamic> r, String? party, VoidCallback onTap) {
    final isIn = r['txn_type'] == 'income', c = isIn ? _green : _red;
    final file = '${r['attachment_url'] ?? ''}', note = '${r['notes'] ?? ''}';
    Widget tag(String s, {Color? bg, Color? fg}) => Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8), border: bg == null ? Border.all(color: AppColors.border) : null),
          child:
              Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg ?? AppColors.muted)),
        );
    return InkWell(
      key: Key('aa-row-${r['id']}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
            child: Icon(isIn ? Lucide.arrowDownLeft : Lucide.arrowUpRight, size: 16, color: c),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                tag(tr(isIn ? 'Money in' : 'Spend').toUpperCase(), bg: c.withValues(alpha: .13), fg: c),
                Flexible(child: tag(tr('${r['category'] ?? 'No category'}'))),
                if (party != null) Flexible(child: tag(party, bg: AppColors.primary.withValues(alpha: .1), fg: AppColors.primary)),
              ]),
              const SizedBox(height: 3),
              Row(children: [
                Flexible(
                    child: Text('${ahsanDayLabel(fmtDate(r['txn_date']))}${note.isEmpty ? '' : ' · $note'}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                if (file.isNotEmpty)
                  InkWell(
                    onTap: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(16), child: AttachmentView(file, bucket: ahsanFilesBucket))),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), child: Icon(Lucide.paperclip, size: 14, color: AppColors.primary)),
                  ),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${isIn ? '+' : '−'} ${num2(r['amount'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c)),
            Text('SAR', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ]),
      ),
    );
  }

  Future<void> _opening(String monthKey, double current) async {
    final v = await askOpeningBalance(context, monthKey, current);
    if (v == null) return;
    final amt = v.trim().isEmpty ? 0 : parseNum(v.trim());
    if (amt == null) return toast('Enter a valid amount', error: true);
    try {
      await db.from('ahsan_account_openings').upsert({
        'month': monthKey,
        'amount': amt,
        'updated_by': AppSession.instance.user!.id,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'month');
      toast('Opening balance saved');
      _refresh();
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _pdf(List<Map<String, dynamic>> list, ({String from, String to}) p, double opening, String? Function(Map) party) async {
    try {
      final t = ahsanTotals(list), net = diffSar(t.income, t.expense);
      final byParty = <String, List<Map<String, dynamic>>>{};
      for (final r in list) {
        byParty.putIfAbsent(party(r) ?? 'Head office', () => []).add(r);
      }
      final ordered = list.reversed.toList(); // the list is newest first; the report is oldest first
      await sharePdf(
          'ahsan-account-${p.from}-to-${p.to}.pdf',
          [
            pdfHeader('Ahsan Account', subtitle: 'Period: ${p.from} to ${p.to}'),
            pdfTable([
              'Opening',
              'Income',
              'Expense',
              'Net',
              'Current balance'
            ], [
              [
                xMoney(opening),
                xMoney(t.income),
                xMoney(t.expense),
                xMoney(net),
                xMoney(sumSar([opening, net]))
              ],
            ], size: 10),
            pw.SizedBox(height: 14),
            if (ordered.isEmpty)
              ptext('No entries in this period', size: 10)
            else
              pdfTable([
                'Date',
                'Type',
                'Category',
                'Shop / Employee',
                'Note',
                'Amount (SAR)'
              ], [
                for (final r in ordered)
                  [
                    '${r['txn_date']}',
                    r['txn_type'] == 'income' ? 'Money in' : 'Spend',
                    '${r['category'] ?? '-'}',
                    party(r) ?? '-',
                    '${r['notes'] ?? ''}',
                    '${r['txn_type'] == 'income' ? '' : '-'}${xMoney(r['amount'])}'
                  ],
              ], right: {
                5
              }, widths: {
                0: 1.1,
                1: 1,
                2: 1.4,
                3: 1.5,
                4: 2.2,
                5: 1.2
              }),
            if (byParty.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pdfTable([
                'By shop / employee',
                'Income (SAR)',
                'Expense (SAR)',
                'Total (SAR)'
              ], [
                for (final e in byParty.entries)
                  () {
                    final x = ahsanTotals(e.value);
                    return [e.key, xMoney(x.income), xMoney(x.expense), xMoney(diffSar(x.income, x.expense))];
                  }(),
              ], right: {
                1,
                2,
                3
              }),
            ],
          ],
          text: 'Ahsan Account');
    } catch (e) {
      toastError(e);
    }
  }
}

// ---------------- add / edit ----------------
class _EntryForm extends StatefulWidget {
  final Map<String, dynamic>? row;
  final String date;
  final _Lists lists;
  const _EntryForm({this.row, required this.date, required this.lists});
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  Map<String, dynamic>? get r => widget.row;
  late String type = '${r?['txn_type'] ?? 'expense'}', date = '${r?['txn_date'] ?? widget.date}';
  late String category = '${r?['category'] ?? ''}',
      shop = '${r?['shop_id'] ?? ''}',
      emp = '${r?['employee_id'] ?? ''}',
      stored = '${r?['attachment_url'] ?? ''}';
  late final amount = TextEditingController(text: r == null ? '' : '${r!['amount']}');
  late final notes = TextEditingController(text: '${r?['notes'] ?? ''}');
  PickedFile? file;
  bool saving = false;

  @override
  void dispose() {
    amount.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _pick(String from) async {
    try {
      final f = await pickAttachmentFrom(from);
      if (f == null) return;
      if (f.bytes.length > 20 * 1024 * 1024) return toast('File is larger than 20 MB', error: true);
      safeSet(() => file = f);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _save() async {
    final amt = parseNum(amount.text.trim()) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    if (category.isEmpty && shop.isEmpty && emp.isEmpty) return toast('Pick a category, shop or employee', error: true);
    setState(() => saving = true);
    try {
      final uid = AppSession.instance.user!.id, f = file;
      if (f != null) {
        final path = '$uid/${DateTime.now().millisecondsSinceEpoch}-${f.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}';
        await db.storage.from(ahsanFilesBucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
        stored = path;
        file = null; // a second try after a failed save must not upload again
      }
      final payload = {
        'txn_date': date,
        'txn_type': type,
        'category': category.isEmpty ? null : category,
        'shop_id': shop.isEmpty ? null : shop,
        'employee_id': emp.isEmpty ? null : emp,
        'amount': amt,
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'attachment_url': stored.isEmpty ? null : stored,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (r != null) {
        await Books.ownerAccount.change(r!['id'], payload);
      } else {
        await Books.ownerAccount.add({...payload, 'created_by': uid});
      }
      toast(r != null ? 'Entry updated' : 'Entry saved');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => saving = false);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete this entry?',
        message: tr('It moves to the Recycle Bin in Settings. You can restore it there.'), ok: 'Delete', danger: true)) return;
    try {
      await Books.ownerAccount.remove(r!['id']);
      toast('Moved to Recycle Bin');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
  }

  Widget _select(String k, String value, Iterable<(String, String)> items, ValueChanged<String> on) => DropdownButtonFormField<String>(
        icon: const Icon(Lucide.chevronDown, size: 16),
        key: ValueKey('aa-$k-$type-$value'),
        isExpanded: true,
        initialValue: value,
        items: [
          DropdownMenuItem(value: '', child: Text(tr('None'))),
          for (final i in items) DropdownMenuItem(value: i.$1, child: Text(i.$2, maxLines: 1, overflow: TextOverflow.ellipsis)),
          // Kept on the entry although it is no longer in the list (removed category, archived shop…).
          if (value.isNotEmpty && !items.any((i) => i.$1 == value)) DropdownMenuItem(value: value, child: Text(k == 'cat' ? value : tr('Not in the list now'))),
        ],
        onChanged: (v) => setState(() => on(v ?? '')),
      );

  @override
  Widget build(BuildContext context) {
    (String, String) opt(Map m) => ('${m['id']}', '${m['name']}');
    final cats = {
      for (final c in widget.lists.categories)
        if (c['kind'] == type) '${c['name']}'
    };
    Widget col(String label, Widget child) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel(label), child]));
    return Scaffold(
      appBar: SheetBar(title: Text(tr(r != null ? 'Edit entry' : (type == 'income' ? 'Add Money' : 'Add Spend')))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
        SegmentTabs(
            items: [
              ['income', 'Money in'],
              ['expense', 'Spend']
            ],
            value: type,
            onChanged: (v) => setState(() {
                  type = v;
                  category = '';
                })),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          col('Date', DateField(label: '', value: date, onChanged: (v) => setState(() => date = v))),
          const SizedBox(width: 8),
          col(
              'Amount (SAR)',
              TextField(
                key: const Key('aa-amount'),
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: numInput,
              )),
        ]),
        FieldLabel('Category'),
        _select('cat', category, [for (final c in cats) (c, tr(c))], (v) => category = v),
        if (cats.isEmpty) Text(tr('No categories yet. Add them from the ⋮ menu → Manage categories.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          col(
              'Shop (optional)',
              _select('shop', shop, widget.lists.shops.map(opt), (v) {
                shop = v;
                if (v.isNotEmpty) emp = '';
              })),
          const SizedBox(width: 8),
          col(
              'Employee (optional)',
              _select('emp', emp, widget.lists.employees.map(opt), (v) {
                emp = v;
                if (v.isNotEmpty) shop = '';
              })),
        ]),
        FieldLabel('Note'),
        TextField(key: const Key('aa-note'), controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Optional description'))),
        FieldLabel('Attachment (optional)'),
        if (file != null || stored.isNotEmpty)
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Icon(Lucide.paperclip, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(file?.name ?? tr('Attached file'), maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(
                  tooltip: tr('Remove'),
                  icon: const Icon(Lucide.x, size: 18),
                  onPressed: () => setState(() {
                        file = null;
                        stored = '';
                      })),
            ]),
          )
        else
          Row(children: [
            for (final (i, b)
                in const [('camera', 'Camera', Lucide.camera), ('gallery', 'Gallery', Lucide.image), ('pdf', 'PDF', Lucide.fileText)].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12)),
                  onPressed: () => _pick(b.$1),
                  icon: Icon(b.$3, size: 16),
                  label: FittedBox(child: Text(tr(b.$2))),
                ),
              ),
            ],
          ]),
      ]),
      bottomNavigationBar: FooterBar([
        if (r != null)
          OutlinedButton(
              key: const Key('aa-delete'),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: saving ? null : _delete,
              child: Text(tr('Delete'))),
        OutlinedButton(onPressed: saving ? null : () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        FilledButton(key: const Key('aa-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save'))),
      ]),
    );
  }
}

// ---------------- categories ----------------
class _Categories extends StatefulWidget {
  const _Categories();
  @override
  State<_Categories> createState() => _CategoriesState();
}

class _CategoriesState extends State<_Categories> {
  final text = {'income': TextEditingController(), 'expense': TextEditingController()};

  @override
  void dispose() {
    for (final c in text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, String ok, VoidCallback reload) async {
    try {
      await f();
      toast(ok);
      reload();
    } catch (e) {
      showActionError(e);
    }
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        load: () async => rows(await db.from('ahsan_account_categories').select('id, kind, name').eq('is_active', true).order('created_at')),
        builder: (context, all, reload) {
          void add(String k) {
            final name = text[k]!.text.trim();
            if (name.isEmpty) return toast('Type a category name', error: true);
            _run(() async {
              await db
                  .from('ahsan_account_categories')
                  .upsert({'kind': k, 'name': name, 'is_active': true, 'created_by': AppSession.instance.user!.id}, onConflict: 'kind,name');
              text[k]!.clear();
            }, 'Category added', reload);
          }

          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final k in const [('income', 'Money in categories'), ('expense', 'Spend categories')]) ...[
              _eyebrow(k.$2),
              const SizedBox(height: 8),
              if (!all.any((c) => c['kind'] == k.$1)) Text(tr('No categories.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              for (final c in all.where((c) => c['kind'] == k.$1))
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Expanded(child: Text(tr('${c['name']}'), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    IconButton(
                      tooltip: tr('Remove'),
                      icon: const Icon(Lucide.x, size: 18),
                      onPressed: () => _run(
                          () => mustChange(db.from('ahsan_account_categories').update({'is_active': false}).eq('id', c['id'])), 'Category removed', reload),
                    ),
                  ]),
                ),
              Row(children: [
                Expanded(
                    child: TextField(controller: text[k.$1], decoration: InputDecoration(hintText: tr('New category name')), onSubmitted: (_) => add(k.$1))),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => add(k.$1), child: Text(tr('Add'))),
              ]),
              const SizedBox(height: 20),
            ],
          ]);
        },
      );
}
