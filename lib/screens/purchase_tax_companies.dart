part of 'purchase_tax_screen.dart';

class _CompaniesTabState extends State<CompaniesTab> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '', sort = 'alpha';

  bool get _admin => AppSession.instance.access!.isAdmin;
  bool get canAdd => _admin || widget.rules['sup_add'] == true;
  bool get canEdit => _admin || widget.rules['sup_edit'] == true;
  bool get canStatus => _admin || widget.rules['sup_delete'] == true;
  bool get needsReason => !_admin && widget.rules['sup_needs_approval'] == true;

  Future<void> _toggle(Map<String, dynamic> c) async {
    final on = c['is_active'] != false;
    String? reason;
    if (needsReason) {
      reason = await promptText(context, on ? 'Why deactivate?' : 'Why activate?', hint: 'Write the reason');
      if (reason == null || reason.trim().isEmpty) return;
    } else if (!await confirm(context, on ? 'Deactivate company?' : 'Activate company?',
        message: on
            ? 'It stays in the directory and history but will not be offered for new purchase entries.'
            : 'It will be available again for new purchase entries.',
        ok: on ? 'Deactivate' : 'Activate',
        tone: on ? ConfirmTone.warning : ConfirmTone.safe)) {
      return;
    }
    try {
      await mustChange(db.from('purchaser_companies').update({'is_active': !on, if (reason != null) 'review_reason': reason.trim()}).eq('id', c['id']));
      toast(needsReason
          ? 'Sent for review'
          : on
              ? 'Company deactivated'
              : 'Company activated');
      _k.currentState?.reload();
    } catch (e) {
      ptError(e);
    }
  }

  void _export(List<Map<String, dynamic>> all) => shareExcel('companies-${riyadhToday()}.xlsx', {
        'Companies': [
          ['Short Name', 'Legal Name', 'Arabic Name', 'VAT Number', 'CR Number', 'City', 'Mobile', 'Email', 'Status'],
          for (final c in all)
            [
              c['code'],
              c['legal_name'] ?? c['name'],
              c['arabic_name'],
              c['vat_number'],
              c['cr_number'],
              c['city'],
              c['mobile_number'] ?? c['phone'],
              c['email'],
              c['is_active'] == false ? 'Archived' : 'Active'
            ],
        ],
      }).catchError((Object e) => toastError(e));

  Widget _row(Map<String, dynamic> c, Future<void> Function() reload) {
    final on = c['is_active'] != false, code = or(c['code'], ''), review = c['review_status'];
    return Opacity(
      opacity: on ? 1 : .7,
      child: Panel(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 11, 4, 11),
        onTap: () => _detail(c, reload),
        child: Row(children: [
          Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
              child: Text(_initials(c).characters.take(2).toString(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(code.isEmpty ? '${c['name']}' : code,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              if (code.isNotEmpty) Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              Text('${or(c['phone'], tr('No phone'))} · ${tr('Added')} ${fmtDate(c['created_at'])}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          if (review != null && review != 'approved')
            TonePill(tr(review == 'pending' ? 'Pending review' : 'Rejected'), review == 'pending' ? AppColors.warning : AppColors.danger, filled: true),
          if (!on) TonePill(tr('Archived'), AppColors.muted, filled: true),
          if (canEdit)
            IconButton(
              tooltip: tr('Edit'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Lucide.pencil, size: 16),
              onPressed: () async {
                if (await supplierForm(context, row: c, needsReason: needsReason)) reload();
              },
            ),
          if (canStatus)
            IconButton(
                tooltip: tr(on ? 'Archive Company' : 'Restore Company'),
                visualDensity: VisualDensity.compact,
                icon: Icon(on ? Lucide.archive : Lucide.archiveRestore, size: 16),
                onPressed: () => _toggle(c)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: canAdd
          ? AddFab(
              key: const Key('pt-co-add'),
              tooltip: tr('Add company'),
              onPressed: () async {
                if (await supplierForm(context, needsReason: needsReason)) _k.currentState?.reload();
              })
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
          final list = all
              .where((c) =>
                  t.isEmpty ||
                  '${c['name']} ${c['code'] ?? ''} ${c['legal_name'] ?? ''} ${c['vat_number'] ?? ''} ${c['cr_number'] ?? ''} ${c['arabic_name'] ?? ''} ${c['mobile_number'] ?? ''} ${c['phone'] ?? ''}'
                      .toLowerCase()
                      .contains(t))
              .toList();
          if (sort != 'alpha') list.sort((a, b) => '${b[sort]}'.compareTo('${a[sort]}'));
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
            itemCount: (list.isEmpty ? 1 : list.length) + 1,
            itemBuilder: (c, i) {
              if (i > 0)
                return list.isEmpty
                    ? Panel(
                        padding: const EdgeInsets.all(30),
                        child: Column(children: [
                          Icon(Lucide.building2, size: 30, color: AppColors.muted),
                          const SizedBox(height: 8),
                          Text(tr(all.isEmpty ? 'No companies yet.' : 'No companies match.'), style: TextStyle(fontSize: 14, color: AppColors.muted))
                        ]))
                    : _row(list[i - 1], reload);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (waiting > 0)
                  Panel(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    borderColor: AppColors.warning.withValues(alpha: .4),
                    color: Color.alphaBlend(AppColors.warning.withValues(alpha: .05), AppColors.card),
                    onTap: () => openPage(context, 'Review', (c) => buildScreen(c, 'approvals')),
                    child: Row(children: [
                      Expanded(child: Text('$waiting ${tr('waiting for your review')}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                      Text(tr('Open Review →'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary))
                    ]),
                  ),
                Row(children: [
                  Expanded(
                      child: TextField(
                          decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search companies...')),
                          onChanged: (v) => setState(() => q = v.trim()))),
                  if (widget.rules['can_export'] == true || _admin) ...[
                    const SizedBox(width: 8),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                      child: PopupMenuButton<String>(
                          tooltip: tr('Company actions'),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Lucide.ellipsisVertical, size: 17),
                          onSelected: (_) => _export(all),
                          itemBuilder: (_) => [menuItem('export', Lucide.download, 'Export')]),
                    ),
                  ],
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: AppColors.primary)),
                      child:
                          Text('${tr('All Companies')} ${all.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.primary))),
                  const Spacer(),
                  SizedBox(
                    width: 160,
                    child: PickField(
                        small: true,
                        title: 'Sort',
                        value: sort,
                        options: [
                          for (final x in const [('alpha', 'Alphabetical'), ('created_at', 'Recently Added'), ('updated_at', 'Recently Updated')])
                            (value: x.$1, label: tr(x.$2), sub: null, search: '')
                        ],
                        onChanged: (v) => setState(() => sort = v)),
                  ),
                ]),
                const SizedBox(height: 4),
              ]);
            },
          );
        },
      ),
    );
  }

  Future<void> _detail(Map<String, dynamic> c, Future<void> Function() reload) async {
    final edit = await showDialog<bool>(
      context: context,
      builder: (s) => SheetDialog(
        title: Text(or(c['code'], '${c['name']}'), maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${c['name']}', style: const TextStyle(fontSize: 14)),
            if (c['arabic_name'] != null) Text('${c['arabic_name']}', textDirection: TextDirection.rtl, style: const TextStyle(fontSize: 14)),
            Divider(height: 20, color: AppColors.border),
            FactList([
              ('Company Type', tr(supplierTypes[c['supplier_type']] ?? '—')),
              ('VAT Status', tr(vatStatuses[c['vat_status']] ?? '—')),
              ('VAT Number', '${c['vat_number'] ?? '—'}'),
              ('CR Number', '${c['cr_number'] ?? '—'}'),
              ('Verification', tr(verificationStatuses[c['verification_status']] ?? '—')),
              if (c['contact_person'] != null) ('Contact person', '${c['contact_person']}'),
              if (c['mobile_number'] != null) ('Mobile', '${c['mobile_number']}'),
              if (c['email'] != null) ('Email', '${c['email']}'),
              if (c['full_address'] != null || c['city'] != null)
                (
                  'Address',
                  or(c['full_address'], [c['building_number'], c['street_name'], c['district'], c['city'], c['postal_code']].where((x) => x != null).join(', '))
                ),
              ('Status', tr(c['is_active'] == false ? 'Archived' : 'Active')),
            ]),
            const SizedBox(height: 12),
            Text(tr('Documents'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            _CompanyDocs(companyId: '${c['id']}', canEdit: canEdit),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(s), child: Text(tr('Close'))),
          if (canEdit) FilledButton.icon(onPressed: () => Navigator.pop(s, true), icon: const Icon(Lucide.pencil, size: 16), label: Text(tr('Edit'))),
        ],
      ),
    );
    if (edit == true && mounted && await supplierForm(context, row: c, needsReason: needsReason)) reload();
  }
}

Future<bool> supplierForm(BuildContext context, {Map<String, dynamic>? row, required bool needsReason}) async {
  final e = row ?? {};
  const fields = [
    ['code', 'Short Name *'],
    ['legal_name', 'English Legal Name *'],
    ['arabic_name', 'Arabic Legal Name'],
    ['vat_number', 'VAT Number'],
    ['cr_number', 'CR Number'],
    ['country', 'Country'],
    ['building_number', 'Building Number'],
    ['street_name', 'Street Name'],
    ['district', 'District'],
    ['city', 'City'],
    ['postal_code', 'Postal Code'],
    ['additional_number', 'Additional Number'],
    ['full_address', 'Full Address'],
    ['contact_person', 'Contact Person'],
    ['mobile_number', 'Mobile Number'],
    ['whatsapp_number', 'WhatsApp Number'],
    ['email', 'Email Address'],
    ['website', 'Website'],
    ['verification_notes', 'Verification Notes'],
    ['description', 'Description'],
  ];
  final ctl = {
    for (final f in fields)
      f[0]: TextEditingController(
          text: e[f[0]] == null
              ? (f[0] == 'country' && row == null ? 'Saudi Arabia' : (f[0] == 'legal_name' && row != null ? '${e['name'] ?? ''}' : ''))
              : '${e[f[0]]}')
  };
  var type = '${e['supplier_type'] ?? 'saudi_company'}',
      vatStatus = '${e['vat_status'] ?? (row == null ? 'registered' : 'unknown')}',
      verif = '${e['verification_status'] ?? 'not_checked'}';
  var active = e['is_active'] != false;
  final reason = TextEditingController();
  final r = await pushSheet<bool>(
      context,
      (ctx) => StatefulBuilder(builder: (ctx, set) {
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
                'name': v('legal_name'),
                'legal_name': t('legal_name'),
                'arabic_name': t('arabic_name'),
                'code': t('code'),
                'supplier_type': type,
                'vat_status': vatStatus,
                'vat_number': vat.isEmpty ? null : vat,
                'cr_number': cr.isEmpty ? null : cr,
                'country': t('country'),
                'building_number': t('building_number'),
                'street_name': t('street_name'),
                'district': t('district'),
                'city': t('city'),
                'postal_code': t('postal_code'),
                'additional_number': t('additional_number'),
                'full_address': t('full_address'),
                'contact_person': t('contact_person'),
                'mobile_number': t('mobile_number'),
                'whatsapp_number': t('whatsapp_number'),
                'email': t('email'),
                'website': t('website'),
                'phone': t('mobile_number'),
                'verification_status': verif,
                'verification_notes': t('verification_notes'),
                'description': t('description'),
              };
              if (verif == 'manually_verified' && e['verification_status'] != 'manually_verified') {
                data['verified_at'] = DateTime.now().toUtc().toIso8601String();
                data['verified_by'] = AppSession.instance.user!.id;
              }
              try {
                if (row == null) {
                  await db.from('purchaser_companies').insert({...data, 'is_active': active});
                } else {
                  await mustChange(
                      db.from('purchaser_companies').update(needsReason ? {...data, 'review_reason': reason.text.trim()} : data).eq('id', row['id']));
                }
                toast(row == null ? 'Company added' : (needsReason ? 'Sent for review' : 'Company updated'));
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (err) {
                if ('$err'.contains('23505')) return toast('A company with this exact name or short name already exists.', error: true);
                ptError(err);
              }
            }

            return Scaffold(
              appBar: SheetBar(title: Text(tr(row == null ? 'Add Company' : 'Edit Company'))),
              body: ListView(padding: const EdgeInsets.all(12), children: [
                Labeled(tr('Company Type'),
                    child: DropdownButtonFormField<String>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        isExpanded: true,
                        initialValue: type,
                        decoration: InputDecoration(),
                        items: [for (final x in supplierTypes.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))],
                        onChanged: (v) => set(() => type = v ?? type))),
                Labeled(tr('VAT Status'),
                    child: DropdownButtonFormField<String>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        isExpanded: true,
                        initialValue: vatStatus,
                        decoration: InputDecoration(),
                        items: [for (final x in vatStatuses.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))],
                        onChanged: (v) => set(() => vatStatus = v ?? vatStatus))),
                for (final f in fields) ...[
                  Labeled(tr(f[1]), child: TextField(key: Key('co-${f[0]}'), controller: ctl[f[0]], decoration: InputDecoration())),
                  if (const {'code': 'code', 'legal_name': 'name', 'arabic_name': 'arabic_name'}[f[0]] case final field?)
                    _NameMatches(field: field, controller: ctl[f[0]]!, selfId: row?['id']?.toString()),
                ],
                Labeled(tr('Verification'),
                    child: DropdownButtonFormField<String>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        isExpanded: true,
                        initialValue: verif,
                        decoration: InputDecoration(),
                        items: [for (final x in verificationStatuses.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))],
                        onChanged: (v) => set(() => verif = v ?? verif))),
                if (row == null) SwitchRow(title: Text(tr('Active')), value: active, onChanged: (v) => set(() => active = v)),
                if (row != null && needsReason) Labeled(tr('Reason for this edit *'), child: TextField(controller: reason, decoration: InputDecoration())),
              ]),
              bottomNavigationBar: Container(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(ctx).bottom),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
                child: Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel')))),
                  const SizedBox(width: 10),
                  Expanded(child: SaveButton(key: const Key('co-save'), onPressed: save, child: Text(tr(row == null ? 'Add Company' : 'Save Changes')))),
                ]),
              ),
            );
          }));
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
  String period = 'month', company = '', shop = '', buyer = '', q = '';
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
          final r = rows(await db
              .from('pt_entries')
              .select('*, purchaser_companies(name, code, vat_number, legal_name, arabic_name, cr_number)')
              .eq('entry_type', 'purchase')
              .eq('status', 'verified')
              .eq('is_deleted', false)
              .gte('entry_date', f)
              .lte('entry_date', t)
              .order('entry_date')
              .order('created_at')
              .range(i, i + 999));
          out.addAll(r);
          if (r.length < 1000) break;
        }
        return (out, await profileNames());
      },
      builder: (context, d, reload) {
        final (data, names) = d;
        final s = q.toLowerCase();
        final list = data
            .where((r) =>
                (company.isEmpty || r['company_id'] == company) &&
                (shop.isEmpty || r['shop_id'] == shop) &&
                (buyer.isEmpty || r['created_by'] == buyer) &&
                (s.isEmpty ||
                    '${(r['purchaser_companies'] as Map?)?['name'] ?? ''} ${r['supplier_vat_no'] ?? ''} ${r['invoice_no'] ?? ''} ${r['notes'] ?? ''}'
                        .toLowerCase()
                        .contains(s)))
            .toList();
        final net = list.fold<num>(0, (a, r) => a + toNum(r['net_halalas'])),
            vat = list.fold<num>(0, (a, r) => a + toNum(r['vat_halalas'])),
            gross = list.fold<num>(0, (a, r) => a + toNum(r['gross_halalas']));
        final cos = <String, String>{for (final r in data) '${r['company_id']}': '${(r['purchaser_companies'] as Map?)?['name'] ?? '—'}'};
        final groups = <String, List<Map<String, dynamic>>>{};
        for (final r in list) {
          groups.putIfAbsent('${r['company_id']}', () => []).add(r);
        }
        String shopName(dynamic id) => '${widget.shops.where((x) => x['id'] == id).firstOrNull?['name'] ?? '—'}';
        final muted = TextStyle(fontSize: 12, color: AppColors.muted);
        void details(Map<String, dynamic> r) => showDialog<void>(
              context: context,
              builder: (c) => SheetDialog(
                title: Text(tr('Purchase Details')),
                content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    FactList(size: 14, [
                      ('Company', '${(r['purchaser_companies'] as Map?)?['name'] ?? '—'}'),
                      ('Shop', shopName(r['shop_id'])),
                      ('Business date', (fmtDate(r['entry_date']))),
                      ('Purchaser', names['${r['created_by']}'] ?? '—'),
                      ('Company VAT No.', '${r['supplier_vat_no'] ?? '—'}'),
                      ('Tax invoice', '${r['invoice_no'] ?? '—'}'),
                      ('Invoice date', (or(fmtDate(r['invoice_date']), '—'))),
                      ('Treatment', tr(_treat[r['vat_treatment']] ?? '')),
                      ('Calculation', tr(r['amount_mode'] == 'inclusive' ? 'Inclusive' : 'Exclusive')),
                      ('VAT rate', pctBp(r['vat_rate_bp'])),
                      ('Before tax', fsar(r['net_halalas'])),
                      ('VAT amount', fsar(r['vat_halalas'])),
                      ('After tax', fsar(r['gross_halalas'])),
                      ('Payment', '${r['payment_type'] ?? ''}'.toUpperCase()),
                      ('Recoverable', tr(r['recoverable'] == true ? 'Yes' : 'No')),
                      ('Recorded', fmtDateTime(r['created_at'])),
                    ]),
                    if (r['notes'] != null)
                      Padding(padding: const EdgeInsets.only(top: 8), child: Text('${r['notes']}', style: TextStyle(fontSize: 12, color: AppColors.muted))),
                  ]),
                ),
              ),
            );
        Widget line(Map<String, dynamic> r) {
          final co = r['purchaser_companies'] as Map?, code = or(co?['code'], '');
          return Panel(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.all(12),
            onTap: () => details(r),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(code.isEmpty ? '${co?['name'] ?? '—'}' : code,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    if (code.isNotEmpty) Text('${co?['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                    Text('${fmtDate(r['entry_date'])} · VAT No. ${r['supplier_vat_no'] ?? '—'} · Inv ${r['invoice_no'] ?? '—'}', style: muted),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(fsar(r['gross_halalas']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Text('VAT ${fsar(r['vat_halalas'])}', style: muted)
                ]),
              ]),
              const SizedBox(height: 4),
              Text(
                  '${tr('Before tax')} ${fsar(r['net_halalas'])} · ${r['vat_treatment'] == 'standard' ? pctBp(r['vat_rate_bp']) : tr(_treat[r['vat_treatment']] ?? '')}',
                  style: muted),
            ]),
          );
        }

        Widget total(String l, num v) => Expanded(
              child: Panel(
                margin: EdgeInsets.zero,
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr(l),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  const SizedBox(height: 2),
                  Text(fsar(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))
                ]),
              ),
            );
        final buyers = <String>{
          for (final r in data)
            if (r['created_by'] != null) '${r['created_by']}'
        };
        PickOption opt(String v, String l, [String search = '']) => (value: v, label: l, sub: null, search: search);
        return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
          Text(tr('Tax Ledger'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(children: [
            total('Total Before Tax', net),
            const SizedBox(width: 8),
            total('Total Input VAT', vat),
            const SizedBox(width: 8),
            total('Total After Tax', gross)
          ]),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final p in const [
                ['today', 'Today'],
                ['yesterday', 'Yesterday'],
                ['month', 'This Month'],
                ['last-month', 'Last Month'],
                ['custom', 'Custom']
              ])
                Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoicePill(label: Text(tr(p[1])), selected: period == p[0], onSelected: (_) => setState(() => period = p[0]))),
            ]),
          ),
          if (period == 'custom') ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: DateField(label: 'From Date', value: from, onChanged: (v) => setState(() => from = v))),
              const SizedBox(width: 8),
              Expanded(child: DateField(label: 'To Date', value: to, onChanged: (v) => setState(() => to = v))),
            ]),
          ],
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: PickField(
                    small: true,
                    title: 'Select Company',
                    value: company,
                    options: [opt('', tr('All Companies')), for (final c in cos.entries) opt(c.key, c.value)],
                    onChanged: (v) => setState(() => company = v))),
            const SizedBox(width: 6),
            Expanded(
                child: PickField(
                    small: true,
                    title: 'Select Shop',
                    value: shop,
                    options: [opt('', tr('All Shops')), for (final x in widget.shops) opt('${x['id']}', '${x['name']}')],
                    onChanged: (v) => setState(() => shop = v))),
            const SizedBox(width: 6),
            Expanded(
                child: PickField(
                    small: true,
                    title: 'Select Purchaser',
                    value: buyer,
                    options: [opt('', tr('All Purchasers')), for (final b in buyers) opt(b, names[b] ?? '—')],
                    onChanged: (v) => setState(() => buyer = v))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 15), hintText: tr('Search company, VAT no., invoice')),
                    onChanged: (v) => setState(() => q = v.trim()))),
            const SizedBox(width: 6),
            ChoicePill(label: Text(tr('By company')), selected: grouped, onSelected: (v) => setState(() => grouped = v)),
            IconButton(
              tooltip: tr('Share'),
              icon: const Icon(Lucide.share2),
              onPressed: list.isEmpty
                  ? null
                  : () => showSheet(
                      context,
                      (c) => Column(mainAxisSize: MainAxisSize.min, children: [
                            ListTile(
                              leading: const Icon(Lucide.fileText),
                              title: Text(tr('Tax Ledger PDF')),
                              onTap: () {
                                Navigator.pop(c);
                                sharePdf(
                                        'tax-ledger-$f-$t.pdf',
                                        [
                                          pdfHeader('Purchase Tax Ledger', subtitle: '$f → $t'),
                                          pdfTable([
                                            'Date',
                                            'Company',
                                            'VAT No.',
                                            'Invoice',
                                            'Shop',
                                            'Before tax',
                                            'VAT',
                                            'After tax'
                                          ], [
                                            for (final r in list)
                                              [
                                                '${r['entry_date']}',
                                                '${(r['purchaser_companies'] as Map?)?['name'] ?? '—'}',
                                                '${r['supplier_vat_no'] ?? '—'}',
                                                '${r['invoice_no'] ?? '—'}',
                                                shopName(r['shop_id']),
                                                xMoney(toNum(r['net_halalas']) / 100),
                                                xMoney(toNum(r['vat_halalas']) / 100),
                                                xMoney(toNum(r['gross_halalas']) / 100)
                                              ],
                                          ], right: {
                                            5,
                                            6,
                                            7
                                          }, widths: {
                                            0: 1.2,
                                            1: 2.2,
                                            2: 1.6,
                                            3: 1.1,
                                            4: 1.3,
                                            5: 1.1,
                                            6: 1,
                                            7: 1.1
                                          }, size: 7.5),
                                          pdfSummary([
                                            ['Invoices', '${list.length}'],
                                            ['Total Before Tax', fsar(net)],
                                            ['Total Input VAT', fsar(vat)],
                                            ['Total After Tax', fsar(gross)]
                                          ]),
                                        ],
                                        landscape: true,
                                        text: 'Purchase Tax Ledger')
                                    .catchError((e) => toastError(e));
                              },
                            ),
                            ListTile(
                              leading: const Icon(Lucide.fileSpreadsheet),
                              title: Text(tr('Excel')),
                              onTap: () {
                                Navigator.pop(c);
                                shareExcel('tax-ledger-$f-$t.xlsx', {
                                  'Tax Ledger': [
                                    ['Date', 'Company', 'VAT No.', 'Invoice', 'Invoice date', 'Shop', 'Treatment', 'Before tax', 'VAT', 'After tax', 'Payment'],
                                    for (final r in list)
                                      [
                                        r['entry_date'],
                                        (r['purchaser_companies'] as Map?)?['name'],
                                        r['supplier_vat_no'],
                                        r['invoice_no'],
                                        r['invoice_date'],
                                        shopName(r['shop_id']),
                                        r['vat_treatment'],
                                        toNum(r['net_halalas']) / 100,
                                        toNum(r['vat_halalas']) / 100,
                                        toNum(r['gross_halalas']) / 100,
                                        r['payment_type']
                                      ],
                                  ],
                                }).catchError((e) => toastError(e));
                              },
                            ),
                            ListTile(
                              leading: const Icon(Lucide.fileText),
                              title: Text(tr('Share as text')),
                              onTap: () {
                                Navigator.pop(c);
                                final b = StringBuffer(
                                    '*Purchase Tax Ledger* $f → $t\nBefore tax: ${fsar(net)}\nInput VAT: ${fsar(vat)}\nAfter tax: ${fsar(gross)}\n\n');
                                for (final r in list) {
                                  b.writeln(
                                      '${r['entry_date']} · ${(r['purchaser_companies'] as Map?)?['name'] ?? '—'} · Inv ${r['invoice_no'] ?? '—'} · VAT ${fsar(r['vat_halalas'])} · ${fsar(r['gross_halalas'])}');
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
                child: Text(
                    '${(g.first['purchaser_companies'] as Map?)?['name'] ?? '—'} · ${g.length} · VAT ${fsar(g.fold<num>(0, (a, r) => a + toNum(r['vat_halalas'])))} · ${fsar(g.fold<num>(0, (a, r) => a + toNum(r['gross_halalas'])))}',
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
const _ptDocTypes = {
  'vat_certificate': 'VAT Registration Certificate',
  'cr_certificate': 'Commercial Registration Certificate',
  'supporting': 'Supporting Document'
};

class _CompanyDocs extends StatefulWidget {
  final String companyId;
  final bool canEdit;
  const _CompanyDocs({required this.companyId, required this.canEdit});
  @override
  State<_CompanyDocs> createState() => _CompanyDocsState();
}

/// As you type a name, lists existing companies whose name contains those letters (web supplier-form NameMatches).
class _NameMatches extends StatefulWidget {
  final String field;
  final TextEditingController controller;
  final String? selfId;
  const _NameMatches({required this.field, required this.controller, this.selfId});
  @override
  State<_NameMatches> createState() => _NameMatchesState();
}

class _NameMatchesState extends State<_NameMatches> {
  List<Map<String, dynamic>> found = [];
  String q = '';
  Timer? t;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    t?.cancel();
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final v = widget.controller.text.trim();
    if (v == q) return;
    q = v;
    t?.cancel();
    if (v.isEmpty) return setState(() => found = []);
    t = Timer(const Duration(milliseconds: 250), () async {
      try {
        final r = await db.rpc('company_directory', params: {'_q': v.replaceAll(RegExp(r'[%_]'), ''), '_field': widget.field});
        if (!mounted || q != v) return;
        setState(() => found = [
              for (final x in (r as List? ?? []))
                if ('${x['id']}' != widget.selfId) Map<String, dynamic>.from(x as Map)
            ]);
      } catch (e, st) {
        logError('company name matches', e, st);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (q.isEmpty || found.isEmpty) return const SizedBox.shrink();
    final exact = found.any((r) => [r['code'], r['name'], r['arabic_name']].any((v) => '${v ?? ''}'.trim().toLowerCase() == q.toLowerCase()));
    final fg = exact ? AppColors.danger : AppColors.warning;
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: fg.withValues(alpha: .06), borderRadius: BorderRadius.circular(12), border: Border.all(color: fg.withValues(alpha: .4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Text(exact ? tr('This name already exists') : '${tr('Existing companies with')} “$q”',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg))),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 160),
          child: ListView(shrinkWrap: true, children: [
            for (final r in found)
              Container(
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .7), borderRadius: BorderRadius.circular(8)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${(r['code'] ?? '').toString().trim().isNotEmpty ? r['code'] : r['name']}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      if ((r['code'] ?? '').toString().trim().isNotEmpty && r['code'] != r['name'])
                        Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  if (r['is_active'] == false) Text(tr('inactive'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}
