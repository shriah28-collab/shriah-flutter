// Port of src/components/manual-payslips.tsx — slips typed by hand, kept on the device, saved lists in manual_payslip_batches.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/share_card.dart';
import '../ui/widgets.dart';
import 'payslip_pdf.dart';
import '../core/log.dart';
import '../core/num_input.dart';
import '../ui/unsaved.dart';

const _key = 'manual-payslips-v1';
const _fields = ['id', 'name', 'shopId', 'iqama', 'salary', 'ot', 'bonus', 'thisDue', 'prev', 'advance', 'phone'];

String _uid() => '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
Map<String, String> _blank() => {for (final f in _fields) f: '', 'id': _uid()};
double _n(String? v) => parseNum(v ?? '') ?? 0;
double _r2(num v) => (v * 100).round() / 100;
String _m(num v) => num2(v);

class ManualPayslipsScreen extends StatefulWidget {
  final List<Map<String, dynamic>> shops;
  final String month;
  const ManualPayslipsScreen({super.key, required this.shops, required this.month});
  @override
  State<ManualPayslipsScreen> createState() => _ManualPayslipsScreenState();
}

class _ManualPayslipsScreenState extends State<ManualPayslipsScreen> {
  List<Map<String, String>> list = [_blank()];
  String? batchId;
  List<Map<String, dynamic>> saved = [];
  String view = 'slips', q = '', pass = '';
  bool saving = false;
  final _title = TextEditingController();

