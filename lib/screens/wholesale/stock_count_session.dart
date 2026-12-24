part of 'stock_count_screen.dart';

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
        danger: true)) {
      return;
    }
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
