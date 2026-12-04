// Port of src/routes/_app/purchase-tax.tsx + components/purchase-tax/* (daily entries, verification, companies, tax ledger).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:url_launcher/url_launcher.dart';

import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/tutorial.dart';
import '../ui/widgets.dart';
import '../ui/share_card.dart';

const _treat = {'standard': 'Standard', 'zero': 'Zero-rated', 'exempt': 'Exempt', 'out_of_scope': 'Out of scope'};
const _class = {'domestic': 'Domestic', 'import': 'Import', 'reverse_charge': 'Reverse charge'};
const ptAttBucket = 'pt-invoice-attachments';
const ptVerifyBucket = 'purchase-tax-verification';

String fsar(dynamic halalas) {
  final n = toNum(halalas);
  return '${n < 0 ? '−' : ''}SAR ${fmtMoneyAbs(n.abs() / 100)}';
}

String fmtMoneyAbs(num v) {
  final s = v.toStringAsFixed(2).split('.');
  return '${s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}.${s[1]}';
}

String pctBp(dynamic bp) {
  final b = toNum(bp).toInt();
  return '${(b / 100).toStringAsFixed(b % 100 != 0 ? 2 : 0)}%';
}

int? parseSAR(String input) {
  final s = input.replaceAll(RegExp(r'[,\s]'), '').replaceFirst(RegExp(r'^SAR', caseSensitive: false), '');
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final p = s.split('.');
  final v = int.parse(p[0]) * 100 + int.parse(((p.length > 1 ? p[1] : '') + '00').substring(0, 2));
  return v > 0 ? v : null;
}

int? parsePayment(String input) {
  final s = input.trim().replaceAll(',', '');
  if (s.isEmpty) return 0;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final p = s.split('.');
  return int.parse(p[0]) * 100 + int.parse(((p.length > 1 ? p[1] : '') + '00').substring(0, 2));
}

({int net, int vat, int gross}) computeVat(int entered, String mode, int rateBp) {
  if (mode == 'inclusive') {
    final net = (entered * 10000 / (10000 + rateBp)).round();
    return (net: net, vat: entered - net, gross: entered);
  }
  final vat = (entered * rateBp / 10000).round();
  return (net: entered, vat: vat, gross: entered + vat);
}

({int cash, int bank, int due, bool valid, String status, String type}) paymentBreakdown(int gross, int cash, int bank) {
  final valid = gross >= 0 && cash >= 0 && bank >= 0 && cash + bank <= gross;
  final due = gross - cash - bank;
  return (
    cash: cash, bank: bank, due: due, valid: valid,
    status: due == 0 ? 'Fully Paid' : (cash + bank > 0 ? 'Partially Paid' : 'Fully Due'),
    type: cash == gross && bank == 0 ? 'cash' : (bank == gross && cash == 0 ? 'bank' : (cash + bank == 0 ? 'due' : 'partial')),
  );
}

({int cash, int bank, int due, int outstanding, String status}) paymentsForEntry(Map e) {
  final g = toNum(e['gross_halalas']).toInt();
  final pt = e['payment_type'];
  final cash = e['cash_paid_halalas'] != null ? toNum(e['cash_paid_halalas']).toInt() : (pt == 'cash' ? g : (pt == 'partial' ? toNum(e['paid_halalas']).toInt() : 0));
  final bank = e['bank_paid_halalas'] != null ? toNum(e['bank_paid_halalas']).toInt() : (pt == 'bank' ? g : 0);
  final p = paymentBreakdown(g, cash, bank);
  return (cash: p.cash, bank: p.bank, due: p.due, outstanding: e['outstanding_due_halalas'] != null ? toNum(e['outstanding_due_halalas']).toInt() : p.due, status: p.status);
}

String paymentSummary(Map e) {
  final p = paymentsForEntry(e);
  return 'Cash ${(p.cash / 100).toStringAsFixed(2)} · Bank ${(p.bank / 100).toStringAsFixed(2)} · Due ${(p.outstanding / 100).toStringAsFixed(2)}';
}

void ptError(Object e) {
  if (handleEntryRuleError(e)) return;
  toast('$e'.replaceFirst(RegExp(r'^.*?:\s*(?=[A-Z])'), ''), error: true);
}

class PurchaseTaxScreen extends StatefulWidget {
  const PurchaseTaxScreen({super.key});
  @override
  State<PurchaseTaxScreen> createState() => _PurchaseTaxScreenState();
}

class _PurchaseTaxScreenState extends State<PurchaseTaxScreen> {
  List<Map<String, dynamic>>? shops;
  Map<String, dynamic>? rules;
  String? shopId;
  String date = riyadhToday();
  String tab = 'daily';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final r = await Future.wait<dynamic>([db.rpc('pt_list_shops'), myEntryRules()]);
      setState(() {
        shops = rows(r[0]);
        rules = (r[1] as EntryRules).module('purchase_tax');
        shopId = shops!.isNotEmpty ? '${shops!.first['id']}' : null;
      });
    } catch (e) {
      toastError(e);
      setState(() => shops = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.has('purchase_tax.view')) return EmptyState('You do not have access to Purchase Tax Management.');
    if (shops == null || rules == null) return const Loading();
    final tabs = [
      ['daily', 'Daily Entries'],
      if (a.has('purchase_tax.verify.view')) ['verification', 'Verification'],
      if (a.isAdmin || rules!['sup_view'] == true) ['companies', 'Companies'],
      if (rules!['can_report'] != false) ['ledger', 'Tax Ledger'],
    ];
    if (!tabs.any((t) => t[0] == tab)) tab = 'daily';
    final shopName = '${shops!.where((s) => s['id'] == shopId).firstOrNull?['name'] ?? ''}';
    final tabIcons = {'daily': Icons.description_outlined, 'verification': Icons.fact_check_outlined, 'companies': Icons.apartment_outlined, 'ledger': Icons.receipt_long_outlined};
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Row(children: [
          Container(width: 30, height: 30, decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(10)), child: Icon(Icons.receipt_long_outlined, size: 16, color: AppColors.primary)),
          const Spacer(),
          const TutorialButton('purchase_tax'),
          const SizedBox(width: 6),
          if (shops!.isNotEmpty && (tab == 'daily' || tab == 'verification'))
            Container(
              height: 34,
              padding: const EdgeInsets.only(left: 12, right: 4),
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: AppColors.border)),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: shopId,
                  isDense: true,
                  icon: Icon(Icons.keyboard_arrow_down, size: 18, color: AppColors.muted),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.foreground, fontFamily: UiPrefs.instance.font),
                  items: [for (final s in shops!) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}'))],
                  onChanged: (v) => setState(() => shopId = v),
                ),
              ),
            ),
        ]),
      ),
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(14, 8, 14, 2), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                key: Key('pt-tab-${t[0]}'),
                borderRadius: BorderRadius.circular(999),
                onTap: () => setState(() => tab = t[0]),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: tab == t[0] ? primaryGradient() : null,
                    color: tab == t[0] ? null : AppColors.card,
                    borderRadius: BorderRadius.circular(999),
                    border: tab == t[0] ? null : Border.all(color: AppColors.border),
                  ),
                  child: Row(children: [
                    Icon(tabIcons[t[0]], size: 14, color: tab == t[0] ? Colors.white : AppColors.muted),
                    const SizedBox(width: 5),
                    Text(tr(t[1]), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tab == t[0] ? Colors.white : AppColors.foreground)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      if (shops!.isEmpty && tab != 'companies' && tab != 'ledger')
        Expanded(child: EmptyState('No Shop Access'))
      else
        Expanded(
          child: switch (tab) {
            'verification' => _DayView(key: ValueKey('v$shopId$date'), verify: true, shopId: shopId!, shopName: shopName, date: date, rules: rules!, onDate: (d) => setState(() => date = d)),
            'companies' => CompaniesTab(rules: rules!),
            'ledger' => TaxLedgerTab(shops: shops!),
            _ => _DayView(key: ValueKey('d$shopId$date'), verify: false, shopId: shopId!, shopName: shopName, date: date, rules: rules!, onDate: (d) => setState(() => date = d)),
          },
        ),
    ]);
  }
}

class _DayData {
  final List<Map<String, dynamic>> entries;
  final Map<String, dynamic> bal;
  final List<Map<String, dynamic>> closings;
  final Map<String, dynamic>? day;
  final Map<String, dynamic>? pendingReopen;
  _DayData(this.entries, this.bal, this.closings, this.day, this.pendingReopen);
  bool get locked => bal['ledger_status'] == 'locked';
}

class _DayView extends StatefulWidget {
  final bool verify;
  final String shopId, shopName, date;
  final Map<String, dynamic> rules;
  final void Function(String) onDate;
  const _DayView({super.key, required this.verify, required this.shopId, required this.shopName, required this.date, required this.rules, required this.onDate});
  @override
  State<_DayView> createState() => _DayViewState();
}