  @override
  void initState() {
    super.initState();
    _restore();
    _loadSaved();
  }

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    try {
      final s = jsonDecode(p.getString(_key) ?? '[]') as List;
      if (s.isNotEmpty)
        list = [
          for (final r in s) {..._blank(), ...(r as Map).map((k, v) => MapEntry('$k', '${v ?? ''}'))}
        ];
    } catch (e, st) {
      logError('manual_payslips_screen:53', e, st);
    }
    batchId = p.getString('$_key-batch');
    safeSet(() {});
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(list));
    if (batchId == null) {
      await p.remove('$_key-batch');
    } else {
      await p.setString('$_key-batch', batchId!);
    }
  }

  void _set(VoidCallback f) {
    setState(f);
    _persist();
  }

  Future<void> _loadSaved() async {
    try {
      saved = rows(await db.from('manual_payslip_batches').select('id,month,title,rows,updated_at').order('updated_at', ascending: false).limit(60));
      safeSet(() {});
    } catch (e) {
      toastError(e);
    }
  }

  List<Map<String, String>> get filled => list.where((r) => r['name']!.trim().isNotEmpty || _n(r['salary']) != 0).toList();
  double net(Map<String, String> r) => _r2(_n(r['salary']) + _n(r['ot']) + _n(r['bonus']) - _n(r['advance']));
  double stillOf(Map<String, String> r) => max(0, _r2(_n(r['thisDue']) + _n(r['prev']) - _n(r['advance'])));
  String shopName(Map<String, String> r) => '${widget.shops.where((s) => s['id'] == r['shopId']).firstOrNull?['name'] ?? ''}';
  Map<String, dynamic>? get current => saved.where((b) => b['id'] == batchId).firstOrNull;

  Map<String, dynamic> _toSlip(Map<String, String> r) => {
        'id': r['id'],
        'employee_name': r['name']!.trim().isEmpty ? '-' : r['name']!.trim(),
        'iqama': r['iqama']!.trim().isEmpty ? null : r['iqama']!.trim(),
        'shop_id': r['shopId']!.isEmpty ? null : r['shopId'],
        'shop_name': shopName(r).isEmpty ? null : shopName(r),
        'month': widget.month,
        'basic': _n(r['salary']),
        'absent_days': 0,
        'absence_deduction': 0,
        'overtime_hours': 0,
        'overtime_amount': _n(r['ot']),
        'bonus': _n(r['bonus']),
        'advance_deduction': _n(r['advance']),
        'penalty': 0,
        'net': net(r),
        'status': 'pending',
        'pay_method': 'cash',
        'layout': 'manual',
        'this_due': _n(r['thisDue']),
        'old_due': _n(r['prev']),
      };

  List<Map<String, dynamic>> _summary(List<Map<String, String>> l) => [
        for (final r in l)
          {
            'name': r['name']!.trim(),
            'shop': shopName(r),
            'iqama': r['iqama']!.trim(),
            'salary': _n(r['salary']),
            'ot': _n(r['ot']),
            'bonus': _n(r['bonus']),
            'thisDue': _n(r['thisDue']),
            'oldDue': _n(r['prev']),
            'deducted': _n(r['advance'])
          },
      ];

  Future<void> _print(List<Map<String, String>> l) async {
    if (l.isEmpty) return;
    toast('Making PDF…');
    try {
      await sharePayslips([for (final r in l) _toSlip(r)], widget.shops, 'manual-payslips-${widget.month.substring(0, 7)}.pdf');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _save({bool asNew = false}) async {
    if (filled.isEmpty) return toast('Nothing to save', error: true);
    setState(() => saving = true);
    try {
      final name = _title.text.trim().isNotEmpty ? _title.text.trim() : (current?['title'] ?? '${slipMonthLabel(widget.month)} · ${filled.length} slips');
      final payload = {'month': widget.month.substring(0, 7), 'title': name, 'rows': list, 'updated_at': DateTime.now().toUtc().toIso8601String()};
      if (batchId != null && !asNew) {
        await mustChange(db.from('manual_payslip_batches').update(payload).eq('id', batchId!));
      } else {
        final r = await db.from('manual_payslip_batches').insert(payload).select('id').single();
        batchId = '${r['id']}';
      }
      _title.clear();
      await _persist();
      await _loadSaved();
      toast('Saved');
      if (mounted) UnsavedGuard.saved(context);
    } catch (e) {
      toastError(e);
    }
    safeSet(() => saving = false);
  }

  List<Map<String, String>> _rowsOf(Map b) => [
        for (final r in (b['rows'] as List? ?? [])) {..._blank(), ...(r as Map).map((k, v) => MapEntry('$k', '${v ?? ''}'))}
      ];

  void _open(Map<String, dynamic> b) {
    final rs = _rowsOf(b);
    _set(() {
      list = rs.isEmpty ? [_blank()] : rs;
      batchId = '${b['id']}';
      view = 'slips';
      pass = '';
    });
    toast('Opened');
  }

  void _nextMonth(Map<String, dynamic> b) {
    final rs = [
      for (final r in _rowsOf(b).where((r) => r['name']!.trim().isNotEmpty))
        {..._blank(), 'name': r['name']!, 'shopId': r['shopId']!, 'iqama': r['iqama']!, 'phone': r['phone']!, 'prev': stillOf(r) == 0 ? '' : '${stillOf(r)}'},
    ];
    if (rs.isEmpty) return toast('No employees in that list', error: true);
    _set(() {
      list = rs;
      batchId = null;
      view = 'slips';
      pass = '';
      _title.text = '${slipMonthLabel(widget.month)} Manual Payslips';
    });
    toast('${rs.length} slips ready — fill the amounts, then Save list');
  }

  Future<void> _remove(String id) async {
    if (!await confirm(context, 'Delete this saved list?', danger: true, ok: 'Delete')) return;
    try {
      await mustChange(db.from('manual_payslip_batches').delete().eq('id', id));
      if (id == batchId) batchId = null;
      await _loadSaved();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = filled;
    final ql = q.toLowerCase();
    final shown =
        list.where((r) => ql.isEmpty || r['name']!.toLowerCase().contains(ql) || shopName(r).toLowerCase().contains(ql) || r['iqama']!.contains(ql)).toList();
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Manual pay slips')),
          Text('${slipMonthLabel(widget.month)} · ${current != null ? '${tr('list')}: ${current!['title']} · ${tr('saved')} ✓' : tr('not saved yet')}',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'new')
                _set(() {
                  list = [_blank()];
                  batchId = null;
                  _title.clear();
                });
              if (v == 'clear' && await confirm(context, 'Clear all manual slips?', danger: true))
                _set(() {
                  list = [_blank()];
                  batchId = null;
                });
            },
            itemBuilder: (_) => [menuItem('new', Lucide.plus, 'New empty list'), menuItem('clear', Lucide.trash2, 'Clear all', danger: true)],
          ),
        ],
      ),
      bottomNavigationBar: view == 'slips'
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Expanded(
                      flex: 13,
                      child: FilledButton.icon(
                          onPressed: f.isEmpty ? null : () => _print(f),
                          icon: const Icon(Lucide.printer, size: 18),
                          label: Text('${tr('Print all')} (${f.length})'))),
                  const SizedBox(width: 6),
                  Expanded(
                      flex: 10,
                      child: OutlinedButton(
                          onPressed: f.isEmpty ? null : () => shareManualSummaryPdf(_summary(f), widget.month).catchError((e) => toastError(e)),
                          child: const Text('PDF'))),
                  const SizedBox(width: 6),
                  Expanded(
                      flex: 10,
                      child: OutlinedButton(
                          onPressed: f.isEmpty ? null : () => shareManualSummaryXlsx(_summary(f), widget.month).catchError((e) => toastError(e)),
                          child: Text(tr('Excel')))),
                ]),
              ),
            )
          : null,
      body: ListView(padding: const EdgeInsets.all(12), children: [
        SegmentTabs(
          items: [
            ['slips', '${tr('Slips')} (${f.length})'],
            ['saved', '${tr('Saved lists')}${saved.isNotEmpty ? ' (${saved.length})' : ''}']
          ],
          value: view,
          onChanged: (s) => setState(() => view = s),
        ),
        const SizedBox(height: 10),
        if (view == 'saved')
          ..._savedView()
        else ...[
          Row(children: [
            OutlinedButton.icon(
                onPressed: () {
                  final b = _blank();
                  _set(() => list.add(b));
                  _edit(b);
                },
                icon: const Icon(Lucide.plus),
                label: Text(tr('Add'))),
            const SizedBox(width: 8),
            OutlinedButton.icon(onPressed: saving ? null : _save, icon: const Icon(Lucide.save), label: Text(tr(current != null ? 'Save changes' : 'Save'))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            for (final (i, x) in [
              ('Employees', '${f.length}', null),
              ('Cash in envelopes', _m(f.fold<double>(0, (a, r) => a + net(r))), null),
              ('Still due', _m(f.fold<double>(0, (a, r) => a + stillOf(r))), AppColors.danger),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Panel(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SmallCaps(x.$1),
                    const SizedBox(height: 2),
                    Text(x.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: x.$3)),
                  ]),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          TextField(
              decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search name, shop, iqama…')),
              onChanged: (v) => setState(() => q = v.trim())),
          const SizedBox(height: 6),
          if (shown.isEmpty) EmptyState('No match'),
          for (final r in shown) _card(r),
        ],
      ]),
    );
  }

  List<Widget> _savedView() {
    if (pass.trim().toLowerCase() != 'open') {
      return [
        Panel(
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${tr('To open type')} "Open"', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextField(
                  key: const Key('mp-pass'),
                  decoration: const InputDecoration(hintText: 'Open'),
                  autocorrect: false,
                  onChanged: (v) => setState(() => pass = v)),
              const SizedBox(height: 4),
              Text(tr('Saved lists are closed. Type the word above to see them.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ),
      ];
    }
    return [
      Row(children: [
        Expanded(child: Text(tr('Saved lists'), style: const TextStyle(fontWeight: FontWeight.w700))),
        OutlinedButton.icon(
            onPressed: () => setState(() {
                  pass = '';
                  view = 'slips';
                }),
            icon: const Icon(Lucide.check, size: 16),
            label: Text(tr('Close'))),
      ]),
      Panel(
        child: Padding(
          padding: EdgeInsets.zero,
          child: Column(children: [
            TextField(
                controller: _title,
                decoration: InputDecoration(hintText: tr(current != null ? 'Rename current list (optional)' : 'Name for the list you save (optional)'))),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: FilledButton(onPressed: saving ? null : _save, child: Text(tr(current != null ? 'Save changes' : 'Save list')))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(onPressed: saving || current == null ? null : () => _save(asNew: true), child: Text(tr('Save as new')))),
            ]),
          ]),
        ),
      ),
      for (final b in saved)
        Panel(
          color: b['id'] == batchId ? AppColors.primary.withValues(alpha: .06) : null,
          borderColor: b['id'] == batchId ? AppColors.primary : null,
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${(b['title'] ?? '').toString().isEmpty ? b['month'] : b['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${_rowsOf(b).where((r) => r['name']!.trim().isNotEmpty).length} ${tr('slips')} · ${b['month']}',
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                    child: FilledButton.icon(onPressed: () => _nextMonth(b), icon: const Icon(Lucide.calendarDays, size: 16), label: Text(tr('Next month')))),
                const SizedBox(width: 6),
                Expanded(child: OutlinedButton(onPressed: () => _open(b), child: Text(tr('Open')))),
                IconButton(tooltip: tr('Delete'), color: AppColors.danger, icon: const Icon(Lucide.trash2), onPressed: () => _remove('${b['id']}')),
              ]),
            ]),
          ),
        ),
      if (saved.isEmpty) EmptyState('No saved lists yet'),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
        child: Text(
            "📅 ${tr('Next month')}: ${tr("same employees (name, shop, iqama, phone), amounts empty, last month's Still due becomes this month's Old due.")}",
            style: const TextStyle(fontSize: 12)),
      ),
    ];
  }

  Widget _card(Map<String, String> r) {
    final has = _n(r['salary']) != 0 || _n(r['ot']) != 0 || _n(r['bonus']) != 0;
    final still = stillOf(r);
    final nm = r['name']!.trim();
    final ini = nm.isEmpty ? '?' : nm.split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    final sub = [shopName(r), r['iqama']!].where((x) => x.isNotEmpty).join(' · ');
    Widget act(String tip, IconData icon, VoidCallback onTap, [Color? c]) => Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Tooltip(
            message: tr(tip),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
                  child: Icon(icon, size: 16, color: c ?? AppColors.foreground)),
            ),
          ),
        );
    return Panel(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      onTap: () => _edit(r),
      child: Column(children: [
        Row(children: [
          Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.primary.withValues(alpha: .15)),
              child: Text(ini, style: TextStyle(fontSize: 13, color: AppColors.primary, fontWeight: FontWeight.w700))),
          const SizedBox(width: 11),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(nm.isEmpty ? tr('New employee') : nm,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(sub.isEmpty ? tr('tap to fill details') : sub,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          has
              ? Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_m(net(r)), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  Text(still > 0 ? '${tr('due')} ${_m(still)}' : tr('no due'),
                      style: TextStyle(fontSize: 12, color: still > 0 ? AppColors.danger : AppColors.success)),
                ])
              : Text(_n(r['prev']) != 0 ? '${tr('old due')} ${_m(_n(r['prev']))}' : tr('amounts empty'),
                  style: const TextStyle(fontSize: 12, color: AppColors.warning)),
        ]),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          act('Print this slip', Lucide.printer, () => _print([r])),
          act('Send on WhatsApp', Lucide.messageCircle, () => _sendPicture(r), AppColors.success),
          act('Duplicate', Lucide.copy, () => _set(() => list.insert(list.indexOf(r) + 1, {...r, 'id': _uid()}))),
          act('Remove', Lucide.trash2, () async {
            if (!await confirm(context, '${tr('Remove')} ${nm.isEmpty ? tr('this slip') : nm}?', danger: true)) return;
            _set(() => list.length > 1 ? list.remove(r) : list = [_blank()]);
          }, AppColors.danger),
        ]),
      ]),
    );
  }

  /// The slip as a picture; the phone's share sheet then opens WhatsApp.
  void _sendPicture(Map<String, String> r) => shareCardImage(
        context,
        ShareCardData(
          subtitle: r['name']!.trim().isEmpty ? tr('New employee') : r['name']!.trim(),
          subtitleSecondary: shopName(r).isEmpty ? null : shopName(r),
          amount: 'SAR ${_m(net(r))}',
          amountLabel: 'Cash in envelope',
          date: slipMonthLabel(widget.month),
          badge: 'Pay slip',
          rows: [
            if (r['iqama']!.isNotEmpty) ShareRow('Iqama no.', r['iqama']!),
            ShareRow('Salary (Basic)', _m(_n(r['salary']))),
            if (_n(r['ot']) != 0) ShareRow('Overtime', _m(_n(r['ot']))),
            if (_n(r['bonus']) != 0) ShareRow('Bonus', _m(_n(r['bonus']))),
            ShareRow('Total due', _m(_n(r['thisDue']) + _n(r['prev']))),
            if (_n(r['advance']) != 0) ShareRow('Deducted', _m(_n(r['advance']))),
            ShareRow('Still due', _m(stillOf(r))),
          ],
          footerNote: 'Pay Slip By ShRiAh Group',
          caption: 'Pay slip · ${slipMonthLabel(widget.month)}',
        ),
      );

  Future<void> _edit(Map<String, String> r) async {
    await pushSheet(
        context, (_) => _SlipEditor(row: r, shops: widget.shops, onChanged: () => _set(() {}), onPrint: () => _print([r]), onSend: () => _sendPicture(r)));
    safeSet(() {});
  }
}

