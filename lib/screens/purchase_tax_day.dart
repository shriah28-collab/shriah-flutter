part of 'purchase_tax_screen.dart';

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
              if (widget.rules['can_cash_in'] != false) ...[
                FieldLabel('Type'),
                Wrap(spacing: 6, children: [for (final x in const [['all', 'All'], ['purchase', 'Purchases'], ['cash_in', 'Cash Received']]) ChoiceChip(label: Text(tr(x[1])), selected: sub == x[0], onSelected: (_) => up(() => sub = x[0]))]),
              ],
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
                pdfSummary([['Entries', '${list.length}'], if (cashOn) ['Cash Received', fsar(inSum)], ['Cash Purchase', fsar(sumPay('cash'))], ['Bank Purchase', fsar(sumPay('bank'))], ['Due Purchase', fsar(sumPay('due'))]]),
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
                        if (cashOn) ShareRow('Cash Received', fsar(inSum)),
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
          subtitle: Text('${fmtDateTime(e['created_at'])}${!cashIn ? ' · ${'${e['payment_type'] ?? ''}'.toUpperCase()} · ${_treat[e['vat_treatment']] ?? ''}${e['invoice_no'] != null ? ' · Inv ${e['invoice_no']}' : ''}' : ''}${widget.verify && e['created_by'] != null ? ' · ${tr('by')} ${d.names[e['created_by'].toString()] ?? '—'}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${cashIn ? '+ ' : (widget.rules['can_cash_in'] != false ? '− ' : '')}${fsar(e['gross_halalas'])}',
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
          if (e['created_by'] != null) KV('Created by', d.names[e['created_by'].toString()] ?? '—'),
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