class _DayViewState extends State<_DayView> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '', sub = 'all', status = '', pay = '';
  final picked = <String>{};
  bool busy = false;

  Future<_DayData> _load() async {
    final r = await Future.wait<dynamic>([
      db.from('pt_entries').select('*, purchaser_companies(name)').eq('shop_id', widget.shopId).eq('entry_date', widget.date).eq('is_deleted', false).order('created_at', ascending: false),
      db.rpc('pt_balance', params: {'_shop': widget.shopId, '_date': widget.date}),
      if (widget.verify) db.rpc('pt_day_verification', params: {'_shop': widget.shopId, '_date': widget.date}),
    ]);
    final bal = Map<String, dynamic>.from((r[1] as Map?) ?? {});
    final closings = bal['ledger_id'] == null ? <Map<String, dynamic>>[] : rows(await db.from('pt_ledger_closings').select().eq('ledger_id', bal['ledger_id']).order('version', ascending: false));
    Map<String, dynamic>? reopen;
    if (bal['ledger_id'] != null && bal['ledger_status'] == 'locked' && !AppSession.instance.access!.isAdmin) {
      reopen = await db.from('entry_approvals').select('id,reason').eq('entry_id', bal['ledger_id']).eq('action', 'reopen').eq('status', 'pending').maybeSingle();
    }
    return _DayData(rows(r[0]), bal, closings, widget.verify ? (r[2] as Map?)?.cast<String, dynamic>() : null, reopen);
  }

  void _reload() => _k.currentState?.reload();

  Future<void> _call(String fn, Map<String, dynamic> args, String ok) async {
    try {
      await db.rpc(fn, params: args);
      toast(ok);
      _reload();
    } catch (e) {
      ptError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    return AsyncBody<_DayData>(
      key: _k,
      load: _load,
      builder: (context, d, reload) {
        final t = q.toLowerCase();
        final list = d.entries.where((e) {
          if (sub != 'all' && e['entry_type'] != sub) return false;
          if (status.isNotEmpty && e['status'] != status) return false;
          if (pay.isNotEmpty) {
            final p = paymentsForEntry(e);
            if (pay == 'cash' ? p.cash <= 0 : pay == 'bank' ? p.bank <= 0 : p.outstanding <= 0) return false;
          }
          return t.isEmpty || '${(e['purchaser_companies'] as Map?)?['name'] ?? ''} ${e['invoice_no'] ?? ''} ${e['supplier_vat_no'] ?? ''} ${e['notes'] ?? ''}'.toLowerCase().contains(t);
        }).toList();
        final eligible = list.where((e) => e['entry_type'] == 'purchase' && e['status'] == 'pending' && !d.locked).toList();
        return Scaffold(
          floatingActionButton: !widget.verify && a.has('purchase_tax.entry.create')
              ? FloatingActionButton(heroTag: null, 
                  key: const Key('pt-new'),
                  onPressed: () async {
                    if (d.locked) return toast('This day is closed and locked. Reopen it from Daily Closing to add entries.');
                    if (await ptEntryForm(context, shopId: widget.shopId, date: widget.date, rules: widget.rules)) _reload();
                  },
                  child: const Icon(Icons.add),
                )
              : null,
          bottomNavigationBar: widget.verify && picked.isNotEmpty
              ? SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: FilledButton(
                      onPressed: busy ? null : () => _bulk(d.entries.where((e) => picked.contains(e['id'])).toList()),
                      child: Text('${tr('Verify selected')} (${picked.length}) · ${fsar(d.entries.where((e) => picked.contains(e['id'])).fold<num>(0, (s, e) => s + toNum(e['gross_halalas'])))}'),
                    ),
                  ),
                )
              : null,
          body: RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 90), children: [
              _summary(d.bal),
              if (d.locked) Center(child: Pill('🔒 ${tr('This day is closed and locked')}', color: AppColors.muted)),
              _quickDates(),
              Row(children: [
                Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search, size: 18), hintText: tr('Search entries')), onChanged: (v) => setState(() => q = v.trim()))),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _filters,
                  child: Container(width: 40, height: 42, decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)), child: Badge(isLabelVisible: sub != 'all' || status.isNotEmpty || pay.isNotEmpty, child: Icon(Icons.tune, size: 18, color: AppColors.foreground))),
                ),
                const SizedBox(width: 6),
                SizedBox(width: 92, child: GradientButton('Share', icon: Icons.share_outlined, height: 42, onPressed: () => _share(list))),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 10, 2, 4),
                child: Row(children: [
                  Expanded(child: Text(tr('Recent Entries'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
                  Text(widget.date == riyadhToday() ? tr('Today') : widget.date, style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
              if (widget.verify && d.entries.isNotEmpty) ...[
                Text('${d.entries.where((e) => e['status'] == 'verified').length}/${d.entries.length} ${tr('verified')} · ${d.entries.where((e) => e['status'] == 'pending').length} ${tr('pending')}',
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
                if (eligible.isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => setState(() {
                        final all = eligible.every((e) => picked.contains(e['id']));
                        all ? picked.clear() : picked.addAll(eligible.map((e) => '${e['id']}'));
                      }),
                      child: Text(eligible.every((e) => picked.contains(e['id'])) ? tr('Deselect All') : '${tr('Select All')} (${eligible.length})'),
                    ),
                  ),
              ],
              if (list.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 26),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                  child: Text(q.isNotEmpty ? tr('No entries match your search.') : '${tr('No entries for')} ${widget.date}.', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                ),
              for (final e in list) _entryCard(e, d, eligible.contains(e)),
              if (!widget.verify) _closingCard(d),
              if (widget.verify && d.day != null) _finalVerification(d),
            ]),
          ),
        );
      },
    );
  }

  Widget _summary(Map bal) {
    final showCash = widget.rules['can_cash_in'] != false;
    final neg = toNum(bal['cash_remaining']) < 0;
    Widget line(String l, dynamic v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(tr(l), style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w600 : FontWeight.w400))),
            Text(fsar(v), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]),
        );
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr(widget.date == riyadhToday() ? "Today's Financial Summary" : "Day's Financial Summary").toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .3)),
            const SizedBox(height: 4),
            if (showCash) ...[line('Total Cash Received', bal['received']), Divider(height: 1, color: AppColors.border.withValues(alpha: .5))],
            line('Cash Purchase', bal['cash_purchases']),
            Divider(height: 1, color: AppColors.border.withValues(alpha: .5)),
            line('Bank Purchase', bal['bank_purchases']),
            Divider(height: 1, color: AppColors.border.withValues(alpha: .5)),
            line('Due Purchase', bal['due_purchases']),
            Divider(height: 1, color: AppColors.border.withValues(alpha: .5)),
            line('Total Purchase', bal['purchases']),
          ]),
        ),
        if (showCash)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.vertical(bottom: Radius.circular(UiPrefs.instance.radius - 2))),
            child: Row(children: [
              Expanded(child: Text(tr('Cash Remaining'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(fsar(bal['cash_remaining']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: neg ? AppColors.danger : AppColors.primary)),
                Text('${tr('of')} ${fsar(bal['received'])} ${tr('received')}', style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ]),
            ]),
          ),
      ]),
    );
  }

  Widget _quickDates() {
    final today = riyadhToday();
    final y = ymd(DateTime.parse(today).subtract(const Duration(days: 1)));
    final custom = widget.date != today && widget.date != y;
    Widget seg(String label, bool on, VoidCallback f, {IconData? icon}) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: f,
            child: Container(
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(gradient: on ? primaryGradient() : null, color: on ? null : AppColors.card, borderRadius: BorderRadius.circular(12), border: on ? null : Border.all(color: AppColors.border)),
              child: icon != null && !on ? Icon(icon, size: 16, color: AppColors.muted) : Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? Colors.white : AppColors.foreground)),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        seg(tr('Yesterday'), widget.date == y, () => widget.onDate(y)),
        const SizedBox(width: 6),
        seg(tr('Today'), widget.date == today, () => widget.onDate(today)),
        const SizedBox(width: 6),
        seg(widget.date, custom, () async {
          final x = await pickDate(context, DateTime.parse(widget.date));
          if (x != null) widget.onDate(ymd(x));
        }, icon: Icons.calendar_today_outlined),
      ]),
    );
  }

  void _filters() {
    showSheet(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) {
          void up(VoidCallback f) {
            setState(f);
            set(() {});
          }

          return Padding(
            padding: const EdgeInsets.all(14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              FieldLabel('Type'),
              Wrap(spacing: 6, children: [for (final x in const [['all', 'All'], ['purchase', 'Purchases'], ['cash_in', 'Cash Received']]) ChoiceChip(label: Text(tr(x[1])), selected: sub == x[0], onSelected: (_) => up(() => sub = x[0]))]),
              FieldLabel('Payment'),
              Wrap(spacing: 6, children: [for (final x in const [['', 'All'], ['cash', 'Cash'], ['bank', 'Bank'], ['due', 'Due']]) ChoiceChip(label: Text(tr(x[1])), selected: pay == x[0], onSelected: (_) => up(() => pay = x[0]))]),
              FieldLabel('Status'),
              Wrap(spacing: 6, children: [for (final x in const [['', 'All'], ['pending', 'Pending'], ['verified', 'Verified'], ['rejected', 'Rejected']]) ChoiceChip(label: Text(tr(x[1])), selected: status == x[0], onSelected: (_) => up(() => status = x[0]))]),
            ]),
          );
        },
      ),
    );
  }

  void _share(List<Map<String, dynamic>> list) {
    if (list.isEmpty) return toast('No transactions found for the selected filters.');
    int sumPay(String k) => list.where((e) => e['entry_type'] == 'purchase' && e['status'] != 'rejected').fold(0, (s, e) {
          final p = paymentsForEntry(e);
          return s + (k == 'cash' ? p.cash : k == 'bank' ? p.bank : p.outstanding);
        });
    final inSum = list.where((e) => e['entry_type'] == 'cash_in' && e['status'] != 'rejected').fold<num>(0, (s, e) => s + toNum(e['gross_halalas']));
    final b = StringBuffer()
      ..writeln('*${widget.verify ? 'Purchase Tax Verification Statement' : 'Purchase Tax Daily Statement'}*')
      ..writeln('${widget.shopName} · ${widget.date}')
      ..writeln('Entries: ${list.length}')
      ..writeln('Cash Received: ${fsar(inSum)}')
      ..writeln('Cash Purchase: ${fsar(sumPay('cash'))}')
      ..writeln('Bank Purchase: ${fsar(sumPay('bank'))}')
      ..writeln('Due Purchase: ${fsar(sumPay('due'))}')
      ..writeln('');
    for (final e in list) {
      b.writeln('${fmtDateTime(e['created_at'])} · ${e['entry_type'] == 'purchase' ? ((e['purchaser_companies'] as Map?)?['name'] ?? '—') : 'Cash Received'} · ${fsar(e['gross_halalas'])} · ${e['status']}');
    }
    final title = widget.verify ? 'Purchase Tax Verification Statement' : 'Purchase Tax Daily Statement';
    showSheet(context, (c) => Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: Text(tr('Share as PDF')),
            onTap: () {
              Navigator.pop(c);
              sharePdf('purchase-tax-${widget.date}.pdf', [
                pdfHeader(title, subtitle: '${widget.shopName} · ${widget.date}', branch: widget.shopName),
                pdfTable(['Time', 'Type', 'Company', 'Invoice', 'Payment', 'Amount', 'Status'], [
                  for (final e in list)
                    [fmtDateTime(e['created_at']), e['entry_type'] == 'purchase' ? 'Purchase' : 'Cash Received', '${(e['purchaser_companies'] as Map?)?['name'] ?? '—'}', '${e['invoice_no'] ?? ''}', '${e['payment_type'] ?? ''}'.toUpperCase(), fsar(e['gross_halalas']), '${e['status']}'],
                ], right: {5}),
                pdfSummary([['Entries', '${list.length}'], ['Cash Received', fsar(inSum)], ['Cash Purchase', fsar(sumPay('cash'))], ['Bank Purchase', fsar(sumPay('bank'))], ['Due Purchase', fsar(sumPay('due'))]]),
              ], text: title).catchError((e) => toastError(e));
            },
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: Text(tr('Share as Images')),
            onTap: () async {
              Navigator.pop(c);
              const per = 18;
              for (var i = 0; i < list.length || i == 0; i += per) {
                final part = list.skip(i).take(per).toList();
                await shareCardImage(
                  context,
                  ShareCardData(
                    subtitle: title,
                    subtitleSecondary: '${widget.shopName}${list.length > per ? ' · ${i ~/ per + 1}/${(list.length / per).ceil()}' : ''}',
                    amount: fsar(sumPay('cash') + sumPay('bank') + sumPay('due')),
                    amountLabel: 'Total Purchase',
                    date: widget.date,
                    badge: '${list.length} ${tr('entries')}',
                    rows: [
                      if (i == 0) ...[
                        ShareRow('Cash Received', fsar(inSum)),
                        ShareRow('Cash Purchase', fsar(sumPay('cash'))),
                        ShareRow('Bank Purchase', fsar(sumPay('bank'))),
                        ShareRow('Due Purchase', fsar(sumPay('due'))),
                      ],
                      for (final e in part)
                        ShareRow('${fmtDateTime(e['created_at']).split(' ').last} · ${e['entry_type'] == 'purchase' ? ((e['purchaser_companies'] as Map?)?['name'] ?? '—') : 'Cash Received'}', '${fsar(e['gross_halalas'])} · ${e['status']}'),
                    ],
                    footerNote: 'Purchase Tax By ShRiAh Group',
                    caption: title,
                  ),
                );
                if (list.isEmpty) break;
              }
            },
          ),
          ListTile(leading: const Icon(Icons.text_snippet_outlined), title: Text(tr('Share as text')), onTap: () { Navigator.pop(c); Share.share(b.toString()); }),
          ListTile(
            leading: const Icon(Icons.copy_outlined),
            title: Text(tr('Copy Summary')),
            onTap: () async {
              Navigator.pop(c);
              await Clipboard.setData(ClipboardData(text: b.toString()));
              toast('Summary copied');
            },
          ),
        ]));
  }

  Future<void> _bulk(List<Map<String, dynamic>> rowsPicked) async {
    setState(() => busy = true);
    try {
      final res = await db.rpc('pt_bulk_verify', params: {'_ids': rowsPicked.map((e) => e['id']).toList()});
      final sk = (res is Map ? res['skipped'] as List? : null) ?? [];
      toast('${res is Map ? res['verified'] ?? 0 : 0} of ${rowsPicked.length} verified${sk.isNotEmpty ? ', ${sk.length} not verified' : ''}');
      picked.clear();
      _reload();
    } catch (e) {
      ptError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _entryCard(Map<String, dynamic> e, _DayData d, bool selectable) {
    final cashIn = e['entry_type'] == 'cash_in';
    final st = '${e['status']}';
    final stColor = st == 'verified' ? AppColors.success : (st == 'rejected' ? AppColors.muted : AppColors.warning);
    return Card(
      child: Column(children: [
        ListTile(
          key: Key('pt-entry-${e['id']}'),
          leading: widget.verify && selectable
              ? Checkbox(value: picked.contains(e['id']), onChanged: (v) => setState(() => v == true ? picked.add('${e['id']}') : picked.remove(e['id'])))
              : Icon(cashIn ? Icons.south_west : Icons.inventory_2_outlined, color: cashIn ? AppColors.success : Colors.orange),
          title: Text(cashIn ? tr('Cash Received') : '${(e['purchaser_companies'] as Map?)?['name'] ?? 'Purchase'}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${fmtDateTime(e['created_at'])}${!cashIn ? ' · ${'${e['payment_type'] ?? ''}'.toUpperCase()} · ${_treat[e['vat_treatment']] ?? ''}${e['invoice_no'] != null ? ' · Inv ${e['invoice_no']}' : ''}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${cashIn ? '+ ' : '− '}${fsar(e['gross_halalas'])}',
                style: TextStyle(fontWeight: FontWeight.w800, color: cashIn ? AppColors.success : null, decoration: st == 'rejected' ? TextDecoration.lineThrough : null)),
            Pill(tr(st), color: stColor),
          ]),
          onTap: () => _detail(e, d),
        ),
        if (widget.verify && st == 'pending' && !d.locked)
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: busy
                  ? null
                  : () async {
                      final r = await promptText(context, 'Reject ${cashIn ? 'Cash Received' : 'Purchase'}', hint: 'Reason (required)');
                      if (r == null || r.trim().isEmpty) return;
                      await _call('pt_verify_one', {'_id': e['id'], '_action': 'reject', '_reason': r.trim()}, 'Entry rejected');
                    },
              child: Text(tr('Reject')),
            ),
            FilledButton.tonal(
              key: Key('pt-verify-${e['id']}'),
              onPressed: busy ? null : () => _call('pt_verify_one', {'_id': e['id'], '_action': 'verify', '_reason': null}, 'Entry verified successfully.'),
              child: Text(tr('Verify')),
            ),
            const SizedBox(width: 8),
          ]),
      ]),
    );
  }

  void _detail(Map<String, dynamic> e, _DayData d) {
    final a = AppSession.instance.access!;
    final noVerify = widget.rules['needs_verify'] == false;
    final canChange = !d.locked && (e['status'] == 'pending' || (e['status'] == 'verified' && noVerify && !a.isAdmin && e['created_by'] == a.userId));
    final p = paymentsForEntry(e);
    final purchase = e['entry_type'] == 'purchase';
    showSheet(
      context,
      (c) => FutureBuilder<(List<Map<String, dynamic>>, List<Map<String, dynamic>>, Map<String, String>)>(
        future: () async {
          final r = await Future.wait<dynamic>([
            db.from('pt_audit').select().eq('entry_id', e['id']).order('created_at'),
            db.from('pt_entry_attachments').select('id,path,file_name').eq('entry_id', e['id']).order('created_at'),
            profileNames(),
          ]);
          return (rows(r[0]), rows(r[1]), r[2] as Map<String, String>);
        }(),
        builder: (c, s) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
          Text(purchase ? tr('Purchase') : tr('Cash Received'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(fsar(e['gross_halalas']), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          KV('Business date', '${e['entry_date'] ?? '—'}'),
          KV('Created at', fmtDateTime(e['created_at'])),
          KV('Status', tr('${e['status']}')),
          if (purchase) ...[
            KV('Company', '${(e['purchaser_companies'] as Map?)?['name'] ?? '—'}'),
            KV('Payment Status', tr(p.status)),
            KV('Cash Paid', fsar(p.cash)),
            KV('Bank Paid', fsar(p.bank)),
            KV('Original Due', fsar(e['original_due_halalas'] ?? p.due)),
            KV('Outstanding Due', fsar(p.outstanding)),
            if (e['bank_payment_method'] != null) KV('Bank Payment Method', '${e['bank_payment_method']}'),
            if (e['bank_account'] != null) KV('Bank Account', '${e['bank_account']}'),
            if (e['bank_reference'] != null) KV('Transaction Reference', '${e['bank_reference']}'),
            KV('Company VAT No.', '${e['supplier_vat_no'] ?? '—'}'),
            KV('Tax invoice', '${e['invoice_no'] ?? '—'}'),
            KV('Invoice date', '${e['invoice_date'] ?? '—'}'),
            KV('Treatment', _treat[e['vat_treatment']] ?? ''),
            KV('Classification', _class[e['classification']] ?? ''),
            KV('Calculation', e['amount_mode'] == 'inclusive' ? 'Inclusive' : 'Exclusive'),
            KV('VAT rate', e['vat_treatment'] == 'standard' ? pctBp(e['vat_rate_bp']) : '0%'),
            KV('Before tax', fsar(e['net_halalas'])),
            KV('VAT amount', fsar(e['vat_halalas'])),
            KV('After tax', fsar(e['gross_halalas'])),
            KV('Recoverable', e['recoverable'] == true ? 'Yes' : 'No'),
          ],
          if (e['notes'] != null) KV('Note', '${e['notes']}'),
          if (s.hasData && s.data!.$2.isNotEmpty) ...[
            FieldLabel('Attachments'),
            Wrap(spacing: 6, children: [
              for (final att in s.data!.$2)
                ActionChip(
                  avatar: const Icon(Icons.attach_file, size: 16),
                  label: Text('${att['file_name'] ?? 'File'}', overflow: TextOverflow.ellipsis),
                  onPressed: () async {
                    try {
                      final u = await db.storage.from(ptAttBucket).createSignedUrl('${att['path']}', 600);
                      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
                    } catch (err) {
                      toastError(err);
                    }
                  },
                ),
            ]),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            if (a.has('purchase_tax.entry.edit') && !widget.verify)
              OutlinedButton.icon(
                onPressed: canChange
                    ? () async {
                        Navigator.pop(c);
                        if (await ptEntryForm(context, shopId: widget.shopId, date: widget.date, rules: widget.rules, edit: e)) _reload();
                      }
                    : null,
                icon: const Icon(Icons.edit, size: 16),
                label: Text(tr('Edit')),
              ),
            if (canChange && a.has('purchase_tax.entry.delete'))
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  final r = await promptText(c, 'Delete this entry?', hint: 'Reason (required)');
                  if (r == null || r.trim().isEmpty) return;
                  try {
                    await db.from('pt_entries').update({'is_deleted': true, 'void_reason': r.trim()}).eq('id', e['id']);
                    toast('Entry deleted');
                    if (c.mounted) Navigator.pop(c);
                    _reload();
                  } catch (err) {
                    ptError(err);
                  }
                },
                icon: const Icon(Icons.delete_outline, size: 16),
                label: Text(tr('Delete')),
              ),
          ]),
          if (s.hasData && s.data!.$1.isNotEmpty) ...[
            const Divider(),
            FieldLabel('Audit History'),
            for (final au in s.data!.$1)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${const {'create': 'Created', 'update': 'Updated', 'delete': 'Deleted (voided)'}[au['action']] ?? au['action']} · ${s.data!.$3['${au['actor']}'] ?? ''} · ${fmtDateTime(au['created_at'])}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  if (au['action'] == 'update')
                    for (final df in _auditDiff(au['old_data'] as Map?, au['new_data'] as Map?)) Text('${df.$1}: ${df.$2} → ${df.$3}', style: const TextStyle(fontSize: 11)),
                ]),
              ),
          ],
        ]),
      ),
    );
  }

  static const _auditFields = {
    'entry_date': 'Business date', 'invoice_no': 'Tax invoice', 'invoice_date': 'Invoice date', 'supplier_vat_no': 'Company VAT No.', 'amount_mode': 'Calculation',
    'vat_treatment': 'Treatment', 'classification': 'Classification', 'recoverable': 'Recoverable', 'vat_rate_bp': 'VAT rate', 'entered_halalas': 'Entered amount',
    'net_halalas': 'Before tax', 'vat_halalas': 'VAT amount', 'gross_halalas': 'After tax', 'payment_type': 'Payment type', 'cash_paid_halalas': 'Cash paid',
    'bank_paid_halalas': 'Bank paid', 'outstanding_due_halalas': 'Outstanding due', 'bank_payment_method': 'Bank method', 'bank_account': 'Bank account',
    'bank_reference': 'Bank reference', 'notes': 'Note', 'status': 'Status', 'company_id': 'Company', 'is_deleted': 'Deleted', 'void_reason': 'Delete reason',
  };

  List<(String, String, String)> _auditDiff(Map? o, Map? n) {
    if (o == null || n == null) return [];
    String show(String k, dynamic v) {
      if (v == null || v == '') return '—';
      if (k.endsWith('_halalas')) return fsar(v);
      if (k == 'vat_rate_bp') return pctBp(v);
      if (v is bool) return v ? 'Yes' : 'No';
      return '$v';
    }

    return [
      for (final k in _auditFields.keys)
        if ('${o[k]}' != '${n[k]}') (_auditFields[k]!, show(k, o[k]), show(k, n[k])),
    ];
  }

  Widget _closingCard(_DayData d) {
    final bal = d.bal;
    if (bal['ledger_id'] == null) return const SizedBox.shrink();
    final a = AppSession.instance.access!;
    final noVerify = widget.rules['needs_verify'] == false;
    final canClose = a.has('purchase_tax.close.close') || (noVerify && !a.isAdmin && a.has('purchase_tax.entry.create'));
    final ready = toNum(bal['pending']) == 0 && toNum(bal['rejected']) == 0;
    return SectionCard(
      title: 'Daily Closing',
      trailing: Pill(tr(d.locked ? 'Verified & Locked' : (ready ? 'Ready to Close' : 'Open')), color: d.locked ? AppColors.success : (ready ? AppColors.primary : AppColors.warning)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${bal['verified']} ${tr('verified')} · ${bal['pending']} ${tr('pending')} · ${bal['rejected']} ${tr('rejected')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        if (!d.locked && !ready) Text(tr('Verify every purchase and resolve rejected entries before closing this day.'), style: const TextStyle(fontSize: 12, color: AppColors.warning)),
        if (!d.locked && canClose)
          FilledButton.icon(
            onPressed: !ready
                ? null
                : () async {
                    final note = await promptText(context, 'Close & Lock this day?', hint: 'Note (optional)', required: false);
                    if (note == null) return;
                    await _call('pt_close_day', {'_ledger': bal['ledger_id'], '_note': note.trim().isEmpty ? null : note.trim()}, 'Day closed and locked');
                  },
            icon: const Icon(Icons.lock),
            label: Text(tr('Close & Lock Day')),
          ),
        if (d.locked && a.isAdmin)
          OutlinedButton(
            onPressed: () async {
              final r = await promptText(context, 'Reopen this day?', hint: 'Reason (required)');
              if (r == null || r.trim().isEmpty) return;
              await _call('pt_reopen_day', {'_ledger': bal['ledger_id'], '_reason': r.trim()}, 'Day reopened');
            },
            child: Text(tr('Reopen Day')),
          ),
        if (d.locked && !a.isAdmin)
          d.pendingReopen != null
              ? Text('${tr('Reopen request sent — waiting for the Admin.')} ${tr('Reason')}: ${d.pendingReopen!['reason']}', style: const TextStyle(fontSize: 12, color: AppColors.warning))
              : OutlinedButton.icon(
                  onPressed: () async {
                    final r = await promptText(context, 'Request to reopen this day', hint: 'Reason (required)');
                    if (r == null || r.trim().isEmpty) return;
                    await _call('pt_request_reopen', {'_ledger': bal['ledger_id'], '_reason': r.trim()}, 'Request sent');
                  },
                  icon: const Icon(Icons.lock_open),
                  label: Text(tr('Request to Reopen')),
                ),
        if (d.closings.isNotEmpty) ...[
          const Divider(),
          for (final c in d.closings) KV('${tr('Version')} ${c['version']}${c['note'] != null ? ' · ${c['note']}' : ''}', fmtDateTime(c['closed_at'])),
        ],
      ]),
    );
  }

  Widget _finalVerification(_DayData d) {
    final v = d.day!;
    final f = v['final'] as Map?;
    return _FinalVerification(v: v, f: f, shopId: widget.shopId, date: widget.date, locked: d.locked, onDone: _reload);
  }
}

