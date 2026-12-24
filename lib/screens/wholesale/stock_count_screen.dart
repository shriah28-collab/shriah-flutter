// Port of src/routes/_app/stock-count.index.tsx + stock-count.$sessionId.tsx + lib/stock-count/api.ts
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart' show showActionError;
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/scanner.dart';
import '../../core/log.dart';
import '../../ui/widgets.dart';
import '../../core/num_input.dart';

const reasonOptions = ['Damage', 'Expired', 'Missing', 'Counting Error', 'Supplier Issue', 'Other'];

Future<Map<String, dynamic>> stockCountSummary(String id) async {
  final d = await db.rpc('stock_count_summary', params: {'_session_id': id});
  return Map<String, dynamic>.from((d is List ? (d.isEmpty ? {} : d.first) : d) as Map? ?? {});
}

Future<(Map<String, dynamic>, List<Map<String, dynamic>>)> _detailData(String id) async =>
    (await stockCountSummary(id), rows(await db.from('stock_count_adjustments').select().eq('session_id', id).order('created_at', ascending: false)));

const _g = AppColors.success, _r = AppColors.danger;

String _f(dynamic v) {
  final n = (toNum(v) * 100).round() / 100;
  return n % 1 == 0 ? NumberFormat('#,##0').format(n) : NumberFormat('#,##0.##').format(n);
}

Color? _tone(num v) => v == 0
    ? null
    : v > 0
        ? _g
        : _r;
String _signed(num v) => v == 0
    ? '⚪ 0'
    : v > 0
        ? '🟢 +${_f(v)}'
        : '🔴 ${_f(v)}';

/// How long a count took.
String _took(Map s) {
  final a = parseTs(s['created_at']), b = parseTs(s['approved_at']);
  if (a == null || b == null) return '—';
  final m = b.difference(a).inMinutes;
  return m < 1
      ? '< 1 min'
      : m < 60
          ? '${m}m'
          : '${m ~/ 60}h ${m % 60}m';
}

String _at(dynamic v, String f) {
  final d = parseTs(v);
  return d == null ? '—' : DateFormat(f).format(d);
}

/// Small bordered number box.
Widget _mini(String label, String value, {Color? color, bool center = true}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
          Text(tr(label).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color)),
        ]),
      ),
    );

Widget _minis(List<Widget> l) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(children: [
      for (final (i, w) in l.indexed) ...[if (i > 0) const SizedBox(width: 6), w]
    ]));

Widget _chip(String label, bool on, VoidCallback f) => GestureDetector(
      onTap: f,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsetsDirectional.only(end: 5),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(color: on ? const Color(0x2610B981) : AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(99)),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: on ? _g : AppColors.muted)),
      ),
    );

class StockCountScreen extends StatefulWidget {
  const StockCountScreen({super.key});
  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  bool busy = false;

