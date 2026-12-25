part of 'purchase_tax_screen.dart';

class _DayViewState extends State<_DayView> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '', sub = 'all', status = '', pay = '', sort = 'newest';
  final picked = <String>{};
  bool busy = false;

  Future<_DayData> _load() async {
    final r = await Future.wait<dynamic>([
      db
          .from('pt_entries')
          .select('*, purchaser_companies(name)')
          .eq('shop_id', widget.shopId)
          .eq('entry_date', widget.date)
          .eq('is_deleted', false)
          .order('created_at', ascending: false),
      db.rpc('pt_balance', params: {'_shop': widget.shopId, '_date': widget.date}),
      if (widget.verify) db.rpc('pt_day_verification', params: {'_shop': widget.shopId, '_date': widget.date}),
    ]);
    final bal = Map<String, dynamic>.from((r[1] as Map?) ?? {});
    final closings = bal['ledger_id'] == null
        ? <Map<String, dynamic>>[]
        : rows(await db.from('pt_ledger_closings').select().eq('ledger_id', bal['ledger_id']).order('version', ascending: false));
    Map<String, dynamic>? reopen;
    if (bal['ledger_id'] != null && bal['ledger_status'] == 'locked' && !AppSession.instance.access!.isAdmin) {
      reopen =
          await db.from('entry_approvals').select('id,reason').eq('entry_id', bal['ledger_id']).eq('action', 'reopen').eq('status', 'pending').maybeSingle();
    }
    final names = await profileNames();
    return _DayData(rows(r[0]), bal, closings, widget.verify ? (r[2] as Map?)?.cast<String, dynamic>() : null, reopen, names);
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
            if (pay == 'cash'
                ? p.cash <= 0
                : pay == 'bank'
                    ? p.bank <= 0
                    : p.outstanding <= 0) {
              return false;
            }
          }
          return t.isEmpty ||
              '${(e['purchaser_companies'] as Map?)?['name'] ?? ''} ${e['invoice_no'] ?? ''} ${e['supplier_vat_no'] ?? ''} ${e['notes'] ?? ''}'
                  .toLowerCase()
                  .contains(t);
        }).toList();
        num amt(Map e) => toNum(e['gross_halalas']);
        if (sort == 'oldest') list.sort((x, y) => '${x['created_at']}'.compareTo('${y['created_at']}'));
        if (sort == 'highest') list.sort((x, y) => amt(y).compareTo(amt(x)));
        if (sort == 'lowest') list.sort((x, y) => amt(x).compareTo(amt(y)));
        final eligible = list.where((e) => e['entry_type'] == 'purchase' && e['status'] == 'pending' && !d.locked).toList();
        return Scaffold(
          floatingActionButton: !widget.verify && a.has('purchase_tax.entry.create')
              ? AddFab(
                  key: const Key('pt-new'),
                  onPressed: () async {
                    if (d.locked) return toast('This day is closed and locked. Reopen it from Daily Closing to add entries.');
                    if (await ptEntryForm(context, shopId: widget.shopId, date: widget.date, rules: widget.rules)) _reload();
                  })
              : null,
          bottomNavigationBar: widget.verify && picked.isNotEmpty
              ? SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: FilledButton(
                      onPressed: busy ? null : () => _bulk(d.entries.where((e) => picked.contains(e['id'])).toList()),
                      child: Text(
                          '${tr('Verify selected')} (${picked.length}) · ${fsar(d.entries.where((e) => picked.contains(e['id'])).fold<num>(0, (s, e) => s + toNum(e['gross_halalas'])))}'),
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
                Expanded(
                    child: TextField(
                        decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search, size: 18), hintText: tr('Search entries')),
                        onChanged: (v) => setState(() => q = v.trim()))),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _filters,
                  child: Container(
                      width: 40,
                      height: 42,
                      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                      child: Badge(
                          isLabelVisible: sub != 'all' || status.isNotEmpty || pay.isNotEmpty || sort != 'newest',
                          child: Icon(Lucide.slidersHorizontal, size: 18, color: AppColors.foreground))),
                ),
                const SizedBox(width: 6),
                SizedBox(width: 92, child: GradientButton('Share', icon: Lucide.share2, height: 42, onPressed: () => _share(list))),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 10, 2, 4),
                child: Row(children: [
                  Expanded(
                      child:
                          Text(tr(widget.verify ? 'Entries to Verify' : 'Recent Entries'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  Text(widget.date == riyadhToday() ? tr('Today') : widget.date, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              if (widget.verify && d.entries.isNotEmpty) ...[
                Text(
                    '${d.entries.where((e) => e['status'] == 'verified').length}/${d.entries.length} ${tr('verified')} · ${d.entries.where((e) => e['status'] == 'pending').length} ${tr('pending')}',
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
                  child: Text(q.isNotEmpty ? tr('No entries match your search.') : '${tr('No entries for')} ${widget.date}.',
                      style: TextStyle(fontSize: 13, color: AppColors.muted)),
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
            Expanded(child: Text(tr(l), style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w600 : FontWeight.w400))),
            Text(fsar(v), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ]),
        );
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr(widget.date == riyadhToday() ? "Today's Financial Summary" : "Day's Financial Summary").toUpperCase(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .3)),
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
                Text(fsar(bal['cash_remaining']),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: neg ? AppColors.danger : AppColors.primary)),
                Text('${tr('of')} ${fsar(bal['received'])} ${tr('received')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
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
              decoration: BoxDecoration(
                  gradient: on ? primaryGradient() : null,
                  color: on ? null : AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                  border: on ? null : Border.all(color: AppColors.border)),
              child: icon != null && !on
                  ? Icon(icon, size: 16, color: AppColors.muted)
                  : Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? Colors.white : AppColors.foreground)),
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
        }, icon: Lucide.calendar),
      ]),
    );
  }

  Future<void> _filters() async {
    var type = sub, p = pay, st = status, so = sort;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => SheetDialog(
          title: Text(tr('Filters')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.rules['can_cash_in'] != false)
                Labeled(tr('Transaction type'),
                    child: EqualChoices(
                        items: const [('all', 'All'), ('purchase', 'Purchases'), ('cash_in', 'Cash Received')],
                        perRow: 3,
                        value: type,
                        onChanged: (v) => set(() => type = v))),
              Labeled(tr('Payment type (purchases)'),
                  child: EqualChoices(
                      items: const [('', 'All'), ('cash', 'Cash'), ('bank', 'Bank'), ('due', 'Due')], value: p, onChanged: (v) => set(() => p = v))),
              Labeled(tr('Status'),
                  child: SelectBox(
                      value: st,
                      options: const [('', 'Any status'), ('pending', 'Pending'), ('verified', 'Verified'), ('rejected', 'Rejected')],
                      onChanged: (v) => set(() => st = v))),
              Labeled(tr('Sort'),
                  child: EqualChoices(
                      items: const [('newest', 'Newest first'), ('oldest', 'Oldest first'), ('highest', 'Highest amount'), ('lowest', 'Lowest amount')],
                      perRow: 2,
                      value: so,
                      onChanged: (v) => set(() => so = v))),
              const SizedBox(height: 8),
            ]),
          ),
          actions: [
            OutlinedButton(
              onPressed: () {
                type = 'all';
                p = st = '';
                so = 'newest';
                Navigator.pop(d, true);
              },
              child: Text(tr('Reset')),
            ),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Apply'))),
          ],
        ),
      ),
    );
    if (ok == true) {
      safeSet(() {
        sub = type;
        pay = p;
        status = st;
        sort = so;
      });
    }
  }

  void _share(List<Map<String, dynamic>> list) {
    if (list.isEmpty) return toast('No transactions found for the selected filters.');
    int sumPay(String k) => list.where((e) => e['entry_type'] == 'purchase' && e['status'] != 'rejected').fold(0, (s, e) {
          final p = paymentsForEntry(e);
          return s +
              (k == 'cash'
                  ? p.cash
                  : k == 'bank'
                      ? p.bank
                      : p.outstanding);
        });
    final inSum = list.where((e) => e['entry_type'] == 'cash_in' && e['status'] != 'rejected').fold<num>(0, (s, e) => s + toNum(e['gross_halalas']));
    final cashOn = widget.rules['can_cash_in'] != false;
    final b = StringBuffer()
      ..writeln('*${widget.verify ? 'Purchase Tax Verification Statement' : 'Purchase Tax Daily Statement'}*')
      ..writeln('${widget.shopName} · ${widget.date}')
      ..writeln('Entries: ${list.length}')
      ..writeln(cashOn ? 'Cash Received: ${fsar(inSum)}' : '')
      ..writeln('Cash Purchase: ${fsar(sumPay('cash'))}')
      ..writeln('Bank Purchase: ${fsar(sumPay('bank'))}')
      ..writeln('Due Purchase: ${fsar(sumPay('due'))}')
      ..writeln('');
    for (final e in list) {
      b.writeln(
          '${fmtDateTime(e['created_at'])} · ${e['entry_type'] == 'purchase' ? ((e['purchaser_companies'] as Map?)?['name'] ?? '—') : 'Cash Received'} · ${fsar(e['gross_halalas'])} · ${e['status']}');
    }
    final title = widget.verify ? 'Purchase Tax Verification Statement' : 'Purchase Tax Daily Statement';
    showSheet(
        context,
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Icon(Lucide.fileText),
                title: Text(tr('Share as PDF')),
                onTap: () {
                  Navigator.pop(c);
                  sharePdf(
                          'purchase-tax-${widget.date}.pdf',
                          [
                            pdfHeader(title, subtitle: '${widget.shopName} · ${widget.date}', branch: widget.shopName),
                            pdfTable([
                              'Time',
                              'Type',
                              'Company',
                              'Invoice',
                              'Payment',
                              'Amount',
                              'Status'
                            ], [
                              for (final e in list)
                                [
                                  fmtDateTime(e['created_at']),
                                  e['entry_type'] == 'purchase' ? 'Purchase' : 'Cash Received',
                                  '${(e['purchaser_companies'] as Map?)?['name'] ?? '—'}',
                                  '${e['invoice_no'] ?? ''}',
                                  tr('${e['payment_type'] ?? ''}'.toUpperCase()),
                                  fsar(e['gross_halalas']),
                                  '${e['status']}'
                                ],
                            ], right: {
                              5
                            }),
                            pdfSummary([
                              ['Entries', '${list.length}'],
                              if (cashOn) ['Cash Received', fsar(inSum)],
                              ['Cash Purchase', fsar(sumPay('cash'))],
                              ['Bank Purchase', fsar(sumPay('bank'))],
                              ['Due Purchase', fsar(sumPay('due'))]
                            ]),
                          ],
                          text: title)
                      .catchError((e) => toastError(e));
                },
              ),
              ListTile(
                leading: const Icon(Lucide.image),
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
                            if (cashOn) ShareRow('Cash Received', fsar(inSum)),
                            ShareRow('Cash Purchase', fsar(sumPay('cash'))),
                            ShareRow('Bank Purchase', fsar(sumPay('bank'))),
                            ShareRow('Due Purchase', fsar(sumPay('due'))),
                          ],
                          for (final e in part)
                            ShareRow(
                                '${fmtDateTime(e['created_at']).split(' ').last} · ${e['entry_type'] == 'purchase' ? ((e['purchaser_companies'] as Map?)?['name'] ?? '—') : 'Cash Received'}',
                                '${fsar(e['gross_halalas'])} · ${e['status']}'),
                        ],
                        footerNote: 'Purchase Tax By ShRiAh Group',
                        caption: title,
                      ),
                    );
                    if (list.isEmpty) break;
                  }
                },
              ),
              ListTile(
                  leading: const Icon(Lucide.fileText),
                  title: Text(tr('Share as text')),
                  onTap: () {
                    Navigator.pop(c);
                    Share.share(b.toString());
                  }),
              ListTile(
                leading: const Icon(Lucide.copy),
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

  Future<void> _reject(Map<String, dynamic> e) async {
    final r = await promptText(context, 'Reject ${e['entry_type'] == 'cash_in' ? 'Cash Received' : 'Purchase'}', hint: 'Rejection reason (required)');
    if (r == null || r.trim().isEmpty) return;
    await _call('pt_verify_one', {'_id': e['id'], '_action': 'reject', '_reason': r.trim()}, 'Entry rejected');
  }

  Future<void> _verifyOne(Map<String, dynamic> e) =>
      _call('pt_verify_one', {'_id': e['id'], '_action': 'verify', '_reason': null}, 'Entry verified successfully.');

  static Color _statusColor(String s) => s == 'verified'
      ? AppColors.success
      : s == 'rejected'
          ? AppColors.muted
          : AppColors.warning;

  /// 09:30 PM
  static String _clock(dynamic v) => fmtDateTime(v).split(', ').last;

  Widget _entryCard(Map<String, dynamic> e, _DayData d, bool selectable) {
    final cashIn = e['entry_type'] == 'cash_in', st = '${e['status']}';
    final tone = cashIn ? AppColors.success : const Color(0xFFC2410C);
    final small = ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 12, fontWeight: FontWeight.w600)));
    return Panel(
      key: Key('pt-entry-${e['id']}'),
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: EdgeInsets.zero,
      onTap: () => _detail(e, d),
      child: Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(widget.verify && selectable ? 2 : 11, 9, 11, 9),
          child: Row(children: [
            if (widget.verify && selectable)
              Checkbox(
                  visualDensity: VisualDensity.compact,
                  value: picked.contains(e['id']),
                  onChanged: (v) => setState(() => v == true ? picked.add('${e['id']}') : picked.remove(e['id']))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cashIn ? tr('Cash Received') : '${(e['purchaser_companies'] as Map?)?['name'] ?? 'Purchase'}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  [
                    _clock(e['created_at']),
                    if (!cashIn) ...[
                      tr('${e['payment_type'] ?? ''}'.toUpperCase()),
                      tr(_treat[e['vat_treatment']] ?? ''),
                      if (e['invoice_no'] != null) '${tr('Invoice')} ${e['invoice_no']}',
                      if (e['recoverable'] == false && toNum(e['vat_halalas']) > 0) tr('Non-recoverable')
                    ],
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${cashIn ? '+ ' : (widget.rules['can_cash_in'] != false ? '− ' : '')}${fsar(e['gross_halalas'])}',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: cashIn
                          ? AppColors.success
                          : st == 'rejected'
                              ? AppColors.muted
                              : null,
                      decoration: st == 'rejected' ? TextDecoration.lineThrough : null)),
              const SizedBox(height: 2),
              Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(color: tone.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                  child: Text(tr(cashIn ? 'Received' : 'Purchase').toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tone))),
            ]),
          ]),
        ),
        if (widget.verify)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .5)))),
            child: Row(children: [
              TonePill(tr(st), _statusColor(st), filled: true),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(e['created_by'] == null ? '' : '${tr('by')} ${d.names['${e['created_by']}'] ?? '—'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
              if (st == 'pending' && !d.locked) ...[
                TextButton(
                    style: small.copyWith(foregroundColor: const WidgetStatePropertyAll(AppColors.danger)),
                    onPressed: busy ? null : () => _reject(e),
                    child: Text(tr('Reject'))),
                const SizedBox(width: 4),
                FilledButton(key: Key('pt-verify-${e['id']}'), style: small, onPressed: busy ? null : () => _verifyOne(e), child: Text(tr('Verify'))),
              ],
            ]),
          ),
      ]),
    );
  }

  Future<void> _detail(Map<String, dynamic> e, _DayData d) async {
    final a = AppSession.instance.access!;
    final noVerify = widget.rules['needs_verify'] == false;
    final canChange = !d.locked && (e['status'] == 'pending' || (e['status'] == 'verified' && noVerify && !a.isAdmin && e['created_by'] == a.userId));
    final p = paymentsForEntry(e), purchase = e['entry_type'] == 'purchase', st = '${e['status']}';
    final tone = purchase ? const Color(0xFFC2410C) : AppColors.success;
    final extra = () async {
      final r = await Future.wait<dynamic>([
        db.from('pt_audit').select().eq('entry_id', e['id']).order('created_at'),
        db.from('pt_entry_attachments').select('id,path,file_name').eq('entry_id', e['id']).order('created_at'),
      ]);
      return (rows(r[0]), rows(r[1]));
    }();
    final what = await showDialog<String>(
      context: context,
      builder: (c) => SheetDialog(
        icon: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: tone.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
            child: Icon(purchase ? Lucide.package : Lucide.arrowDownLeft, size: 17, color: tone)),
        title: Text(tr(purchase ? 'Purchase' : 'Cash Received')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(fsar(e['gross_halalas']), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Wrap(spacing: 5, runSpacing: 5, children: [
              if (purchase && e['payment_type'] != null) TonePill(tr('${e['payment_type']}'.toUpperCase()), AppColors.primary, filled: true),
              TonePill(tr(st), _statusColor(st), filled: true),
              if (purchase) TonePill(tr(_treat[e['vat_treatment']] ?? ''), AppColors.muted, filled: true),
              if (d.locked) TonePill(tr('Day locked'), AppColors.muted, filled: true, icon: Lucide.lock),
            ]),
            Divider(height: 22, color: AppColors.border),
            FactList([
              ('Business date', (or(fmtDate(e['entry_date']), '—'))),
              ('Created at', fmtDateTime(e['created_at'])),
              if (e['created_by'] != null) ('Created by', d.names['${e['created_by']}'] ?? '—'),
              ('Status', tr(st)),
              if (purchase) ...[
                ('Company', '${(e['purchaser_companies'] as Map?)?['name'] ?? '—'}'),
                ('Payment Status', tr(p.status)),
                ('Cash Paid', fsar(p.cash)),
                ('Bank Paid', fsar(p.bank)),
                ('Original Due', fsar(e['original_due_halalas'] ?? p.due)),
                ('Outstanding Due', fsar(p.outstanding)),
                if (e['bank_payment_method'] != null) ('Bank Payment Method', '${e['bank_payment_method']}'),
                if (e['bank_account'] != null) ('Bank Account', '${e['bank_account']}'),
                if (e['bank_reference'] != null) ('Transaction Reference', '${e['bank_reference']}'),
                ('Company VAT No.', '${e['supplier_vat_no'] ?? '—'}'),
                ('Tax invoice', '${e['invoice_no'] ?? '—'}'),
                ('Invoice date', (or(fmtDate(e['invoice_date']), '—'))),
                ('Treatment', tr(_treat[e['vat_treatment']] ?? '')),
                ('Classification', tr(_class[e['classification']] ?? '')),
                ('Calculation', tr(e['amount_mode'] == 'inclusive' ? 'Inclusive' : 'Exclusive')),
                ('VAT rate', e['vat_treatment'] == 'standard' ? pctBp(e['vat_rate_bp']) : '0%'),
                ('Before tax', fsar(e['net_halalas'])),
                ('VAT amount', fsar(e['vat_halalas'])),
                ('After tax', fsar(e['gross_halalas'])),
                ('Recoverable', tr(e['recoverable'] == true ? 'Yes' : 'No')),
              ],
              if (e['notes'] != null) ('Note', '${e['notes']}'),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (a.has('purchase_tax.entry.edit') && !widget.verify)
                OutlinedButton.icon(
                    onPressed: canChange ? () => Navigator.pop(c, 'edit') : null, icon: const Icon(Lucide.pencil, size: 15), label: Text(tr('Edit'))),
              if (canChange && a.has('purchase_tax.entry.delete'))
                OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                    onPressed: () => Navigator.pop(c, 'delete'),
                    icon: const Icon(Lucide.trash2, size: 15),
                    label: Text(tr('Delete'))),
              OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'share'), icon: const Icon(Lucide.share2, size: 15), label: Text(tr('Share'))),
            ]),
            FutureBuilder<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)>(
              future: extra,
              builder: (c, s) => s.hasError
                  ? Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(friendlyError(s.error!), style: const TextStyle(fontSize: 12, color: AppColors.danger)))
                  : !s.hasData
                      ? const SizedBox()
                      : _history(d, s.data!.$1, s.data!.$2),
            ),
          ]),
        ),
        actions: !widget.verify || st != 'pending' || !purchase || d.locked
            ? null
            : [
                OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'reject'), icon: const Icon(Lucide.x, size: 16), label: Text(tr('Reject'))),
                FilledButton.icon(onPressed: () => Navigator.pop(c, 'verify'), icon: const Icon(Lucide.check, size: 16), label: Text(tr('Verify'))),
              ],
      ),
    );
    if (!mounted) return;
    switch (what) {
      case 'edit':
        if (await ptEntryForm(context, shopId: widget.shopId, date: widget.date, rules: widget.rules, edit: e)) _reload();
      case 'share':
        _share([e]);
      case 'reject':
        await _reject(e);
      case 'verify':
        await _verifyOne(e);
      case 'delete':
        final r = await promptText(context, 'Delete this entry?', hint: 'Reason (required)');
        if (r == null || r.trim().isEmpty) return;
        try {
          await Books.purchaseTax.change(e['id'], {'is_deleted': true, 'void_reason': r.trim()});
          toast('Entry deleted');
          _reload();
        } catch (err) {
          ptError(err);
        }
    }
  }

  Widget _history(_DayData d, List<Map<String, dynamic>> audit, List<Map<String, dynamic>> files) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (files.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Align(alignment: AlignmentDirectional.centerStart, child: SmallCaps('Attachments')),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final att in files)
              ActionChip(
                avatar: const Icon(Lucide.paperclip, size: 14),
                label: Text('${att['file_name'] ?? 'File'}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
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
        if (audit.isNotEmpty) ...[
          Divider(height: 24, color: AppColors.border),
          Text(tr('Audit History'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
          for (final au in audit)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12), children: [
                      TextSpan(
                          text: tr(const {'create': 'Created', 'update': 'Updated', 'delete': 'Deleted (voided)'}[au['action']] ?? '${au['action']}'),
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: ' · ${d.names['${au['actor']}'] ?? '—'}', style: TextStyle(color: AppColors.muted)),
                    ])),
                  ),
                  Text(fmtDateTime(au['created_at']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
                if (au['action'] == 'update')
                  for (final df in _auditDiff(au['old_data'] as Map?, au['new_data'] as Map?))
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12), children: [
                        TextSpan(text: '${tr(df.$1)}: ', style: const TextStyle(fontWeight: FontWeight.w500)),
                        TextSpan(text: df.$2, style: const TextStyle(color: AppColors.danger, decoration: TextDecoration.lineThrough)),
                        const TextSpan(text: ' → '),
                        TextSpan(text: df.$3, style: const TextStyle(color: AppColors.success)),
                      ])),
                    ),
              ]),
            ),
        ],
      ]);

  static const _auditFields = {
    'entry_date': 'Business date',
    'invoice_no': 'Tax invoice',
    'invoice_date': 'Invoice date',
    'supplier_vat_no': 'Company VAT No.',
    'amount_mode': 'Calculation',
    'vat_treatment': 'Treatment',
    'classification': 'Classification',
    'recoverable': 'Recoverable',
    'vat_rate_bp': 'VAT rate',
    'entered_halalas': 'Entered amount',
    'net_halalas': 'Before tax',
    'vat_halalas': 'VAT amount',
    'gross_halalas': 'After tax',
    'payment_type': 'Payment type',
    'cash_paid_halalas': 'Cash paid',
    'bank_paid_halalas': 'Bank paid',
    'outstanding_due_halalas': 'Outstanding due',
    'bank_payment_method': 'Bank method',
    'bank_account': 'Bank account',
    'bank_reference': 'Bank reference',
    'notes': 'Note',
    'status': 'Status',
    'company_id': 'Company',
    'is_deleted': 'Deleted',
    'void_reason': 'Delete reason',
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
      trailing: Pill(tr(d.locked ? 'Verified & Locked' : (ready ? 'Ready to Close' : 'Open')),
          color: d.locked ? AppColors.success : (ready ? AppColors.primary : AppColors.warning)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${bal['verified']} ${tr('verified')} · ${bal['pending']} ${tr('pending')} · ${bal['rejected']} ${tr('rejected')}',
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
        if (!d.locked && !ready)
          Text(tr('Verify every purchase and resolve rejected entries before closing this day.'),
              style: const TextStyle(fontSize: 12, color: AppColors.warning)),
        if (!d.locked && canClose)
          FilledButton.icon(
            onPressed: !ready
                ? null
                : () async {
                    final note = await promptText(context, 'Close & Lock this day?', hint: 'Note (optional)', required: false);
                    if (note == null) return;
                    await _call('pt_close_day', {'_ledger': bal['ledger_id'], '_note': note.trim().isEmpty ? null : note.trim()}, 'Day closed and locked');
                  },
            icon: const Icon(Lucide.lock),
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
              ? Text('${tr('Reopen request sent — waiting for the Admin.')} ${tr('Reason')}: ${d.pendingReopen!['reason']}',
                  style: const TextStyle(fontSize: 12, color: AppColors.warning))
              : OutlinedButton.icon(
                  onPressed: () async {
                    final r = await promptText(context, 'Request to reopen this day', hint: 'Reason (required)');
                    if (r == null || r.trim().isEmpty) return;
                    await _call('pt_request_reopen', {'_ledger': bal['ledger_id'], '_reason': r.trim()}, 'Request sent');
                  },
                  icon: const Icon(Lucide.lockOpen),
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