class _FinalVerification extends StatefulWidget {
  final Map v;
  final Map? f;
  final String shopId, date;
  final bool locked;
  final VoidCallback onDone;
  const _FinalVerification({required this.v, required this.f, required this.shopId, required this.date, required this.locked, required this.onDone});
  @override
  State<_FinalVerification> createState() => _FinalVerificationState();
}

class _FinalVerificationState extends State<_FinalVerification> {
  String? path;
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.v, f = widget.f;
    final total = toNum(v['total']), pending = toNum(v['pending']), rejected = toNum(v['rejected']);
    final ready = total > 0 && pending == 0 && rejected == 0;
    final blocker = widget.locked
        ? 'This day is closed and locked.'
        : total == 0
            ? 'No entries for this shop and date.'
            : pending > 0
                ? '${pending.toInt()} entries still pending.'
                : rejected > 0
                    ? '${rejected.toInt()} entries are rejected.'
                    : path == null
                        ? 'Attach the verification image.'
                        : null;
    return SectionCard(
      title: 'Final Verification',
      trailing: Pill('${v['verified']}/${v['total']} ${tr('verified')}', color: AppColors.muted),
      child: FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (f != null) ...[
            Text(v['status'] == 'review_required' ? tr('Review Required — entries changed after Final Verification') : tr('Final Verified'),
                style: TextStyle(fontWeight: FontWeight.w700, color: v['status'] == 'review_required' ? AppColors.danger : AppColors.success)),
            Text('${tr('By')} ${names.data?['${f['final_by']}'] ?? ''} · ${fmtDateTime(f['final_at'])} · ${f['total_entries']} ${tr('entries')} · ${tr('revision')} ${f['revision']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Wrap(spacing: 8, children: [
              if (v['can_view_image'] == true)
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final u = await db.storage.from(ptVerifyBucket).createSignedUrl('${f['image_path']}', 600);
                      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
                    } catch (e) {
                      toastError(e);
                    }
                  },
                  icon: const Icon(Icons.image),
                  label: Text(tr('View Image')),
                ),
              if (v['can_reopen'] == true)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final r = await promptText(context, 'Reason for reopening this Final Verification?');
                          if (r == null || r.trim().isEmpty) return;
                          try {
                            await db.rpc('pt_reopen_day_verification', params: {'_shop': widget.shopId, '_date': widget.date, '_reason': r.trim()});
                            toast('Final Verification reopened. History is kept.');
                            widget.onDone();
                          } catch (e) {
                            ptError(e);
                          }
                        },
                  icon: const Icon(Icons.lock_open),
                  label: Text(tr('Reopen')),
                ),
            ]),
          ] else if (v['can_final'] == true) ...[
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final file = await pickAttachment(context, allowPdf: false);
                      if (file == null) return;
                      setState(() => busy = true);
                      try {
                        final p = '${AppSession.instance.user!.id}/${widget.shopId}/${widget.date}/${DateTime.now().microsecondsSinceEpoch}.${file.ext}';
                        await db.storage.from(ptVerifyBucket).uploadBinary(p, file.bytes, fileOptions: FileOptions(contentType: file.contentType));
                        setState(() => path = p);
                        toast('Image uploaded');
                      } catch (e) {
                        toast('Upload failed: $e', error: true);
                      }
                      if (mounted) setState(() => busy = false);
                    },
              icon: Icon(path == null ? Icons.photo_camera : Icons.check_circle),
              label: Text(tr(path == null ? 'Attach verification image' : 'Image attached')),
            ),
            if (blocker != null) Text(tr(blocker), style: const TextStyle(fontSize: 12, color: AppColors.warning)),
            FilledButton(
              onPressed: busy || !ready || path == null || widget.locked
                  ? null
                  : () async {
                      if (!await confirm(context, 'Complete Final Verification?')) return;
                      setState(() => busy = true);
                      try {
                        await db.rpc('pt_final_verify_day', params: {'_shop': widget.shopId, '_date': widget.date, '_image': path});
                        toast('Daily verification completed successfully.');
                        widget.onDone();
                      } catch (e) {
                        ptError(e);
                      }
                      if (mounted) setState(() => busy = false);
                    },
              child: Text(tr('Final Verify Day')),
            ),
          ] else
            Text(tr('Final Verification is not available for your account.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
    );
  }
}

