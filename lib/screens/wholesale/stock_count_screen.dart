// Port of src/routes/_app/stock-count.index.tsx + stock-count.$sessionId.tsx + lib/stock-count/api.ts
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/scanner.dart';
import '../../ui/widgets.dart';

const reasonOptions = ['Damage', 'Expired', 'Missing', 'Counting Error', 'Supplier Issue', 'Other'];

Future<Map<String, dynamic>> stockCountSummary(String id) async {
  final d = await db.rpc('stock_count_summary', params: {'_session_id': id});
  return Map<String, dynamic>.from((d is List ? (d.isEmpty ? {} : d.first) : d) as Map? ?? {});
}

Future<(Map<String, dynamic>, List<Map<String, dynamic>>)> _detailData(String id) async =>
    (await stockCountSummary(id), rows(await db.from('stock_count_adjustments').select().eq('session_id', id).order('created_at', ascending: false)));

class StockCountScreen extends StatefulWidget {
  const StockCountScreen({super.key});
  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  bool busy = false;

  Future<void> _start() async {
    setState(() => busy = true);
    try {
      final all = rows(await db.from('stock_count_sessions').select('id'));
      final s = await db.from('stock_count_sessions').insert({
        'name': 'Stock Count #${all.length + 1}', 'count_date': riyadhToday(), 'shop_id': null, 'blind_count': false, 'scan_mode': 'manual', 'status': 'draft', 'created_by': AppSession.instance.user!.id,
      }).select().single();
      await db.rpc('start_stock_count_session', params: {'_session_id': s['id']});
      toast('${s['name']} started');
      if (mounted) await _open(s);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
    _k.currentState?.reload();
  }

  Future<void> _open(Map s) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => StockCountSession(sessionId: '${s['id']}')));
    _k.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      key: _k,
      load: () async => rows(await db.from('stock_count_sessions').select().eq('is_deleted', false).order('created_at', ascending: false).limit(200)),
      builder: (context, list, reload) {
        final active = list.where((s) => s['status'] == 'draft' || s['status'] == 'in_progress').firstOrNull;
        final history = list.where((s) => s['status'] == 'approved' || s['status'] == 'completed').toList();
        return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
          Panel(
            child: Padding(
              padding: EdgeInsets.zero,
              child: active == null
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(tr('No active stock count. Start a new session to snapshot current wholesale stock.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.foreground)),
                      const SizedBox(height: 12),
                      Material(
                        color: const Color(0xFF059669),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          key: const Key('sc-start'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: busy ? null : _start,
                          child: SizedBox(
                            height: 46,
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              const Icon(Lucide.circlePlay, color: Colors.white, size: 18),
                              const SizedBox(width: 8),
                              Text(tr('Start Stock Count'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                            ]),
                          ),
                        ),
                      ),
                    ])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(tr('Active session'), style: const TextStyle(color: AppColors.success, fontSize: 11, fontWeight: FontWeight.w700)),
                      Text('${active['name']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Text('${tr('Started')} ${fmtDateTime(active['created_at'])} · ${active['counted_products'] ?? 0}/${active['total_products'] ?? 0}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: FilledButton(onPressed: () => _open(active), child: Text(tr('Continue counting')))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    if (!await confirm(context, 'End stock count?', message: tr('System stock will be replaced by the counted quantities. This cannot be undone.'), ok: 'End & apply')) return;
                                    setState(() => busy = true);
                                    try {
                                      final r = await db.rpc('end_stock_count_session', params: {'_session_id': active['id']});
                                      toast('Stock count ended. ${(r as Map?)?['adjustments'] ?? 0} adjustments applied.');
                                    } catch (e) {
                                      toastError(e);
                                    }
                                    if (mounted) setState(() => busy = false);
                                    reload();
                                  },
                            child: Text(tr('End count')),
                          ),
                        ),
                      ]),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                        onPressed: () async {
                          if (!await confirm(context, 'Discard this session?', danger: true)) return;
                          try {
                            await db.from('stock_count_sessions').update({'is_deleted': true}).eq('id', active['id']);
                            toast('Stock count session discarded');
                            reload();
                          } catch (e) {
                            toastError(e);
                          }
                        },
                        child: Text(tr('Discard')),
                      ),
                    ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
            child: Row(children: [
              Icon(Lucide.history, size: 15, color: AppColors.foreground),
              const SizedBox(width: 6),
              Expanded(child: Text(tr('Stock Count History'), style: const TextStyle(fontWeight: FontWeight.w600))),
              Text('${history.length} ${tr('sessions')}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ]),
          ),
          if (history.isEmpty)
            Panel(padding: const EdgeInsets.symmetric(vertical: 18), child: Center(child: Text(tr('No completed stock counts yet.'), style: TextStyle(fontSize: 13, color: AppColors.muted)))),
          for (final s in history)
            Panel(
              padding: EdgeInsets.zero,
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                title: Text('${s['name']}'),
                subtitle: Text('${s['count_date']} · ${s['counted_products'] ?? 0}/${s['total_products'] ?? 0} · ${tr('Diff')} ${num2(s['diff_qty'])}'),
                trailing: Text(sar(s['diff_value']), style: TextStyle(fontWeight: FontWeight.w700, color: toNum(s['diff_value']) < 0 ? AppColors.danger : AppColors.success)),
                onTap: () => _details(s),
              ),
            ),
        ]);
      },
    );
  }

  void _details(Map<String, dynamic> s) {
    showSheet(
      context,
      (c) => FutureBuilder<(Map<String, dynamic>, List<Map<String, dynamic>>)>(
        future: _detailData('${s['id']}'),
        builder: (c, d) {
          if (!d.hasData) return const Padding(padding: EdgeInsets.all(30), child: Loading());
          final (sum, adj) = d.data!;
          return ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
            Text('${s['name']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            KV('Products', '${sum['counted']}/${sum['total']}'),
            KV('Previous qty', num2(sum['prev_total_qty'])),
            KV('Counted qty', num2(sum['curr_total_qty'])),
            KV('Previous value', sar(sum['prev_total_value'])),
            KV('Counted value', sar(sum['curr_total_value'])),
            KV('Extra', '${sum['extra_products']} · ${sar(sum['extra_value'])}', color: AppColors.success),
            KV('Missing', '${sum['missing_products']} · ${sar(sum['missing_value'])}', color: AppColors.danger),
            KV('Difference value', sar(sum['diff_value']), bold: true),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    final b = StringBuffer('*${s['name']}* (${s['count_date']})\nCounted ${sum['counted']}/${sum['total']}\nExtra ${sar(sum['extra_value'])} · Missing ${sar(sum['missing_value'])}\nDifference ${sar(sum['diff_value'])}\n\n');
                    for (final a in adj) {
                      b.writeln('${a['product_name']}: ${num2(a['system_qty'])} → ${num2(a['physical_qty'])} (${num2(a['diff_qty'])})');
                    }
                    Share.share(b.toString());
                  },
                  icon: const Icon(Lucide.share2),
                  label: Text(tr('Share')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => sharePdf('stock-count-${s['count_date']}.pdf', [
                    pdfHeader('Stock Count Report', subtitle: '${s['name']} · ${s['count_date']}'),
                    pdfSummary([
                      ['Products', '${sum['counted']}/${sum['total']}'], ['Previous qty', num2(sum['prev_total_qty'])], ['Counted qty', num2(sum['curr_total_qty'])],
                      ['Previous value', xMoney(sum['prev_total_value'])], ['Counted value', xMoney(sum['curr_total_value'])],
                      ['Extra', '${sum['extra_products']} · ${xMoney(sum['extra_value'])}'], ['Missing', '${sum['missing_products']} · ${xMoney(sum['missing_value'])}'],
                      ['Difference value', xMoney(sum['diff_value'])],
                    ]),
                    pw.SizedBox(height: 10),
                    if (adj.isNotEmpty)
                      pdfTable(['Product', 'System qty', 'Counted qty', 'Difference'], [
                        for (final a in adj) ['${a['product_name']}', num2(a['system_qty']), num2(a['physical_qty']), num2(a['diff_qty'])],
                      ], right: {1, 2, 3}),
                  ], text: 'Stock Count').catchError((e) => toastError(e)),
                  icon: const Icon(Lucide.fileText),
                  label: Text(tr('Export PDF')),
                ),
              ),
              if (s['status'] == 'approved' && s['stock_applied'] != true) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      try {
                        final r = await db.rpc('reapply_stock_count', params: {'_session_id': s['id']});
                        toast('${(r as Map?)?['applied'] ?? 0} products updated');
                        if (c.mounted) Navigator.pop(c);
                      } catch (e) {
                        toastError(e);
                      }
                    },
                    child: Text(tr('Apply stock')),
                  ),
                ),
              ],
            ]),
            const Divider(),
            for (final a in adj)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${a['product_name']}'),
                subtitle: Text('${num2(a['system_qty'])} → ${num2(a['physical_qty'])}${a['reason'] != null ? ' · ${a['reason']}' : ''}'),
                trailing: Text('${toNum(a['diff_qty']) > 0 ? '+' : ''}${num2(a['diff_qty'])}', style: TextStyle(fontWeight: FontWeight.w700, color: toNum(a['diff_qty']) < 0 ? AppColors.danger : AppColors.success)),
              ),
          ]);
        },
      ),
    );
  }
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
  int total = 0, offset = 0;
  String filter = 'all', search = '';
  bool loading = false;
  Timer? _deb;

  bool get readonly => session?['status'] == 'approved';
  bool get blind => session?['blind_count'] == true;

  @override
  void initState() {
    super.initState();
    _refreshSession();
    _load(reset: true);
  }

  Future<void> _refreshSession() async {
    final s = await db.from('stock_count_sessions').select().eq('id', widget.sessionId).single();
    final sum = await stockCountSummary(widget.sessionId);
    if (mounted) setState(() {
      session = s;
      summary = sum;
    });
  }

  Future<void> _load({bool reset = false}) async {
    if (loading) return;
    if (reset) {
      offset = 0;
      items = [];
    }
    if (!reset && items.length >= total) return;
    setState(() => loading = true);
    try {
      final r = rows(await db.rpc('stock_count_items_page', params: {'_session_id': widget.sessionId, '_limit': 100, '_offset': offset, '_filter': filter, '_search': search.trim().isEmpty ? null : search.trim()}));
      total = r.isEmpty ? (reset ? 0 : total) : toNum(r.first['total_count']).toInt();
      items.addAll(r);
      offset += r.length;
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _setQty(Map<String, dynamic> it, double? q) async {
    try {
      await db.from('stock_count_items').update({
        'physical_qty': q, 'counted_at': q == null ? null : DateTime.now().toUtc().toIso8601String(), 'counted_by': q == null ? null : AppSession.instance.user!.id,
      }).eq('id', it['id']);
      setState(() {
        it['physical_qty'] = q;
        it['counted_at'] = q == null ? null : 'now';
      });
      if (session?['status'] == 'draft') {
        await db.from('stock_count_sessions').update({'status': 'in_progress'}).eq('id', widget.sessionId);
      }
      unawaited(db.rpc('refresh_stock_count_progress', params: {'_session_id': widget.sessionId}).then((_) => _refreshSession()));
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null) return;
    final it = await db.from('stock_count_items').select('id,session_id,product_id,barcode,name,category,purchase_price,frozen_qty,physical_qty,counted_at,counted_by').eq('session_id', widget.sessionId).eq('barcode', code.trim()).maybeSingle();
    if (it == null) return toast('No product matches this barcode', error: true);
    if (session?['scan_mode'] == 'increment') {
      await _setQty(it, toNum(it['physical_qty']).toDouble() + 1);
      toast('${it['name']}: ${num2(toNum(it['physical_qty']) + 1)}');
      _load(reset: true);
    } else if (mounted) {
      await _edit(it);
    }
  }

  Future<void> _edit(Map<String, dynamic> it) async {
    if (readonly) return;
    final v = await promptText(context, '${it['name']}', hint: blind ? tr('Physical qty') : '${tr('System')} ${num2(it['frozen_qty'])}', initial: it['physical_qty'] == null ? '' : num2(it['physical_qty']).replaceAll(',', ''), required: false);
    if (v == null) return;
    await _setQty(it, v.trim().isEmpty ? null : double.tryParse(v.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    return Scaffold(
      appBar: SheetBar(title: Text('${session?['name'] ?? tr('Stock Count')}'), actions: [
        if (!readonly) IconButton(icon: const Icon(Lucide.scanLine), onPressed: _scan),
        if (!readonly)
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'mode') {
                await db.from('stock_count_sessions').update({'scan_mode': session?['scan_mode'] == 'increment' ? 'manual' : 'increment'}).eq('id', widget.sessionId);
              } else if (v == 'blind') {
                await db.from('stock_count_sessions').update({'blind_count': !blind}).eq('id', widget.sessionId);
              } else if (v == 'reset') {
                if (!mounted || !await confirm(context, 'Reset all counts?', danger: true)) return;
                final n = await db.rpc('reset_stock_count_session', params: {'_session_id': widget.sessionId});
                toast('$n counts cleared');
                _load(reset: true);
              }
              _refreshSession();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'mode', child: Text(session?['scan_mode'] == 'increment' ? tr('Scan mode: +1 per scan') : tr('Scan mode: manual'))),
              PopupMenuItem(value: 'blind', child: Text(blind ? tr('Blind count: on') : tr('Blind count: off'))),
              PopupMenuItem(value: 'reset', child: Text(tr('Reset counts'), style: const TextStyle(color: AppColors.danger))),
            ],
          ),
      ]),
      body: Column(children: [
        if (s != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(children: [
              Expanded(child: StatTile('Counted', '${s['counted']}/${s['total']}', money: false)),
              if (!blind) Expanded(child: StatTile('Diff value', toNum(s['diff_value']), color: toNum(s['diff_value']) < 0 ? AppColors.danger : AppColors.success)),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search name or barcode')),
            onChanged: (v) {
              search = v;
              _deb?.cancel();
              _deb = Timer(const Duration(milliseconds: 300), () => _load(reset: true));
            },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            for (final f in [['all', 'All'], ['not_counted', 'Not counted'], ['counted', 'Counted'], if (!blind) ['diff', 'Difference'], if (!blind) ['pos', 'Extra'], if (!blind) ['neg', 'Missing']])
              Padding(padding: const EdgeInsets.only(right: 6), child: ChoicePill(label: Text(tr(f[1])), selected: filter == f[0], onSelected: (_) { filter = f[0]; _load(reset: true); })),
          ]),
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) _load();
              return false;
            },
            child: ListView.builder(
              itemCount: items.length + (loading ? 1 : 0),
              itemBuilder: (c, i) {
                if (i >= items.length) return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()));
                final it = items[i];
                final counted = it['physical_qty'] != null;
                final diff = counted ? toNum(it['physical_qty']) - toNum(it['frozen_qty']) : 0;
                return ListTile(
                  key: Key('sc-item-$i'),
                  title: Text('${it['name']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text([if (!blind) '${tr('System')} ${num2(it['frozen_qty'])}', if (it['barcode'] != null) '${it['barcode']}'].join(' · ')),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(counted ? num2(it['physical_qty']) : '—', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    if (counted && !blind && diff != 0) Text('${diff > 0 ? '+' : ''}${num2(diff)}', style: TextStyle(fontSize: 11, color: diff < 0 ? AppColors.danger : AppColors.success)),
                  ]),
                  onTap: () => _edit(it),
                );
              },
            ),
          ),
        ),
      ]),
    );
  }
}