  Future<void> _run(Future<void> Function() job) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => busy = false);
    _k.currentState?.reload();
  }

  Future<void> _start() => _run(() async {
        final all = rows(await db.from('stock_count_sessions').select('id'));
        final s = await db
            .from('stock_count_sessions')
            .insert({
              'name': 'Stock Count #${all.length + 1}',
              'count_date': riyadhToday(),
              'shop_id': null,
              'blind_count': false,
              'scan_mode': 'manual',
              'status': 'draft',
              'created_by': AppSession.instance.user!.id,
            })
            .select()
            .single();
        await db.rpc('start_stock_count_session', params: {'_session_id': s['id']});
        toast('${s['name']} started');
        if (mounted) await _open(s);
      });

  Future<void> _open(Map s) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => StockCountSession(sessionId: '${s['id']}')));
    _k.currentState?.reload();
  }

  Future<void> _end(Map s) async {
    if (!await confirm(context, 'End this Stock Count?',
        message:
            'Are you sure you want to finish this Stock Count? System stock will be replaced by the counted quantities and the comparison report will be generated. This cannot be undone.',
        ok: 'End Stock Count',
        danger: true)) return;
    await _run(() async {
      final r = await db.rpc('end_stock_count_session', params: {'_session_id': s['id']});
      toast('Stock count ended. ${(r as Map?)?['adjustments'] ?? 0} adjustments applied.');
      if (mounted) unawaited(_details(s));
    });
  }

  Future<void> _discard(Map s) async {
    if (!await confirm(context, 'Discard Stock Count Session?',
        message: 'This removes the current Stock Count session and all counted progress. No stock adjustments will be applied.',
        ok: 'Discard Session',
        danger: true)) return;
    await _run(() async {
      await mustChange(db.from('stock_count_sessions').update({'is_deleted': true}).eq('id', s['id']));
      toast('Stock count session discarded');
    });
  }

  Future<void> _details(Map s) async {
    await pushSheet<void>(context, (_) => _SessionDetails('${s['id']}'));
    _k.currentState?.reload();
  }

  Widget _active(Map s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Active session').toUpperCase(),
                  style: const TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.success)),
              Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Text('${tr('Started')} ${_at(s['created_at'], 'dd MMM yyyy, hh:mm a')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          TonePill(tr('${s['status']}'.replaceAll('_', ' ')), _g, filled: true),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
                  key: const Key('sc-continue'),
                  onPressed: busy ? null : () => _open(s),
                  icon: const Icon(Lucide.circlePlay, size: 16),
                  label: FitText(tr('Continue counting')))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(style: solidButton(AppColors.danger), onPressed: busy ? null : () => _end(s), child: FitText(tr('End Stock Count')))),
        ]),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.muted),
            onPressed: busy ? null : () => _discard(s),
            icon: const Icon(Lucide.trash2, size: 16),
            label: Text(tr('Discard Session'))),
      ]);

  Widget _none() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('No active stock count. Start a new session to snapshot current wholesale stock.'),
            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('sc-start'),
          style: solidButton(AppColors.success).copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(54))),
          onPressed: busy ? null : _start,
          icon: const Icon(Lucide.circlePlay, size: 20),
          label: Text(tr('Start Stock Count'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ]);

  Widget _history(Map s) {
    final v = toNum(s['diff_value']);
    final muted = TextStyle(fontSize: 12, color: AppColors.muted);
    return Panel(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(12),
      onTap: () => _details(s),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text(_at(s['created_at'], 'dd MMM yyyy'), style: muted),
            Text(
                '${tr('Start')} ${_at(s['created_at'], 'hh:mm a')}${s['approved_at'] == null ? '' : '  ${tr('End')} ${_at(s['approved_at'], 'hh:mm a')} · ${_took(s)}'}',
                style: muted),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(tr('Diff').toUpperCase(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          Text(
              '${v > 0 ? '🟢 +' : v < 0 ? '🔴 ' : '⚪ '}${sar(v.abs())}',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tone(v) ?? AppColors.muted)),
        ]),
        Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        key: _k,
        load: () async => rows(await db.from('stock_count_sessions').select().eq('is_deleted', false).order('created_at', ascending: false).limit(200)),
        builder: (context, list, reload) {
          final active = list.where((s) => s['status'] == 'draft' || s['status'] == 'in_progress').firstOrNull;
          final history = list.where((s) => s['status'] == 'approved' || s['status'] == 'completed').toList();
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
            Row(children: [
              const Icon(Lucide.package, size: 19, color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(
                  child:
                      Text(tr('Wholesale Stock Count'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 18, fontWeight: FontWeight.w700)))
            ]),
            Text('${tr('Snapshot')} → ${tr('count')} → ${tr('compare')} → ${tr('save history')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Panel(padding: const EdgeInsets.all(16), child: active == null ? _none() : _active(active)),
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
              child: Row(children: [
                Icon(Lucide.history, size: 16, color: AppColors.muted),
                const SizedBox(width: 6),
                Expanded(child: Text(tr('Stock Count History'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                Text('${history.length} ${tr('sessions')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            if (history.isEmpty)
              Panel(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('No completed stock counts yet.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
            for (final s in history) _history(s),
          ]);
        },
      );
}

/// Report of a finished count.
class _SessionDetails extends StatefulWidget {
  final String id;
  const _SessionDetails(this.id);
  @override
  State<_SessionDetails> createState() => _SessionDetailsState();
}

class _SessionDetailsState extends State<_SessionDetails> {
  final _k = GlobalKey<AsyncBodyState>();
  String filter = 'changed', name = '';
  bool busy = false;

  Future<(Map<String, dynamic>, Map<String, dynamic>, List<Map<String, dynamic>>)> _load() async {
    final s = await db.from('stock_count_sessions').select().eq('id', widget.id).single();
    final (sum, adj) = await _detailData(widget.id);
    safeSet(() => name = '${s['name']}');
    return (s, sum, adj);
  }

  Future<void> _apply() async {
    if (!await confirm(context, 'Apply Stock Count?',
        message:
            'This will update the current Wholesale stock using the counted quantities from this completed Stock Count session. History will remain unchanged. This can only be done once.',
        ok: 'Apply Stock',
        tone: ConfirmTone.warning)) return;
    safeSet(() => busy = true);
    try {
      final r = await db.rpc('reapply_stock_count', params: {'_session_id': widget.id});
      toast('Stock applied to ${(r as Map?)?['applied'] ?? 0} products');
      _k.currentState?.reload();
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => busy = false);
  }

  String _text(Map s, Map sum, List<Map> adj) => [
        '${s['name']}',
        'Start: ${_at(s['created_at'], 'dd MMM yyyy, hh:mm a')}',
        if (s['approved_at'] != null) 'End:   ${_at(s['approved_at'], 'dd MMM yyyy, hh:mm a')}',
        'Products: ${sum['counted']}/${sum['total']}',
        'Prev Qty: ${_f(sum['prev_total_qty'])}   Curr Qty: ${_f(sum['curr_total_qty'])}   Diff: ${_f(toNum(sum['curr_total_qty']) - toNum(sum['prev_total_qty']))}',
        'Prev Value: ${sar(sum['prev_total_value'])}   Curr Value: ${sar(sum['curr_total_value'])}   Diff: ${sar(toNum(sum['curr_total_value']) - toNum(sum['prev_total_value']))}',
        'Changed products: ${adj.length}',
        for (final a in adj.take(40))
          '- ${a['product_name']}: ${_f(a['system_qty'])} → ${_f(a['physical_qty'])} (${toNum(a['diff_qty']) > 0 ? '+' : ''}${_f(a['diff_qty'])}, ${sar(a['diff_value'])})',
        if (adj.length > 40) '…and ${adj.length - 40} more',
      ].join('\n');

  Future<void> _pdf(Map s, Map sum, List<Map> adj) => sharePdf(
          'stock-count-${s['count_date']}.pdf',
          [
            pdfHeader('Stock Count Report', subtitle: '${s['name']} · ${_at(s['created_at'], 'dd MMM yyyy, hh:mm a')} – ${_at(s['approved_at'], 'hh:mm a')}'),
            pdfSummary([
              ['Products', '${sum['counted']}/${sum['total']}'],
              ['Duration', _took(s)],
              ['Previous qty', num2(sum['prev_total_qty'])],
              ['Counted qty', num2(sum['curr_total_qty'])],
              ['Previous value', xMoney(sum['prev_total_value'])],
              ['Counted value', xMoney(sum['curr_total_value'])],
              ['Extra', '${sum['extra_products']} · ${xMoney(sum['extra_value'])}'],
              ['Missing', '${sum['missing_products']} · ${xMoney(sum['missing_value'])}'],
              ['Difference value', xMoney(sum['diff_value'])],
            ]),
            pw.SizedBox(height: 10),
            if (adj.isNotEmpty)
              pdfTable([
                'Product',
                'System qty',
                'Counted qty',
                'Difference',
                'Value'
              ], [
                for (final a in adj) ['${a['product_name']}', num2(a['system_qty']), num2(a['physical_qty']), num2(a['diff_qty']), xMoney(a['diff_value'])],
              ], right: {
                1,
                2,
                3,
                4
              }),
          ],
          text: 'Stock Count')
      .catchError((Object e) => toastError(e));

  Widget _diff(Map a) {
    final q = toNum(a['diff_qty']), c = q > 0 ? _g : _r;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${a['product_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            Text('${_f(a['system_qty'])} → ${_f(a['physical_qty'])}${a['reason'] == null ? '' : ' · ${tr('${a['reason']}')}'}',
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${q > 0 ? '🟢 +' : '🔴 '}${_f(q.abs())}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c)),
          Text('${q > 0 ? '+' : '−'}${sar(toNum(a['diff_value']).abs())}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(
            title: Row(children: [
          const Icon(Lucide.fileText, size: 16),
          const SizedBox(width: 8),
          Flexible(child: Text(name.isEmpty ? tr('Session') : name, maxLines: 1, overflow: TextOverflow.ellipsis))
        ])),
        body: AsyncBody<(Map<String, dynamic>, Map<String, dynamic>, List<Map<String, dynamic>>)>(
          key: _k,
          load: _load,
          builder: (context, d, reload) {
            final (s, sum, adj) = d;
            final less = adj.where((a) => toNum(a['diff_qty']) < 0).length, more = adj.where((a) => toNum(a['diff_qty']) > 0).length;
            final list = adj
                .where((a) => filter == 'missing'
                    ? toNum(a['diff_qty']) < 0
                    : filter == 'extra'
                        ? toNum(a['diff_qty']) > 0
                        : true)
                .toList();
            final dq = toNum(sum['curr_total_qty']) - toNum(sum['prev_total_qty']), dv = toNum(sum['curr_total_value']) - toNum(sum['prev_total_value']);
            Widget act(IconData i, String l, VoidCallback f) => OutlinedButton.icon(
                style:
                    OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14), shape: const StadiumBorder()),
                onPressed: f,
                icon: Icon(i, size: 14),
                label: Text(tr(l), style: const TextStyle(fontSize: 13)));
            return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
              _minis([
                _mini('Start', _at(s['created_at'], 'dd MMM, hh:mm a'), center: false),
                _mini('End', _at(s['approved_at'], 'dd MMM, hh:mm a'), center: false)
              ]),
              _minis([_mini('Duration', _took(s), center: false), _mini('Products', '${sum['counted']} / ${sum['total']}', center: false)]),
              const SizedBox(height: 16),
              const Align(alignment: AlignmentDirectional.centerStart, child: SmallCaps('Stock Summary')),
              _minis([
                _mini('Prev Qty', _f(sum['prev_total_qty'])),
                _mini('Curr Qty', _f(sum['curr_total_qty'])),
                _mini('Net Diff', _signed(dq), color: _tone(dq) ?? AppColors.muted)
              ]),
              _minis([
                _mini('Prev Value', sar(sum['prev_total_value'])),
                _mini('Curr Value', sar(sum['curr_total_value'])),
                _mini(
                    'Diff Value',
                    '${dv > 0 ? '+' : dv < 0 ? '−' : ''}${sar(dv.abs())}',
                    color: _tone(dv) ?? AppColors.muted)
              ]),
              const SizedBox(height: 14),
              Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [act(Lucide.fileText, 'Export PDF', () => _pdf(s, sum, adj)), act(Lucide.share2, 'Share', () => Share.share(_text(s, sum, adj)))]),
              if (s['status'] == 'approved')
                Container(
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: const Color(0x0DF59E0B), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x4DF59E0B))),
                  child: s['stock_applied'] == true
                      ? Row(children: [
                          const Icon(Lucide.circleCheck, size: 16, color: _g),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(tr('Stock Already Applied'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _g)),
                              if (s['stock_applied_at'] != null)
                                Text(_at(s['stock_applied_at'], 'dd MMM yyyy, hh:mm a'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            ]),
                          ),
                        ])
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(tr('Recovery: update the current Wholesale stock using the counted quantities from this session. History is not changed.'),
                              style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                              style: solidButton(AppColors.warning),
                              onPressed: busy ? null : _apply,
                              icon: const Icon(Lucide.circleCheck, size: 16),
                              label: Text(tr('Apply This Stock Count'))),
                        ]),
                ),
              const SizedBox(height: 18),
              Row(children: [
                const Expanded(child: SmallCaps('Product Differences')),
                Text('${list.length}', style: TextStyle(fontSize: 12, color: AppColors.muted))
              ]),
              const SizedBox(height: 8),
              Wrap(runSpacing: 5, children: [
                for (final (k, l) in [
                  ('changed', '${tr('Changed')} (${adj.length})'),
                  ('missing', '🔴 ${tr('Missing')} ($less)'),
                  ('extra', '🟢 ${tr('Extra')} ($more)')
                ])
                  _chip(l, filter == k, () => setState(() => filter = k)),
              ]),
              const SizedBox(height: 4),
              if (list.isEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                  child: Text(tr(adj.isEmpty ? 'No differences — stock matched the snapshot exactly.' : 'Nothing to show for this filter.'),
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)),
                ),
              for (final a in list) _diff(a),
            ]);
          },
        ),
      );
}