// ---------------- Entry form ----------------
Future<bool> ptEntryForm(BuildContext context, {required String shopId, required String date, required Map<String, dynamic> rules, Map<String, dynamic>? edit}) async {
  final companies = rows(await db.from('purchaser_companies').select().order('name'));
  if (!context.mounted) return false;
  var kind = '${edit?['entry_type'] ?? 'purchase'}';
  final canCashIn = rules['can_cash_in'] != false;
  final p0 = edit == null ? null : paymentsForEntry(edit);
  String? companyId = edit?['company_id']?.toString();
  final amount = TextEditingController(text: edit == null ? '' : (toNum(edit['entered_halalas']) / 100).toStringAsFixed(2));
  var mode = '${edit?['amount_mode'] ?? 'inclusive'}', treatment = '${edit?['vat_treatment'] ?? 'standard'}', klass = '${edit?['classification'] ?? 'domestic'}';
  var recoverable = edit?['recoverable'] ?? true;
  var vatNo = '${edit?['supplier_vat_no'] ?? ''}';
  final invoice = TextEditingController(text: '${edit?['invoice_no'] ?? ''}');
  var invDate = '${edit?['invoice_date'] ?? (edit == null ? riyadhToday() : date)}';
  final notes = TextEditingController(text: '${edit?['notes'] ?? ''}');
  final rate = TextEditingController(text: '${toNum(edit?['vat_rate_bp'] ?? 1500) / 100}'.replaceAll(RegExp(r'\.0$'), ''));
  final cashC = TextEditingController(text: p0 == null ? '' : (p0.cash / 100).toStringAsFixed(2)), bankC = TextEditingController(text: p0 == null ? '' : (p0.bank / 100).toStringAsFixed(2));
  final bankMethod = TextEditingController(text: '${edit?['bank_payment_method'] ?? ''}'), bankAcc = TextEditingController(text: '${edit?['bank_account'] ?? ''}'), bankRef = TextEditingController(text: '${edit?['bank_reference'] ?? ''}');
  var payMode = p0 == null
      ? 'cash'
      : (p0.cash > 0 && p0.bank == 0 && p0.due == 0)
          ? 'cash'
          : (p0.bank > 0 && p0.cash == 0 && p0.due == 0)
              ? 'bank'
              : (p0.cash == 0 && p0.bank == 0)
                  ? 'due'
                  : 'split';
  final atts = <PickedFile>[];
  var saving = false;
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final rateBp = treatment == 'standard' ? ((double.tryParse(rate.text) ?? 0) * 100).round() : 0;
      final calc = computeVat(parseSAR(amount.text) ?? 0, mode, rateBp);
      final cashH = payMode == 'cash' ? calc.gross : payMode == 'split' ? parsePayment(cashC.text) : 0;
      final bankH = payMode == 'bank' ? calc.gross : payMode == 'split' ? parsePayment(bankC.text) : 0;
      final pay = paymentBreakdown(calc.gross, cashH ?? 0, bankH ?? 0);
      final payErr = cashH == null
          ? 'Cash Amount must be zero or a positive amount with up to 2 decimals.'
          : bankH == null
              ? 'Bank Amount must be zero or a positive amount with up to 2 decimals.'
              : !pay.valid
                  ? 'Cash + Bank cannot exceed Purchase After Tax.'
                  : null;
      final purchase = kind == 'purchase';
      Future<void> save() async {
        if (saving) return;
        try {
          if (purchase && companyId == null) throw Exception('Choose a company');
          if (purchase && invoice.text.trim().isEmpty) throw Exception('Tax Invoice Number is required.');
          final amt = parseSAR(amount.text);
          if (amt == null) throw Exception('Enter a valid amount (up to 2 decimals)');
          final entryDay = purchase && invDate.isNotEmpty ? invDate : date;
          if (entryDay.compareTo(riyadhToday()) > 0) throw Exception('Tax Invoice Date cannot be in the future');
          final row = <String, dynamic>{'shop_id': shopId, 'entry_date': entryDay, 'entry_type': kind, 'entered_halalas': amt, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim()};
          if (purchase) {
            if (treatment == 'standard' && (!(rateBp > 0) || rateBp > 10000)) throw Exception('VAT rate must be above 0 and at most 100%');
            if (payErr != null) throw Exception(payErr);
            String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
            row.addAll({
              'vat_rate_bp': rateBp, 'cash_paid_halalas': cashH, 'bank_paid_halalas': bankH,
              'bank_payment_method': (bankH ?? 0) > 0 ? t(bankMethod) : null, 'bank_account': (bankH ?? 0) > 0 ? t(bankAcc) : null, 'bank_reference': (bankH ?? 0) > 0 ? t(bankRef) : null,
              'company_id': companyId, 'amount_mode': mode, 'vat_treatment': treatment, 'classification': klass, 'recoverable': recoverable, 'payment_type': pay.type,
              'supplier_vat_no': vatNo.trim().isEmpty ? null : vatNo.trim(), 'invoice_no': invoice.text.trim(), 'invoice_date': invDate.isEmpty ? null : invDate,
            });
          }
          set(() => saving = true);
          final saved = edit != null
              ? await db.from('pt_entries').update(row).eq('id', edit['id']).select('id').single()
              : await db.from('pt_entries').insert(row).select('id').single();
          for (final f in atts) {
            final path = '${saved['id']}/${DateTime.now().microsecondsSinceEpoch}.${f.ext}';
            await db.storage.from(ptAttBucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
            await db.from('pt_entry_attachments').insert({'entry_id': saved['id'], 'path': path, 'file_name': f.name, 'content_type': f.contentType, 'size_bytes': f.bytes.length});
          }
          toast(edit != null ? 'Entry updated' : 'Saved');
          if (ctx.mounted) Navigator.pop(ctx, true);
        } catch (e) {
          set(() => saving = false);
          if ('$e'.contains('23505')) return toast('This company already has a purchase with this Tax Invoice Number', error: true);
          if (edit != null && handleEntryRuleError(e)) return;
          ptError(e);
        }
      }

      return Scaffold(
        appBar: AppBar(title: Text(tr(edit != null ? 'Edit Entry' : 'New Entry'))),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          if (edit == null && canCashIn)
            SegmentedButton<String>(
              segments: [ButtonSegment(value: 'purchase', label: Text(tr('Purchase'))), ButtonSegment(value: 'cash_in', label: Text(tr('Cash Received')))],
              selected: {kind},
              onSelectionChanged: (s) => set(() => kind = s.first),
            ),
          if (purchase) ...[
            DropdownButtonFormField<String>(
              key: const Key('pt-company'),
              initialValue: companyId,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Company')),
              items: [for (final c in companies.where((c) => c['is_active'] != false || c['id'] == companyId)) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => set(() {
                companyId = v;
                vatNo = '${companies.firstWhere((c) => c['id'] == v)['vat_number'] ?? ''}';
              }),
            ),
            KV('Company VAT Number', vatNo.isEmpty ? (companyId == null ? tr('Select a company') : tr('VAT Number not available')) : vatNo),
            TextField(key: const Key('pt-invoice'), controller: invoice, decoration: InputDecoration(labelText: tr('Tax Invoice Number *'))),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final x = await pickDate(ctx, DateTime.parse(invDate.isEmpty ? riyadhToday() : invDate));
                    if (x != null) set(() => invDate = ymd(x));
                  },
                  child: Text('${tr('Tax Invoice Date')}: $invDate'),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: mode,
                items: [DropdownMenuItem(value: 'inclusive', child: Text(tr('Inclusive'))), DropdownMenuItem(value: 'exclusive', child: Text(tr('Exclusive')))],
                onChanged: (v) => set(() => mode = v ?? mode),
              ),
            ]),
          ],
          TextField(
            key: const Key('pt-amount'),
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr(purchase ? (mode == 'inclusive' ? 'Purchase After Tax (SAR)' : 'Purchase Before Tax (SAR)') : 'Amount (SAR)')),
            onChanged: (_) => set(() {}),
          ),
          if (purchase) ...[
            ExpansionTile(
              title: Text(tr('VAT Settings'), style: const TextStyle(fontSize: 14)),
              subtitle: Text('${_treat[treatment]} · ${_class[klass]} · ${treatment == 'standard' ? '${rate.text}%' : '0%'}', style: const TextStyle(fontSize: 12)),
              children: [
                DropdownButtonFormField<String>(isExpanded: true, initialValue: treatment, decoration: InputDecoration(labelText: tr('VAT Treatment')), items: [for (final e in _treat.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))], onChanged: (v) => set(() => treatment = v ?? treatment)),
                DropdownButtonFormField<String>(isExpanded: true, initialValue: klass, decoration: InputDecoration(labelText: tr('Classification')), items: [for (final e in _class.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))], onChanged: (v) => set(() => klass = v ?? klass)),
                TextField(controller: rate, enabled: treatment == 'standard', keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('VAT Rate (%)')), onChanged: (_) => set(() {})),
              ],
            ),
            FieldLabel('Payment Type'),
            Wrap(spacing: 6, children: [
              for (final m in const ['cash', 'bank', 'due', 'split'])
                ChoiceChip(
                  label: Text(tr(m[0].toUpperCase() + m.substring(1))),
                  selected: payMode == m,
                  onSelected: (_) => set(() {
                    payMode = m;
                    if (m == 'split') {
                      cashC.clear();
                      bankC.clear();
                    }
                  }),
                ),
            ]),
            if (payMode == 'split')
              Row(children: [
                Expanded(child: TextField(controller: cashC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Cash Amount (SAR)')), onChanged: (_) => set(() {}))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: bankC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Bank Amount (SAR)')), onChanged: (_) => set(() {}))),
              ]),
            Row(children: [
              Expanded(child: KV('Cash Paid', payErr != null ? '—' : fsar(pay.cash))),
              const SizedBox(width: 6),
              Expanded(child: KV('Bank Paid', payErr != null ? '—' : fsar(pay.bank))),
            ]),
            KV('Remaining Due', payErr != null ? '—' : fsar(pay.due), color: payErr != null ? AppColors.danger : null),
            if (payErr != null) Text(tr(payErr), style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            if ((bankH ?? 0) > 0)
              ExpansionTile(title: Text(tr('Bank details (optional)'), style: const TextStyle(fontSize: 13)), children: [
                TextField(controller: bankMethod, decoration: InputDecoration(labelText: tr('Bank Payment Method'))),
                TextField(controller: bankAcc, decoration: InputDecoration(labelText: tr('Bank Account'))),
                TextField(controller: bankRef, decoration: InputDecoration(labelText: tr('Transaction Reference'))),
              ]),
            Card(
              color: AppColors.border.withValues(alpha: .4),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(child: Column(children: [Text(tr('Before Tax'), style: const TextStyle(fontSize: 11)), Text(fsar(calc.net), style: const TextStyle(fontWeight: FontWeight.w700))])),
                  Expanded(child: Column(children: [Text(tr('VAT Amount'), style: const TextStyle(fontSize: 11)), Text(fsar(calc.vat), style: const TextStyle(fontWeight: FontWeight.w700))])),
                  Expanded(child: Column(children: [Text(tr('After Tax'), style: const TextStyle(fontSize: 11)), Text(fsar(calc.gross), style: const TextStyle(fontWeight: FontWeight.w700))])),
                ]),
              ),
            ),
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: recoverable == true, title: Text(tr('Input VAT is recoverable')), onChanged: (v) => set(() => recoverable = v ?? true)),
            Wrap(spacing: 6, children: [
              for (final f in atts) InputChip(label: Text(f.name, overflow: TextOverflow.ellipsis), onDeleted: () => set(() => atts.remove(f))),
              ActionChip(
                avatar: const Icon(Icons.add_a_photo, size: 16),
                label: Text(tr('Invoice photo')),
                onPressed: () async {
                  final f = await pickAttachment(ctx);
                  if (f != null) set(() => atts.add(f));
                },
              ),
            ]),
          ],
          TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('pt-save'),
            onPressed: saving || (purchase && payErr != null) ? null : save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(saving ? tr('Saving…') : tr(edit != null ? 'Save Changes' : (purchase ? 'Save Purchase' : 'Save'))),
          ),
        ]),
      );
    }),
  ));
  return r == true;
}