class _SlipEditor extends StatefulWidget {
  final Map<String, String> row;
  final List<Map<String, dynamic>> shops;
  final VoidCallback onChanged, onPrint, onSend;
  const _SlipEditor({required this.row, required this.shops, required this.onChanged, required this.onPrint, required this.onSend});
  @override
  State<_SlipEditor> createState() => _SlipEditorState();
}

class _SlipEditorState extends State<_SlipEditor> {
  Map<String, String> get r => widget.row;

  Widget _field(String label, String key, {TextInputType? kb, String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Labeled(tr(label),
            child: TextFormField(
              key: Key('mp-$key'),
              initialValue: r[key],
              keyboardType: kb,
              decoration: InputDecoration(hintText: hint),
              onChanged: (v) {
                setState(() => r[key] = v);
                widget.onChanged();
              },
            )),
      );

  Widget _two(Widget a, Widget b) =>
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);

  @override
  Widget build(BuildContext context) {
    const dec = TextInputType.numberWithOptions(decimal: true);
    final totalDue = _n(r['thisDue']) + _n(r['prev']);
    final still = max(0, _r2(totalDue - _n(r['advance'])));
    final net = _r2(_n(r['salary']) + _n(r['ot']) + _n(r['bonus']) - _n(r['advance']));
    return Scaffold(
      appBar: SheetBar(title: Text(r['name']!.trim().isEmpty ? tr('New employee') : r['name']!.trim())),
      bottomNavigationBar: FooterBar([
        FilledButton.icon(onPressed: widget.onPrint, icon: const Icon(Lucide.printer), label: Text(tr('Print'))),
        OutlinedButton.icon(
            onPressed: widget.onSend,
            icon: Icon(Lucide.messageCircle, size: 16, color: AppColors.success),
            label: const Text('WhatsApp', maxLines: 1, overflow: TextOverflow.ellipsis)),
        OutlinedButton.icon(onPressed: () => Navigator.pop(context), icon: const Icon(Lucide.check), label: Text(tr('Done'))),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 16), children: [
        BoxCard(title: 'Fixed (saved for every month)', children: [
          _field('Employee name', 'name'),
          const FormLabel('Shop'),
          SelectBox(
            value: r['shopId'],
            options: [('', '— none —'), for (final s in widget.shops) ('${s['id']}', '${s['name']}')],
            onChanged: (v) {
              setState(() => r['shopId'] = v);
              widget.onChanged();
            },
          ),
          const SizedBox(height: 10),
          _two(_field('Iqama no.', 'iqama', kb: TextInputType.number), _field('WhatsApp number', 'phone', kb: TextInputType.phone, hint: '05xxxxxxxx')),
        ]),
        BoxCard(children: [
          Align(alignment: Alignment.centerLeft, child: SmallCaps('This month — type only these', color: AppColors.primary)),
          const SizedBox(height: 8),
          _two(_field('Salary (Basic)', 'salary', kb: dec, hint: '0'), _field('Overtime', 'ot', kb: dec, hint: '0')),
          _two(_field('Bonus', 'bonus', kb: dec, hint: '0'), _field('This month due (এই মাসের বাকি)', 'thisDue', kb: dec, hint: '0')),
          _two(_field('Old due (আগের বাকি)', 'prev', kb: dec, hint: '0'), _field('Deduction from total due (কাটা)', 'advance', kb: dec, hint: '0')),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text('${tr('Total due')} ${_m(totalDue)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              Text('${tr('Still due')} ${_m(still)}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: still > 0 ? AppColors.danger : AppColors.success)),
            ]),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text(tr('Cash in envelope'), style: const TextStyle(fontSize: 14, color: Colors.white))),
              Text('SAR ${_m(net)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ]),
          ),
        ]),
      ]),
    );
  }
}