class StockCountSession extends StatefulWidget {
  final String sessionId;
  const StockCountSession({super.key, required this.sessionId});
  @override
  State<StockCountSession> createState() => _StockCountSessionState();
}

class _StockCountSessionState extends State<StockCountSession> {
  Map<String, dynamic>? session, summary;
  List<Map<String, dynamic>> items = [];
  int total = 0, offset = 0, _run = 0;
  String filter = 'all', search = '';
  String? message;
  bool loading = false, open = false, busy = false;
  Timer? _deb;
  final code = TextEditingController();
  final codeFocus = FocusNode();

  /// Counts typed but not saved yet (item id → timer and value).
  final _waiting = <String, (Timer, double?)>{};

  bool get readonly => session == null || session!['status'] == 'approved';
  bool get blind => session?['blind_count'] == true;
  bool get increment => session?['scan_mode'] == 'increment';
  int _n(String k) => toNum(summary?[k]).toInt();

  @override
  void initState() {
    super.initState();
    _refreshSession();
    _load(reset: true);
  }

  @override
  void dispose() {
    _deb?.cancel();
    for (final e in _waiting.entries) {
      e.value.$1.cancel();
      _write(e.key, e.value.$2).catchError((Object err, StackTrace st) => logError('stock count save on leave', err, st));
    }
    code.dispose();
    codeFocus.dispose();
    super.dispose();
  }