// ---------------- Companies ----------------
String _initials(Map c) {
  final s = '${c['code'] ?? c['name'] ?? '?'}'.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  return s.isEmpty ? '?' : s.substring(0, s.length < 3 ? s.length : 3).toUpperCase();
}

const supplierTypes = {'saudi_company': 'Saudi Company', 'saudi_individual': 'Saudi Individual Establishment', 'foreign_supplier': 'Foreign Company', 'government_entity': 'Government Entity', 'other': 'Other'};
const vatStatuses = {'registered': 'VAT Registered', 'not_registered': 'Not VAT Registered', 'unknown': 'Unknown / Not Provided', 'pending_verification': 'Pending Verification'};
const verificationStatuses = {'not_checked': 'Not Checked', 'format_validated': 'Format Validated', 'verification_pending': 'Verification Pending', 'manually_verified': 'Manually Verified', 'verification_failed': 'Verification Failed'};

class CompaniesTab extends StatefulWidget {
  final Map<String, dynamic> rules;
  const CompaniesTab({super.key, required this.rules});
  @override
  State<CompaniesTab> createState() => _CompaniesTabState();
}

class _CompaniesTabState extends State<CompaniesTab> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '', status = 'active';

  bool get _admin => AppSession.instance.access!.isAdmin;
  bool get canAdd => _admin || widget.rules['sup_add'] == true;
  bool get canEdit => _admin || widget.rules['sup_edit'] == true;
  bool get canStatus => _admin || widget.rules['sup_delete'] == true;
  bool get needsReason => !_admin && widget.rules['sup_needs_approval'] == true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: canAdd
          ? FloatingActionButton(heroTag: null, 
              key: const Key('pt-co-add'),
              onPressed: () async {
                if (await supplierForm(context, needsReason: needsReason)) _k.currentState?.reload();
              },
              child: const Icon(Icons.add_business),
            )
          : null,
      body: AsyncBody<(List<Map<String, dynamic>>, int)>(
        key: _k,
        load: () async {
          final r = await Future.wait<dynamic>([
            db.from('purchaser_companies').select().order('name'),
            if (_admin) db.from('review_requests').select('id').eq('status', 'pending'),
            if (_admin) db.from('entry_approvals').select('id').eq('status', 'pending'),
          ]);
          return (rows(r[0]), _admin ? rows(r[1]).length + rows(r[2]).length : 0);
        },
        builder: (context, d, reload) {
          final (all, waiting) = d;
          final t = q.toLowerCase();
          final list = all.where((c) => (status == 'all' || (status == 'active') == (c['is_active'] != false)) &&
              (t.isEmpty || '${c['name']} ${c['code'] ?? ''} ${c['vat_number'] ?? ''} ${c['cr_number'] ?? ''} ${c['arabic_name'] ?? ''} ${c['mobile_number'] ?? ''}'.toLowerCase().contains(t))).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [
            if (waiting > 0)
              Card(
                color: AppColors.warning.withValues(alpha: .08),
                child: ListTile(title: Text('$waiting ${tr('waiting for your review')}'), trailing: Text(tr('Open Review →'), style: TextStyle(color: AppColors.primary))),
              ),
            TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search name, VAT, CR, mobile')), onChanged: (v) => setState(() => q = v.trim())),
            Wrap(spacing: 6, children: [for (final s in const [['active', 'Active'], ['inactive', 'Inactive'], ['all', 'All']]) ChoiceChip(label: Text(tr(s[1])), selected: status == s[0], onSelected: (_) => setState(() => status = s[0]))]),
            if (list.isEmpty) EmptyState('No companies'),
            for (final c in list)
              ListTile(
                leading: CircleAvatar(child: Text(_initials(c), style: const TextStyle(fontSize: 11))),
                title: Text('${c['name']}', style: TextStyle(color: c['is_active'] == false ? AppColors.muted : null)),
                subtitle: Text([if (c['vat_number'] != null) 'VAT ${c['vat_number']}', c['mobile_number'] ?? c['phone'], c['city']].where((x) => x != null).join(' · ')),
                trailing: c['verification_status'] == 'manually_verified' ? const Icon(Icons.verified, color: AppColors.success, size: 18) : null,
                onTap: () => _detail(c, reload),
              ),
          ]);
        },
      ),
    );
  }

  void _detail(Map<String, dynamic> c, Future<void> Function() reload) {
    showSheet(
      context,
      (s) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        Text('${c['name']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        if (c['arabic_name'] != null) Text('${c['arabic_name']}', textDirection: TextDirection.rtl),
        KV('Short Name', '${c['code'] ?? '—'}'),
        KV('Company Type', supplierTypes[c['supplier_type']] ?? '—'),
        KV('VAT Status', vatStatuses[c['vat_status']] ?? '—'),
        KV('VAT Number', '${c['vat_number'] ?? '—'}'),
        KV('CR Number', '${c['cr_number'] ?? '—'}'),
        KV('Verification', verificationStatuses[c['verification_status']] ?? '—'),
        if (c['contact_person'] != null) KV('Contact person', '${c['contact_person']}'),
        if (c['mobile_number'] != null) KV('Mobile', '${c['mobile_number']}'),
        if (c['email'] != null) KV('Email', '${c['email']}'),
        if (c['full_address'] != null || c['city'] != null) KV('Address', [c['building_number'], c['street_name'], c['district'], c['city'], c['postal_code']].where((x) => x != null).join(', ')),
        KV('Status', c['is_active'] == false ? tr('Inactive') : tr('Active')),
        const SizedBox(height: 8),
        Text(tr('Documents'), style: const TextStyle(fontWeight: FontWeight.w700)),
        _CompanyDocs(companyId: '${c['id']}', canEdit: canEdit),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          if (canEdit)
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(s);
                if (await supplierForm(context, row: c, needsReason: needsReason)) reload();
              },
              icon: const Icon(Icons.edit, size: 16),
              label: Text(tr('Edit')),
            ),
          if (canStatus)
            OutlinedButton(
              onPressed: () async {
                String? reason;
                if (needsReason) {
                  reason = await promptText(s, 'Reason for this change');
                  if (reason == null || reason.trim().isEmpty) return;
                }
                try {
                  await db.from('purchaser_companies').update({'is_active': c['is_active'] == false, if (reason != null) 'review_reason': reason.trim()}).eq('id', c['id']);
                  toast(needsReason ? 'Sent for review' : 'Saved');
                  if (s.mounted) Navigator.pop(s);
                  reload();
                } catch (e) {
                  ptError(e);
                }
              },
              child: Text(tr(c['is_active'] == false ? 'Activate' : 'Deactivate')),
            ),
        ]),
      ]),
    );
  }
}

