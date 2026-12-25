part of 'activity_screen.dart';

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  String period = 'today', action = 'all', q = '', user = 'all';
  late String cf = WorkingDate.instance.date, ct = WorkingDate.instance.date;
  int retention = 0, reloadKey = 0;
  bool savingRet = false, clearing = false;
  final selected = <String>{};
  final customDays = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRetention();
  }

  Future<void> _loadRetention() async {
    try {
      final r = await db.rpc('get_activity_retention');
      if (mounted) setState(() => retention = toNum(r).toInt());
    } catch (e, st) {
      logError('activity_screen:78', e, st);
    }
  }

  Future<void> _applyRetention(int days) async {
    if (days == retention || savingRet) return;
    var msg = days == 0
        ? tr('Keep all history forever?')
        : '${tr('Keep history for')} $days ${tr('days')}? ${tr('Older entries will be deleted and cannot be restored.')}';
    try {
      if (days > 0) {
        final pv = await db.rpc('activity_purge_preview', params: {'_days': days});
        msg =
            '${tr('Keep history for')} $days ${tr('days')}? ${toNum(pv).toInt()} ${tr('older entries will be deleted now and cannot be restored. After that, older entries are removed automatically every day.')}';
      }
      if (!mounted || !await confirm(context, 'Change history retention?', message: msg, ok: 'Yes, change')) return;
      setState(() => savingRet = true);
      final r = await db.rpc('set_activity_retention', params: {'_days': days});
      toast(days == 0 ? 'History is kept forever' : '${tr('Saved.')} ${toNum(r).toInt()} ${tr('old entries deleted')}');
      await _loadRetention();
      safeSet(() => reloadKey++);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => savingRet = false);
  }

  Future<void> _deleteIds(List<String> ids) async {
    if (ids.isEmpty) return;
    if (!AppSession.instance.access!.isAdmin) return toast('Only an admin can delete history.', error: true);
    if (!await confirm(context, '${tr('Delete')} ${ids.length} ${tr(ids.length == 1 ? 'log entry' : 'log entries')}?',
        message: 'This cannot be undone. The business records themselves are not deleted.', ok: 'Delete', danger: true)) {
      return;
    }
    try {
      final r = await db.rpc('delete_activity_entries', params: {'_ids': ids});
      toast('${toNum(r).toInt()} ${tr('deleted')}');
      selected.clear();
      safeSet(() => reloadKey++);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _clearAll() async {
    if (!AppSession.instance.access!.isAdmin) return toast('Only an admin can delete history.', error: true);
    int count = 0;
    try {
      count = (await db.from('entity_history').select('id').count(CountOption.exact)).count;
    } catch (e, st) {
      logError('activity_screen:120', e, st);
    }
    if (!mounted ||
        !await confirm(context, 'Delete ALL activity logs?',
            message: '${tr('All')} $count ${tr('log entries will be deleted. This cannot be undone. The business records themselves are not deleted.')}',
            ok: 'Delete all',
            danger: true)) {
      return;
    }
    safeSet(() => clearing = true);
    try {
      final r = await db.rpc('delete_all_activity');
      toast('${toNum(r).toInt()} ${tr('deleted')}');
      selected.clear();
      reloadKey++;
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => clearing = false);
  }

  Widget _retentionBar() {
    final admin = AppSession.instance.access!.isAdmin;
    const opts = [0, 7, 15, 30, 60, 90, 180, 365];
    String lbl(int d) => d == 0
        ? tr('Forever')
        : d == 365
            ? tr('1 year')
            : '$d ${tr('days')}';
    return Panel(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.all(10),
      child: SizedBox(
          width: double.infinity,
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(tr('Keep history for'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            if (admin) ...[
              SizedBox(
                width: 124,
                child: SelectBox(
                  fieldKey: const Key('act-retention'),
                  value: '${opts.contains(retention) ? retention : -1}',
                  options: [if (!opts.contains(retention)) ('-1', '$retention ${tr('days')}'), for (final o in opts) ('$o', lbl(o))],
                  onChanged: (v) => !savingRet && int.parse(v) >= 0 ? _applyRetention(int.parse(v)) : null,
                ),
              ),
              SizedBox(
                width: 112,
                child: TextField(
                    controller: customDays, keyboardType: TextInputType.number, decoration: InputDecoration(isDense: true, hintText: tr('Custom days'))),
              ),
              OutlinedButton(
                onPressed: savingRet
                    ? null
                    : () {
                        final n = int.tryParse(customDays.text.trim());
                        if (n == null) return;
                        customDays.clear();
                        _applyRetention(n);
                      },
                child: Text(tr('Set')),
              ),
              OutlinedButton.icon(
                key: const Key('act-clear-all'),
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: clearing ? null : _clearAll,
                icon: const Icon(Lucide.trash2, size: 16),
                label: Text(tr(clearing ? 'Deleting…' : 'Delete All Logs')),
              ),
            ] else
              Text(lbl(retention), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
          ])),
    );
  }

  (String?, String?) get _range {
    final wd = WorkingDate.instance.date;
    String start(String d) => DateTime.parse('${d}T00:00:00+03:00').toUtc().toIso8601String();
    String end(String d) => DateTime.parse('${d}T23:59:59.999+03:00').toUtc().toIso8601String();
    final d = DateTime.parse(wd);
    switch (period) {
      case 'today':
        return (start(wd), end(wd));
      case 'yesterday':
        final y = ymd(d.subtract(const Duration(days: 1)));
        return (start(y), end(y));
      case 'week':
        return (start(ymd(d.subtract(const Duration(days: 6)))), end(wd));
      case 'month':
        return (start(ymd(DateTime(d.year, d.month, 1))), end(wd));
      case 'custom':
        return (start(cf), end(ct));
    }
    return (null, null);
  }

  @override
  void dispose() {
    customDays.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Expanded(
        child: AsyncBody<(List<Map<String, dynamic>>, Map<String, String>, Map<String, String>)>(
          key: ValueKey('$period-$reloadKey-${period == 'custom' ? '$cf$ct' : ''}'),
          load: () async {
            final (f, t) = _range;
            var qq = db.from('entity_history').select();
            if (f != null) qq = qq.gte('changed_at', f);
            if (t != null) qq = qq.lte('changed_at', t);
            final r = await Future.wait<dynamic>([qq.order('changed_at', ascending: false).limit(500), profileNames(), db.from('shops').select('id,name')]);
            return (rows(r[0]), r[1] as Map<String, String>, {for (final s in rows(r[2])) '${s['id']}': '${s['name']}'});
          },
          builder: (context, d, reload) {
            final (hist, names, shops) = d;
            final list = hist.where((h) {
              final act = '${h['action']}';
              if (action == 'soft_delete' ? act != 'soft_delete' && act != 'restore' : action != 'all' && act != action) return false;
              if (user != 'all' && '${h['changed_by']}' != user) return false;
              if (q.isEmpty) return true;
              return '${businessName('${h['entity_type']}', h['changes'] as Map?)} ${names['${h['changed_by']}'] ?? ''} ${h['changes'] ?? ''}'
                  .toLowerCase()
                  .contains(q);
            }).toList();
            final admin = AppSession.instance.access!.isAdmin;
            int cnt(bool Function(String) f) => hist.where((h) => f('${h['action']}')).length;
            Widget sum(String label, int v, String key, Color? c) => Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Panel(
                      margin: EdgeInsets.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                      borderColor: action == key ? AppColors.primary : null,
                      color: action == key ? AppColors.primary.withValues(alpha: .05) : null,
                      onTap: () => setState(() => action = action == key ? 'all' : key),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SmallCaps(label),
                        const SizedBox(height: 2),
                        Text('$v', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c ?? AppColors.foreground))
                      ]),
                    ),
                  ),
                );
            final visibleIds = [for (final h in list) '${h['id']}'];
            final allSel = visibleIds.isNotEmpty && visibleIds.every(selected.contains);
            final people = {
              for (final h in hist)
                if (h['changed_by'] != null) '${h['changed_by']}': names['${h['changed_by']}'] ?? '—'
            };
            final headers = <Widget>[
              if (!UiPrefs.instance.aurora)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: Text('${tr('All new entries, edits, deletes and restores')} · ${hist.length} ${tr('logs')}',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ),
              _retentionBar(),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                child: Row(children: [
                  sum('All', hist.length, 'all', null),
                  sum('Created', cnt((a) => a == 'create'), 'create', AppColors.success),
                  sum('Edited', cnt((a) => a == 'update'), 'update', const Color(0xFF2563EB)),
                  sum('Deleted', cnt((a) => a == 'soft_delete' || a == 'restore'), 'soft_delete', AppColors.danger),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final p in const [
                    ['today', 'Today'],
                    ['yesterday', 'Yesterday'],
                    ['week', 'Weekly'],
                    ['month', 'Monthly'],
                    ['all', 'All'],
                    ['custom', 'Custom']
                  ])
                    ChoicePill(label: Text(tr(p[1])), selected: period == p[0], onSelected: (_) => setState(() => period = p[0])),
                ]),
              ),
              if (period == 'custom')
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: Row(children: [
                    Expanded(child: DateField(label: '', value: cf, onChanged: (v) => setState(() => cf = v))),
                    const SizedBox(width: 8),
                    Expanded(child: DateField(label: '', value: ct, onChanged: (v) => setState(() => ct = v))),
                  ]),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: BoxCard(children: [
                  TextFormField(
                      initialValue: q,
                      decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search activity…')),
                      onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                        child: SelectBox(
                            value: people.containsKey(user) ? user : 'all',
                            options: [('all', 'All users'), for (final u in people.entries) (u.key, u.value)],
                            onChanged: (v) => setState(() => user = v))),
                    if (user != 'all' || action != 'all')
                      TextButton.icon(onPressed: () => setState(() => user = action = 'all'), icon: const Icon(Lucide.x, size: 14), label: Text(tr('Clear'))),
                  ]),
                ]),
              ),
              if (admin && list.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: BoxCard(padding: const EdgeInsets.fromLTRB(4, 2, 10, 2), children: [
                    // Long words of other languages go to a second line instead of out of the card.
                    Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      TextButton.icon(
                        onPressed: () => setState(() => allSel ? selected.removeAll(visibleIds) : selected.addAll(visibleIds)),
                        icon: const Icon(Lucide.check, size: 15),
                        label: Text(tr(allSel ? 'Unselect Visible' : 'Select Visible'), style: const TextStyle(fontSize: 12)),
                      ),
                      Text('${selected.length} ${tr('selected')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                        onPressed: selected.isEmpty ? null : () => _deleteIds(selected.toList()),
                        icon: const Icon(Lucide.trash2, size: 15),
                        label: Text(tr('Delete Selected'), style: const TextStyle(fontSize: 12)),
                      ),
                    ]),
                  ]),
                ),
            ];
            return ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: headers.length + (list.isEmpty ? 1 : list.length),
              itemBuilder: (c, i0) {
                if (i0 < headers.length) return headers[i0];
                if (list.isEmpty) return EmptyState('No activity in this period.');
                final i = i0 - headers.length;
                final h = list[i];
                final ch = (h['changes'] as Map?) ?? {};
                final act = '${h['action']}';
                final (color, icon) = switch (act) {
                  'create' => (AppColors.success, Lucide.circlePlus),
                  'soft_delete' => (AppColors.danger, Lucide.trash2),
                  'restore' => (AppColors.success, Lucide.archiveRestore),
                  _ => (Colors.blue, Lucide.pencil),
                };
                dynamic val(String k) {
                  final v = ch[k];
                  return v is Map && v.containsKey('to') ? (v['to'] ?? v['from']) : v;
                }

                final amount = val('amount') ?? val('total');
                final shop = shops['${val('shop_id')}'];
                final hid = '${h['id']}';
                final on = selected.contains(hid);
                void pick() => setState(() => on ? selected.remove(hid) : selected.add(hid));
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: on ? Color.alphaBlend(AppColors.primary.withValues(alpha: .06), AppColors.card) : AppColors.card,
                    border: Border(
                        left: BorderSide(color: AppColors.border),
                        right: BorderSide(color: AppColors.border),
                        top: BorderSide(color: AppColors.border.withValues(alpha: i == 0 ? 1 : .5)),
                        bottom: i == list.length - 1 ? BorderSide(color: AppColors.border) : BorderSide.none),
                  ),
                  child: Row(children: [
                    if (admin)
                      InkWell(
                        onTap: pick,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 12, 4, 12),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                                color: on ? AppColors.primary.withValues(alpha: .1) : null,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: on ? AppColors.primary : AppColors.border)),
                            child: on ? Icon(Lucide.check, size: 13, color: AppColors.primary) : null,
                          ),
                        ),
                      ),
                    Expanded(
                      child: InkWell(
                        onTap: () => _detail(h, names, shops),
                        onLongPress: admin ? pick : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                          child: Row(children: [
                            Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle, color: color.withValues(alpha: .1), border: Border.all(color: color.withValues(alpha: .25))),
                                child: Icon(icon, color: color, size: 14)),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Flexible(
                                      child: Text(tr(businessName('${h['entity_type']}', ch)),
                                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                                  if (amount != null && toNum(amount) != 0)
                                    Padding(padding: const EdgeInsets.only(left: 6), child: TonePill(sar(amount), AppColors.foreground, filled: true)),
                                ]),
                                const SizedBox(height: 2),
                                Text('${shop != null ? '$shop · ' : ''}${names['${h['changed_by']}'] ?? '—'} · ${fmtDateTime(h['changed_at'])}',
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                    if (admin)
                      InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _deleteIds([hid]),
                          child: const Padding(padding: EdgeInsets.all(11), child: Icon(Lucide.trash2, size: 14, color: AppColors.danger))),
                  ]),
                );
              },
            );
          },
        ),
      ),
    ]);
  }

  void _detail(Map<String, dynamic> h, Map<String, String> names, Map<String, String> shops) {
    final ch = (h['changes'] as Map?) ?? {};
    String fmt(String k, dynamic v) {
      if (v == null) return '—';
      if (k == 'shop_id') return shops['$v'] ?? '$v';
      if (k.endsWith('_by')) return names['$v'] ?? '$v';
      if (k == 'items' && v is List) return v.map((e) => e is Map ? '${e['name']} × ${e['qty']}' : '$e').join(', ');
      if (v is Map || v is List) return '$v';
      return '$v';
    }

    showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        SheetTitle(tr(businessName('${h['entity_type']}', ch))),
        BoxCard(children: [
          IconFact(Lucide.activity, 'Action',
              tr(switch ('${h['action']}') { 'create' => 'Created', 'update' => 'Edited', 'soft_delete' => 'Deleted', 'restore' => 'Restored', final x => x })),
          IconFact(Lucide.user, 'By', names['${h['changed_by']}'] ?? '—'),
          IconFact(Lucide.clock, 'When', fmtDateTime(h['changed_at'])),
        ]),
        if (AppSession.instance.access!.isAdmin)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () {
                Navigator.pop(c);
                _deleteIds(['${h['id']}']);
              },
              icon: const Icon(Lucide.trash2, size: 16),
              label: Text(tr('Delete activity log')),
            ),
          ),
        const SizedBox(height: 10),
        const Align(alignment: Alignment.centerLeft, child: SmallCaps('Details')),
        const SizedBox(height: 6),
        for (final e in ch.entries.where((e) => !['id', 'created_at', 'updated_at', 'created_by', 'updated_by', 'search_text'].contains(e.key)))
          if (e.value is Map && (e.value as Map).containsKey('to') && (e.value as Map).containsKey('from'))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text.rich(TextSpan(style: const TextStyle(fontSize: 13), children: [
                TextSpan(text: '${tr(_fieldLabel[e.key] ?? e.key)}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                if ((e.value as Map)['from'] != null)
                  TextSpan(
                      text: fmt('${e.key}', (e.value as Map)['from']), style: const TextStyle(color: AppColors.danger, decoration: TextDecoration.lineThrough)),
                if ((e.value as Map)['from'] != null) const TextSpan(text: ' → '),
                TextSpan(text: fmt('${e.key}', (e.value as Map)['to']), style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600)),
              ])),
            )
          else
            KV(tr(_fieldLabel[e.key] ?? '${e.key}'), fmt('${e.key}', e.value)),
      ]),
    );
  }
}