  Future<void> _refreshSession() async {
    try {
      final s = await db.from('stock_count_sessions').select().eq('id', widget.sessionId).single();
      final sum = await stockCountSummary(widget.sessionId);
      safeSet(() {
        session = s;
        summary = sum;
      });
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (loading || items.length >= total)) return;
    final run = reset ? ++_run : _run;
    if (reset) offset = 0;
    setState(() => loading = true);
    try {
      final r = rows(await db.rpc('stock_count_items_page', params: {
        '_session_id': widget.sessionId,
        '_limit': 100,
        '_offset': offset,
        '_filter': filter,
        '_search': search.trim().isEmpty ? null : search.trim()
      }));
      if (run != _run) return; // a newer filter or search is running
      total = r.isEmpty ? (reset ? 0 : total) : toNum(r.first['total_count']).toInt();
      if (reset) items = [];
      items.addAll(r);
      offset += r.length;
    } catch (e) {
      toastError(e);
    }
    if (run == _run) safeSet(() => loading = false);
  }

  Future<void> _write(String id, double? q) async => await mustChange(db.from('stock_count_items').update({
        'physical_qty': q,
        'counted_at': q == null ? null : DateTime.now().toUtc().toIso8601String(),
        'counted_by': q == null ? null : AppSession.instance.user!.id,
      }).eq('id', id));