Future<bool> supplierForm(BuildContext context, {Map<String, dynamic>? row, required bool needsReason}) async {
  final e = row ?? {};
  const fields = [
    ['code', 'Short Name *'], ['legal_name', 'English Legal Name *'], ['arabic_name', 'Arabic Legal Name'], ['vat_number', 'VAT Number'], ['cr_number', 'CR Number'],
    ['country', 'Country'], ['building_number', 'Building Number'], ['street_name', 'Street Name'], ['district', 'District'], ['city', 'City'], ['postal_code', 'Postal Code'],
    ['additional_number', 'Additional Number'], ['full_address', 'Full Address'], ['contact_person', 'Contact Person'], ['mobile_number', 'Mobile Number'],
    ['whatsapp_number', 'WhatsApp Number'], ['email', 'Email Address'], ['website', 'Website'], ['verification_notes', 'Verification Notes'], ['description', 'Description'],
  ];
  final ctl = {for (final f in fields) f[0]: TextEditingController(text: e[f[0]] == null ? (f[0] == 'country' && row == null ? 'Saudi Arabia' : (f[0] == 'legal_name' && row != null ? '${e['name'] ?? ''}' : '')) : '${e[f[0]]}')};
  var type = '${e['supplier_type'] ?? 'saudi_company'}', vatStatus = '${e['vat_status'] ?? (row == null ? 'registered' : 'unknown')}', verif = '${e['verification_status'] ?? 'not_checked'}';
  var active = e['is_active'] != false;
  final reason = TextEditingController();
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      Future<void> save() async {
        String v(String k) => ctl[k]!.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        final isSaudi = type != 'foreign_supplier';
        final vat = ctl['vat_number']!.text.replaceAll(RegExp(r'\s'), '');
        final cr = ctl['cr_number']!.text.replaceAll(RegExp(r'\s'), '');
        String? err;
        if (v('code').isEmpty) {
          err = 'Short name is required.';
        } else if (v('legal_name').isEmpty) {
          err = 'English legal name is required.';
        } else if (vatStatus == 'registered' && vat.isEmpty) {
          err = 'VAT number is required for a VAT Registered company.';
        } else if (vat.isNotEmpty && isSaudi && !RegExp(r'^\d+$').hasMatch(vat)) {
          err = 'VAT number must contain digits only.';
        } else if (vat.isNotEmpty && isSaudi && vat.length != 15) {
          err = 'Saudi VAT numbers are 15 digits — this has ${vat.length}.';
        } else if (cr.isNotEmpty && !RegExp(r'^\d+$').hasMatch(cr)) {
          err = 'CR number must contain digits only.';
        } else if (v('email').isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v('email'))) {
          err = 'Enter a valid email address.';
        }
        if (err != null) return toast(err, error: true);
        if (row != null && needsReason && reason.text.trim().isEmpty) return toast('Please write the reason for this edit', error: true);
        String? t(String k) => v(k).isEmpty ? null : v(k);
        final data = <String, dynamic>{
          'name': v('legal_name'), 'legal_name': t('legal_name'), 'arabic_name': t('arabic_name'), 'code': t('code'), 'supplier_type': type, 'vat_status': vatStatus,
          'vat_number': vat.isEmpty ? null : vat, 'cr_number': cr.isEmpty ? null : cr, 'country': t('country'), 'building_number': t('building_number'), 'street_name': t('street_name'),
          'district': t('district'), 'city': t('city'), 'postal_code': t('postal_code'), 'additional_number': t('additional_number'), 'full_address': t('full_address'),
          'contact_person': t('contact_person'), 'mobile_number': t('mobile_number'), 'whatsapp_number': t('whatsapp_number'), 'email': t('email'), 'website': t('website'),
          'phone': t('mobile_number'), 'verification_status': verif, 'verification_notes': t('verification_notes'), 'description': t('description'),
        };
        if (verif == 'manually_verified' && e['verification_status'] != 'manually_verified') {
          data['verified_at'] = DateTime.now().toUtc().toIso8601String();
          data['verified_by'] = AppSession.instance.user!.id;
        }
        try {
          if (row == null) {
            await db.from('purchaser_companies').insert({...data, 'is_active': active});
          } else {
            await db.from('purchaser_companies').update(needsReason ? {...data, 'review_reason': reason.text.trim()} : data).eq('id', row['id']);
          }
          toast(row == null ? 'Company added' : (needsReason ? 'Sent for review' : 'Company updated'));
          if (ctx.mounted) Navigator.pop(ctx, true);
        } catch (err) {
          if ('$err'.contains('23505')) return toast('A company with this exact name or short name already exists.', error: true);
          ptError(err);
        }
      }

      return Scaffold(
        appBar: AppBar(title: Text(tr(row == null ? 'Add Company' : 'Edit Company'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          DropdownButtonFormField<String>(isExpanded: true, initialValue: type, decoration: InputDecoration(labelText: tr('Company Type')), items: [for (final x in supplierTypes.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))], onChanged: (v) => set(() => type = v ?? type)),
          DropdownButtonFormField<String>(isExpanded: true, initialValue: vatStatus, decoration: InputDecoration(labelText: tr('VAT Status')), items: [for (final x in vatStatuses.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))], onChanged: (v) => set(() => vatStatus = v ?? vatStatus)),
          for (final f in fields) TextField(key: Key('co-${f[0]}'), controller: ctl[f[0]], decoration: InputDecoration(labelText: tr(f[1]))),
          DropdownButtonFormField<String>(isExpanded: true, initialValue: verif, decoration: InputDecoration(labelText: tr('Verification')), items: [for (final x in verificationStatuses.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))], onChanged: (v) => set(() => verif = v ?? verif)),
          if (row == null) SwitchListTile(title: Text(tr('Active')), value: active, onChanged: (v) => set(() => active = v)),
          if (row != null && needsReason) TextField(controller: reason, decoration: InputDecoration(labelText: tr('Reason for this edit *'))),
          const SizedBox(height: 12),
          FilledButton(key: const Key('co-save'), onPressed: save, child: Text(tr('Save'))),
        ]),
      );
    }),
  ));
  return r == true;
}