  Future<void> _save(String id, double? q) async {
    try {
      await _write(id, q);
      if (session?['status'] == 'draft') await db.from('stock_count_sessions').update({'status': 'in_progress'}).eq('id', widget.sessionId);
      await db.rpc('refresh_stock_count_progress', params: {'_session_id': widget.sessionId});
      await _refreshSession();
    } catch (e) {
      toastError(e);
    }
  }

  void _setQty(Map<String, dynamic> it, double? q) {
    final id = '${it['id']}';
    setState(() => it['physical_qty'] = q);
    _waiting[id]?.$1.cancel();
    _waiting[id] = (
      Timer(const Duration(milliseconds: 500), () {
        _waiting.remove(id);
        _save(id, q);
      }),
      q,
    );
  }

  /// Saves what is still waiting; review and approval read the saved numbers.
  Future<void> _flush() async {
    final w = {..._waiting};
    _waiting.clear();
    for (final e in w.entries) {
      e.value.$1.cancel();
      await _write(e.key, e.value.$2);
    }
    if (w.isNotEmpty) await db.rpc('refresh_stock_count_progress', params: {'_session_id': widget.sessionId});
    await _refreshSession();
  }

  Future<void> _found(String raw) async {
    final c = raw.trim();
    if (c.isEmpty) return;
    code.clear();
    try {
      final it = await db
          .from('stock_count_items')
          .select('id,session_id,product_id,barcode,name,category,purchase_price,frozen_qty,physical_qty,counted_at,counted_by')
          .eq('session_id', widget.sessionId)
          .eq('barcode', c)
          .limit(1)
          .maybeSingle();
      if (it == null) return safeSet(() => message = '${tr('No product matches')} $c');
      final shown = items.where((x) => x['id'] == it['id']).firstOrNull;
      final row = shown ?? it;
      if (shown == null) safeSet(() => items.insert(0, it));
      if (increment) {
        _setQty(row, toNum(row['physical_qty']).toDouble() + 1);
        safeSet(() => message = '${row['name']}: ${_f(row['physical_qty'])}');
        codeFocus.requestFocus();
      } else if (mounted) {
        safeSet(() => message = '${row['name']}');
        final v = await promptText(context, '${row['name']}',
            hint: blind ? tr('Physical qty') : '${tr('Previous')}: ${_f(row['frozen_qty'])}',
            initial: row['physical_qty'] == null ? '' : _plain(row['physical_qty']),
            required: false);
        if (v == null) return;
        final q = v.trim().isEmpty ? null : parseNum(v.trim());
        if (v.trim().isNotEmpty && q == null) return toast('Enter a valid number', error: true);
        if (mounted) _setQty(row, q);
      }
    } catch (e) {
      toastError(e);
    }
  }

  static String _plain(dynamic v) {
    final n = toNum(v);
    return n % 1 == 0 ? n.toStringAsFixed(0) : '$n';
  }

  Future<void> _setting(Map<String, dynamic> v) async {
    try {
      await mustChange(db.from('stock_count_sessions').update(v).eq('id', widget.sessionId));
      await _refreshSession();
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _reset() async {
    if (!await confirm(context, 'Reset stock count?',
        message:
            'This clears all counted values and re-snapshots the Previous Stock baseline from your current warehouse stock. Actual warehouse stock is NOT changed.',
        ok: 'Reset counts',
        danger: true)) return;
    try {
      for (final w in _waiting.values) {
        w.$1.cancel();
      }
      _waiting.clear();
      final n = await db.rpc('reset_stock_count_session', params: {'_session_id': widget.sessionId});
      toast('Reset done. $n products re-snapshotted.');
      _load(reset: true);
      _refreshSession();
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _review() async {
    setState(() => busy = true);
    try {
      await _flush();
    } catch (e) {
      toastError(e);
      return safeSet(() => busy = false);
    }
    safeSet(() => busy = false);
    if (!mounted) return;
    final s = summary ?? {};
    final dv = toNum(s['diff_value']);
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => SheetDialog(
        title: Text(tr('Review Stock Count')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          _minis([_mini('Products', '${s['total'] ?? 0}', center: false), _mini('Counted', '${s['counted'] ?? 0}', center: false)]),
          _minis([_mini('With difference', '${_n('diff_count')}', center: false), _mini('Missing qty', _f(s['missing_qty']), color: _r, center: false)]),
          _minis([
            _mini('Extra qty', _f(s['extra_qty']), color: _g, center: false),
            _mini('Inventory diff (value)', sar(dv), color: dv >= 0 ? _g : _r, center: false)
          ]),
        ]),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d), child: Text(tr('Cancel'))),
          if (AppSession.instance.access!.isAdmin) FilledButton(onPressed: () => Navigator.pop(d, true), child: FitText(tr('Approve Stock Count'))),
        ],
      ),
    );
    if (go == true && mounted) await _approve();
  }

  Future<void> _approve() async {
    var reason = reasonOptions.first;
    final note = TextEditingController();
    final total = toNum(summary?['total']).toInt(), left = total - toNum(summary?['counted']).toInt();
    var sure = left <= 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => SheetDialog(
          title: Text(tr('Approve & adjust stock')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (left > 0) ...[
                Container(
                  key: const Key('sc-left'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.warning.withValues(alpha: .5))),
                  child: Text('$left / $total ${tr('products are not counted yet. Their stock stays as it is.')}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ),
                CheckboxListTile(
                  key: const Key('sc-left-ok'),
                  value: sure,
                  onChanged: (v) => set(() => sure = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(tr('Approve without them'), style: const TextStyle(fontSize: 14)),
                ),
              ],
              Text(tr('Stock will be adjusted to match counted quantities. This action cannot be undone.'),
                  style: TextStyle(fontSize: 14, color: AppColors.muted)),
              Labeled(tr('Reason'), child: SelectBox(value: reason, options: [for (final r in reasonOptions) (r, r)], onChanged: (v) => set(() => reason = v))),
              Labeled(tr('Note (optional)'), child: TextField(controller: note, minLines: 2, maxLines: 4)),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
            FilledButton.icon(onPressed: sure ? () => Navigator.pop(d, true) : null, icon: const Icon(Lucide.circleCheck, size: 16), label: Text(tr('Approve')))
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final r = await db.rpc('approve_stock_count', params: {
        '_session_id': widget.sessionId,
        '_reason_map': {
          '_default': {'reason': reason, 'note': note.text.trim()}
        }
      });
      toast('Approved. ${(r as Map?)?['adjustments'] ?? 0} adjustments applied.');
      _refreshSession();
      _load(reset: true);
    } catch (e) {
      showActionError(e);
    }
  }

  Widget _small(IconData i, String l, VoidCallback? f, {Key? key}) => OutlinedButton.icon(
      key: key,
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 10), shape: const StadiumBorder()),
      onPressed: f,
      icon: Icon(i, size: 13),
      label: Text(tr(l), style: const TextStyle(fontSize: 12)));

  Widget _summary() {
    final s = summary ?? {};
    final count = toNum(s['counted']).toInt(), all = toNum(s['total']).toInt(), left = all - count < 0 ? 0 : all - count;
    final dq = toNum(s['curr_total_qty']) - toNum(s['prev_total_qty']), dv = toNum(s['curr_total_value']) - toNum(s['prev_total_value']);
    Widget c(String l, String v, {Color? color}) => Container(
          margin: const EdgeInsetsDirectional.only(end: 5),
          constraints: const BoxConstraints(minWidth: 62),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
          child: Column(children: [
            Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Text(v, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color))
          ]),
        );
    return Panel(
      margin: const EdgeInsets.only(top: 4),
      padding: EdgeInsets.zero,
      child: Column(children: [
        Row(children: [
          IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: tr(open ? 'Hide details' : 'View details'),
              icon: Icon(open ? Lucide.chevronUp : Lucide.chevronDown, size: 15, color: AppColors.muted),
              onPressed: () => setState(() => open = !open)),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                c('Total', '$all'),
                c('Checked', '$count', color: _g),
                c('Remaining', '$left', color: left > 0 ? _r : null),
                if (!blind) c('Net Diff', '${dq >= 0 ? '+' : ''}${_f(dq)}', color: _tone(dq)),
                if (!blind) c('Value Diff', sar(dv.abs()), color: _tone(dv)),
              ]),
            ),
          ),
        ]),
        if (open && !blind)
          Container(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: BorderSide(color: AppColors.border))),
            child: Column(children: [
              _minis([
                _mini('Prev Qty', _f(s['prev_total_qty'])),
                _mini('Curr Qty', _f(s['curr_total_qty'])),
                _mini('Net Diff', '${dq >= 0 ? '+' : ''}${_f(dq)}', color: _tone(dq))
              ]),
              _minis([
                _mini('Prev Value', sar(s['prev_total_value'])),
                _mini('Curr Value', sar(s['curr_total_value'])),
                _mini('Diff Value', '${dv >= 0 ? '+' : '−'}${sar(dv.abs())}', color: dv >= 0 ? _g : _r)
              ]),
              _minis([
                _mini('Extra', '${_n('extra_products')}', color: _g),
                _mini('Missing', '${_n('missing_products')}', color: _r),
                _mini('No Diff', '${count - _n('extra_products') - _n('missing_products')}')
              ]),
            ]),
          ),
      ]),
    );
  }

  Widget _scanBar() => Column(children: [
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: TextField(
              controller: code,
              focusNode: codeFocus,
              onSubmitted: _found,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                  prefixIcon: const Icon(Lucide.scanLine, size: 16, color: AppColors.success),
                  hintText: tr('Scan or type barcode'),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10)),
            ),
          ),
          const SizedBox(width: 6),
          SaveButton(
            key: const Key('sc-scan'),
            style: FilledButton.styleFrom(minimumSize: const Size(46, 42), padding: EdgeInsets.zero),
            onPressed: () async {
              if (code.text.trim().isNotEmpty) return _found(code.text);
              final c = await scanBarcode(context);
              if (c != null) _found(c);
            },
            child: const Icon(Lucide.scanLine, size: 16),
          ),
        ]),
        const SizedBox(height: 5),
        Row(children: [
          for (final (v, l) in const [('manual', 'Manual qty'), ('increment', '+1 per scan')])
            _chip(tr(l), increment == (v == 'increment'), () => _setting({'scan_mode': v})),
          const Spacer(),
          GestureDetector(
            onTap: () => _setting({'blind_count': !blind}),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(99)),
              child: Row(children: [
                Icon(blind ? Lucide.eyeOff : Lucide.eye, size: 12, color: AppColors.muted),
                const SizedBox(width: 4),
                Text('${tr('Blind')}: ${blind ? 'ON' : 'OFF'}', style: TextStyle(fontSize: 12, color: AppColors.muted))
              ]),
            ),
          ),
        ]),
        if (message != null)
          Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 5),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(8)),
              child: Text(message!, style: TextStyle(fontSize: 12, color: AppColors.muted))),
      ]);

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final count = _n('counted'), all = _n('total'), more = _n('extra_products'), less = _n('missing_products');
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        leading: IconButton(tooltip: tr('Back'), icon: const Icon(Lucide.arrowLeft, size: 18), onPressed: () => Navigator.maybePop(context)),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${session?['name'] ?? tr('Loading…')}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          Text('${tr('${session?['status'] ?? ''}'.replaceAll('_', ' '))}${blind ? ' · ${tr('Blind')}' : ''}',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        actions: [
          if (!readonly && AppSession.instance.access!.isAdmin) _small(Lucide.rotateCcw, 'Reset', _reset),
          const SizedBox(width: 5),
          if (!readonly) _small(Lucide.listChecks, 'Review', busy ? null : _review, key: const Key('sc-review')),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(children: [
            if (s != null) _summary(),
            if (!readonly) _scanBar(),
            const SizedBox(height: 6),
            TextField(
              decoration: InputDecoration(
                  prefixIcon: const Icon(Lucide.search, size: 15),
                  hintText: tr('Search name or barcode'),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10)),
              onChanged: (v) {
                search = v;
                _deb?.cancel();
                _deb = Timer(const Duration(milliseconds: 300), () => _load(reset: true));
              },
            ),
          ]),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
          child: Row(children: [
            for (final (k, l) in [
              ('all', '${tr('All')} ($all)'),
              ('counted', '✅ ${tr('Checked')} ($count)'),
              ('not_counted', '${tr('Not Checked')} (${all - count < 0 ? 0 : all - count})'),
              if (!blind) ...[
                ('pos', '🟢 ${tr('Extra')} ($more)'),
                ('neg', '🔴 ${tr('Missing')} ($less)'),
                ('nodiff', '⚪ ${tr('No Diff')} (${count - more - less})'),
                ('diff', '${tr('Any Diff')} (${more + less})')
              ],
            ])
              _chip(l, filter == k, () {
                setState(() => filter = k);
                _load(reset: true);
              }),
          ]),
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.axis == Axis.vertical && n.metrics.pixels > n.metrics.maxScrollExtent - 300) _load();
              return false;
            },
            child: items.isEmpty
                ? (loading ? const Loading() : EmptyState('No products match.'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 24),
                    itemCount: items.length + (loading ? 1 : 0),
                    itemBuilder: (c, i) => i >= items.length
                        ? const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
                        : _CountRow(
                            key: ValueKey(items[i]['id']), item: items[i], index: i, blind: blind, readonly: readonly, onChanged: (q) => _setQty(items[i], q)),
                  ),
          ),
        ),
      ]),
    );
  }
}