// ---------------- Tax ledger ----------------
class TaxLedgerTab extends StatefulWidget {
  final List<Map<String, dynamic>> shops;
  const TaxLedgerTab({super.key, required this.shops});
  @override
  State<TaxLedgerTab> createState() => _TaxLedgerTabState();
}

class _TaxLedgerTabState extends State<TaxLedgerTab> {
  String period = 'month', company = '', shop = '', q = '';
  late String from = '${riyadhToday().substring(0, 8)}01', to = riyadhToday();
  bool grouped = false;

  (String, String) get _range {
    final t = riyadhToday();
    final d = DateTime.parse(t);
    switch (period) {
      case 'today':
        return (t, t);
      case 'yesterday':
        final y = ymd(d.subtract(const Duration(days: 1)));
        return (y, y);
      case 'last-month':
        final f = DateTime(d.year, d.month - 1, 1);
        return (ymd(f), ymd(DateTime(d.year, d.month, 0)));
      case 'custom':
        return (from, to);
    }
    return ('${t.substring(0, 8)}01', t);
  }

  @override
  Widget build(BuildContext context) {
    final (f, t) = _range;
    return AsyncBody<(List<Map<String, dynamic>>, Map<String, String>)>(
      key: ValueKey('$f$t'),
      load: () async {
        final out = <Map<String, dynamic>>[];
        for (var i = 0;; i += 1000) {
          final r = rows(await db.from('pt_entries').select('*, purchaser_companies(name, vat_number, legal_name, arabic_name, cr_number)').eq('entry_type', 'purchase').eq('status', 'verified').eq('is_deleted', false).gte('entry_date', f).lte('entry_date', t).order('entry_date').order('created_at').range(i, i + 999));
          out.addAll(r);
          if (r.length < 1000) break;
        }
        return (out, await profileNames());
      },
      builder: (context, d, reload) {
        final (data, names) = d;
        final s = q.toLowerCase();
        final list = data.where((r) => (company.isEmpty || r['company_id'] == company) && (shop.isEmpty || r['shop_id'] == shop) &&
            (s.isEmpty || '${(r['purchaser_companies'] as Map?)?['name'] ?? ''} ${r['supplier_vat_no'] ?? ''} ${r['invoice_no'] ?? ''} ${r['notes'] ?? ''}'.toLowerCase().contains(s))).toList();
        final net = list.fold<num>(0, (a, r) => a + toNum(r['net_halalas'])), vat = list.fold<num>(0, (a, r) => a + toNum(r['vat_halalas'])), gross = list.fold<num>(0, (a, r) => a + toNum(r['gross_halalas']));
        final cos = <String, String>{for (final r in data) '${r['company_id']}': '${(r['purchaser_companies'] as Map?)?['name'] ?? '—'}'};
        final groups = <String, List<Map<String, dynamic>>>{};
        for (final r in list) {
          groups.putIfAbsent('${r['company_id']}', () => []).add(r);
        }
        String shopName(dynamic id) => '${widget.shops.where((x) => x['id'] == id).firstOrNull?['name'] ?? '—'}';
        Widget line(Map<String, dynamic> r) => Card(
              child: ListTile(
                title: Text('${(r['purchaser_companies'] as Map?)?['name'] ?? '—'}'),
                subtitle: Text('${r['entry_date']} · VAT No. ${r['supplier_vat_no'] ?? '—'} · Inv ${r['invoice_no'] ?? '—'}\n${tr('Before tax')} ${fsar(r['net_halalas'])} · ${r['vat_treatment'] == 'standard' ? pctBp(r['vat_rate_bp']) : _treat[r['vat_treatment']]}'),
                isThreeLine: true,
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(fsar(r['gross_halalas']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('VAT ${fsar(r['vat_halalas'])}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                ]),
                onTap: () => showSheet(
                  context,
                  (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
                    Text(tr('Purchase Details'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    KV('Company', '${(r['purchaser_companies'] as Map?)?['name'] ?? '—'}'),
                    KV('Shop', shopName(r['shop_id'])),
                    KV('Business date', '${r['entry_date']}'),
                    KV('Purchaser', names['${r['created_by']}'] ?? '—'),
                    KV('Company VAT No.', '${r['supplier_vat_no'] ?? '—'}'),
                    KV('Tax invoice', '${r['invoice_no'] ?? '—'}'),
                    KV('Invoice date', '${r['invoice_date'] ?? '—'}'),
                    KV('Treatment', _treat[r['vat_treatment']] ?? ''),
                    KV('Calculation', r['amount_mode'] == 'inclusive' ? 'Inclusive' : 'Exclusive'),
                    KV('VAT rate', pctBp(r['vat_rate_bp'])),
                    KV('Before tax', fsar(r['net_halalas'])),
                    KV('VAT amount', fsar(r['vat_halalas'])),
                    KV('After tax', fsar(r['gross_halalas'])),
                    KV('Payment', '${r['payment_type'] ?? ''}'.toUpperCase()),
                    KV('Recoverable', r['recoverable'] == true ? 'Yes' : 'No'),
                    KV('Recorded', fmtDateTime(r['created_at'])),
                    if (r['notes'] != null) Text('${r['notes']}'),
                  ]),
                ),
              ),
            );
        return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
          Row(children: [
            Expanded(child: StatTile('Total Before Tax', net / 100)),
            Expanded(child: StatTile('Total Input VAT', vat / 100)),
            Expanded(child: StatTile('Total After Tax', gross / 100)),
          ]),
          Wrap(spacing: 6, children: [
            for (final p in const [['today', 'Today'], ['yesterday', 'Yesterday'], ['month', 'This month'], ['last-month', 'Last month'], ['custom', 'Custom']])
              ChoiceChip(
                label: Text(tr(p[1])),
                selected: period == p[0],
                onSelected: (_) async {
                  if (p[0] == 'custom') {
                    final r = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: DateTimeRange(start: DateTime.parse(from), end: DateTime.parse(to)));
                    if (r == null) return;
                    from = ymd(r.start);
                    to = ymd(r.end);
                  }
                  setState(() => period = p[0]);
                },
              ),
          ]),
          if (period == 'custom') Text('$from → $to', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          Row(children: [
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: company,
                items: [DropdownMenuItem(value: '', child: Text(tr('All Companies'))), for (final c in cos.entries) DropdownMenuItem(value: c.key, child: Text(c.value, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => company = v ?? ''),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: shop,
                items: [DropdownMenuItem(value: '', child: Text(tr('All Shops'))), for (final x in widget.shops) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}', overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => shop = v ?? ''),
              ),
            ),
          ]),
          Row(children: [
            Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search company, VAT no., invoice')), onChanged: (v) => setState(() => q = v.trim()))),
            FilterChip(label: Text(tr('By company')), selected: grouped, onSelected: (v) => setState(() => grouped = v)),
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: list.isEmpty
                  ? null
                  : () => showSheet(context, (c) => Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(
                          leading: const Icon(Icons.picture_as_pdf_outlined),
                          title: Text(tr('Tax Ledger PDF')),
                          onTap: () {
                            Navigator.pop(c);
                            sharePdf('tax-ledger-$f-$t.pdf', [
                              pdfHeader('Purchase Tax Ledger', subtitle: '$f → $t'),
                              pdfTable(['Date', 'Company', 'VAT No.', 'Invoice', 'Shop', 'Before tax', 'VAT', 'After tax'], [
                                for (final r in list)
                                  ['${r['entry_date']}', '${(r['purchaser_companies'] as Map?)?['name'] ?? '—'}', '${r['supplier_vat_no'] ?? '—'}', '${r['invoice_no'] ?? '—'}', shopName(r['shop_id']), xMoney(toNum(r['net_halalas']) / 100), xMoney(toNum(r['vat_halalas']) / 100), xMoney(toNum(r['gross_halalas']) / 100)],
                              ], right: {5, 6, 7}, widths: {0: 1.2, 1: 2.2, 2: 1.6, 3: 1.1, 4: 1.3, 5: 1.1, 6: 1, 7: 1.1}, size: 7.5),
                              pdfSummary([['Invoices', '${list.length}'], ['Total Before Tax', fsar(net)], ['Total Input VAT', fsar(vat)], ['Total After Tax', fsar(gross)]]),
                            ], landscape: true, text: 'Purchase Tax Ledger').catchError((e) => toastError(e));
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.table_chart_outlined),
                          title: Text(tr('Excel')),
                          onTap: () {
                            Navigator.pop(c);
                            shareExcel('tax-ledger-$f-$t.xlsx', {
                              'Tax Ledger': [
                                ['Date', 'Company', 'VAT No.', 'Invoice', 'Invoice date', 'Shop', 'Treatment', 'Before tax', 'VAT', 'After tax', 'Payment'],
                                for (final r in list)
                                  [r['entry_date'], (r['purchaser_companies'] as Map?)?['name'], r['supplier_vat_no'], r['invoice_no'], r['invoice_date'], shopName(r['shop_id']), r['vat_treatment'], toNum(r['net_halalas']) / 100, toNum(r['vat_halalas']) / 100, toNum(r['gross_halalas']) / 100, r['payment_type']],
                              ],
                            }).catchError((e) => toastError(e));
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.text_snippet_outlined),
                          title: Text(tr('Share as text')),
                          onTap: () {
                            Navigator.pop(c);
                            final b = StringBuffer('*Purchase Tax Ledger* $f → $t\nBefore tax: ${fsar(net)}\nInput VAT: ${fsar(vat)}\nAfter tax: ${fsar(gross)}\n\n');
                            for (final r in list) {
                              b.writeln('${r['entry_date']} · ${(r['purchaser_companies'] as Map?)?['name'] ?? '—'} · Inv ${r['invoice_no'] ?? '—'} · VAT ${fsar(r['vat_halalas'])} · ${fsar(r['gross_halalas'])}');
                            }
                            Share.share(b.toString());
                          },
                        ),
                      ])),
            ),
          ]),
          if (list.isEmpty) EmptyState('No verified purchases for these filters.'),
          if (grouped)
            for (final g in groups.values) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 2),
                child: Text('${(g.first['purchaser_companies'] as Map?)?['name'] ?? '—'} · ${g.length} · VAT ${fsar(g.fold<num>(0, (a, r) => a + toNum(r['vat_halalas'])))} · ${fsar(g.fold<num>(0, (a, r) => a + toNum(r['gross_halalas'])))}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              ),
              for (final r in g) line(r),
            ]
          else
            for (final r in list) line(r),
        ]);
      },
    );
  }
}


// SupplierDocuments in components/purchase-tax/supplier-form.tsx (bucket pt-company-documents).
const _ptDocTypes = {'vat_certificate': 'VAT Registration Certificate', 'cr_certificate': 'Commercial Registration Certificate', 'supporting': 'Supporting Document'};

class _CompanyDocs extends StatefulWidget {
  final String companyId;
  final bool canEdit;
  const _CompanyDocs({required this.companyId, required this.canEdit});
  @override
  State<_CompanyDocs> createState() => _CompanyDocsState();
}

class _CompanyDocsState extends State<_CompanyDocs> {
  static const bucket = 'pt-company-documents';
  List<Map<String, dynamic>>? docs;
  String docType = 'vat_certificate';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = rows(await db.from('pt_company_documents').select().eq('company_id', widget.companyId).order('created_at', ascending: false));
      safeSet(() => docs = r);
    } catch (e) {
      safeSet(() => docs = []);
    }
  }

  Future<void> _upload({Map<String, dynamic>? replace}) async {
    final f = await pickAttachment(context);
    if (f == null) return;
    if (f.bytes.length > 10 * 1024 * 1024) return toast('File is larger than 10 MB.', error: true);
    setState(() => busy = true);
    try {
      final path = '${widget.companyId}/${replace?['doc_type'] ?? docType}/${DateTime.now().microsecondsSinceEpoch}-${f.name.replaceAll(RegExp(r'[^\w.()-]'), '_')}';
      await db.storage.from(bucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
      final meta = {'file_path': path, 'file_name': f.name, 'file_size': f.bytes.length, 'mime_type': f.contentType};
      if (replace != null) {
        await db.from('pt_company_documents').update(meta).eq('id', replace['id']);
        try {
          await db.storage.from(bucket).remove(['${replace['file_path']}']);
        } catch (_) {}
        toast('Document replaced');
      } else {
        await db.from('pt_company_documents').insert({'company_id': widget.companyId, 'doc_type': docType, ...meta});
        toast('Document uploaded');
      }
      await _load();
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _open(Map d) async {
    try {
      final u = await db.storage.from(bucket).createSignedUrl('${d['file_path']}', 600);
      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
    } catch (e) {
      toast('Could not open the document.', error: true);
    }
  }

  Future<void> _remove(Map d) async {
    if (!await confirm(context, 'Remove document?', message: '"${d['file_name']}" will be permanently removed from this company.', ok: 'Remove', danger: true)) return;
    try {
      await db.from('pt_company_documents').delete().eq('id', d['id']);
      try {
        await db.storage.from(bucket).remove(['${d['file_path']}']);
      } catch (_) {}
      toast('Document removed');
      await _load();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (docs == null) return const SizedBox(height: 40, child: Loading());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.canEdit)
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: docType,
              items: [for (final e in _ptDocTypes.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value), overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => docType = v ?? docType),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(onPressed: busy ? null : _upload, icon: const Icon(Icons.upload, size: 16), label: Text(tr('Upload'))),
        ]),
      if (docs!.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(tr('No documents attached yet.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
      for (final d in docs!)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon('${d['mime_type'] ?? ''}'.startsWith('image/') ? Icons.image_outlined : Icons.description_outlined),
          title: Text('${d['file_name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${tr(_ptDocTypes[d['doc_type']] ?? '')} · ${fmtDate(d['created_at'])}'),
          onTap: () => _open(d),
          trailing: widget.canEdit
              ? Wrap(children: [
                  IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.upload, size: 18), onPressed: busy ? null : () => _upload(replace: d)),
                  IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger), onPressed: () => _remove(d)),
                ])
              : null,
        ),
    ]);
  }
}