class _CountRow extends StatefulWidget {
  final Map<String, dynamic> item;
  final int index;
  final bool blind, readonly;
  final ValueChanged<double?> onChanged;
  const _CountRow({super.key, required this.item, required this.index, required this.blind, required this.readonly, required this.onChanged});
  @override
  State<_CountRow> createState() => _CountRowState();
}

class _CountRowState extends State<_CountRow> {
  late final c = TextEditingController(text: _text);
  String get _text => widget.item['physical_qty'] == null ? '' : _StockCountSessionState._plain(widget.item['physical_qty']);

  @override
  void didUpdateWidget(_CountRow old) {
    super.didUpdateWidget(old);
    // Changed by a scan or a reload, not by typing here.
    if ((parseNum(c.text.trim())) != (widget.item['physical_qty'] == null ? null : toNum(widget.item['physical_qty']).toDouble())) c.text = _text;
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item, done = it['physical_qty'] != null;
    final diff = done ? toNum(it['physical_qty']) - toNum(it['frozen_qty']) : 0;
    final muted = TextStyle(fontSize: 12, color: AppColors.muted), strong = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.foreground);
    Widget tag(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: c.withValues(alpha: .13), borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)));
    return Panel(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.fromLTRB(10, 7, 7, 7),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${it['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: '${tr('Previous')}: ', style: muted),
                TextSpan(text: !widget.blind || done ? _f(it['frozen_qty']) : '—', style: strong),
                TextSpan(text: '  |  ${tr('Current')}: ', style: muted),
                TextSpan(text: done ? _f(it['physical_qty']) : '—', style: strong),
              ])),
              if (done && !widget.blind) tag('${diff > 0 ? '+' : ''}${_f(diff)}', _tone(diff) ?? AppColors.muted),
            ]),
            const SizedBox(height: 2),
            tag(tr(done ? '✓ Checked' : 'Not counted'), done ? _g : AppColors.muted),
          ]),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 72,
          child: TextField(
            key: Key('sc-item-${widget.index}'),
            controller: c,
            enabled: !widget.readonly,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: numInput,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            decoration: InputDecoration(hintText: tr('qty'), contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9)),
            onChanged: (v) {
              final q = parseNum(v.trim());
              if (v.trim().isEmpty || q != null) widget.onChanged(q);
            },
          ),
        ),
      ]),
    );
  }
}
