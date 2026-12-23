part of 'purchase_tax_screen.dart';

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
              child: const Icon(Lucide.store),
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
            TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search name, VAT, CR, mobile')), onChanged: (v) => setState(() => q = v.trim())),
            Wrap(spacing: 6, children: [for (final s in const [['active', 'Active'], ['inactive', 'Inactive'], ['all', 'All']]) ChoicePill(label: Text(tr(s[1])), selected: status == s[0], onSelected: (_) => setState(() => status = s[0]))]),
            if (list.isEmpty) EmptyState('No companies'),
            for (final c in list)
              ListTile(
                leading: CircleAvatar(child: Text(_initials(c), style: const TextStyle(fontSize: 11))),
                title: Text('${c['name']}', style: TextStyle(color: c['is_active'] == false ? AppColors.muted : null)),
                subtitle: Text([if (c['vat_number'] != null) 'VAT ${c['vat_number']}', c['mobile_number'] ?? c['phone'], c['city']].where((x) => x != null).join(' · ')),
                trailing: c['verification_status'] == 'manually_verified' ? const Icon(Lucide.badgeCheck, color: AppColors.success, size: 18) : null,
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
              icon: const Icon(Lucide.pencil, size: 16),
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
  final r = await pushSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, set) {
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
        appBar: SheetBar(title: Text(tr(row == null ? 'Add Company' : 'Edit Company'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          Labeled(tr('Company Type'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, initialValue: type, decoration: InputDecoration(), items: [for (final x in supplierTypes.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))], onChanged: (v) => set(() => type = v ?? type))),
          Labeled(tr('VAT Status'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, initialValue: vatStatus, decoration: InputDecoration(), items: [for (final x in vatStatuses.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))], onChanged: (v) => set(() => vatStatus = v ?? vatStatus))),
          for (final f in fields) ...[
            Labeled(tr(f[1]), child: TextField(key: Key('co-${f[0]}'), controller: ctl[f[0]], decoration: InputDecoration())),
            if (const {'code': 'code', 'legal_name': 'name', 'arabic_name': 'arabic_name'}[f[0]] case final field?)
              _NameMatches(field: field, controller: ctl[f[0]]!, selfId: row?['id']?.toString()),
          ],
          Labeled(tr('Verification'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, initialValue: verif, decoration: InputDecoration(), items: [for (final x in verificationStatuses.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))], onChanged: (v) => set(() => verif = v ?? verif))),
          if (row == null) SwitchListTile(title: Text(tr('Active')), value: active, onChanged: (v) => set(() => active = v)),
          if (row != null && needsReason) Labeled(tr('Reason for this edit *'), child: TextField(controller: reason, decoration: InputDecoration())),
          const SizedBox(height: 12),
          FilledButton(key: const Key('co-save'), onPressed: save, child: Text(tr('Save'))),
        ]),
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
              ChoicePill(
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
            Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search company, VAT no., invoice')), onChanged: (v) => setState(() => q = v.trim()))),
            ChoicePill(label: Text(tr('By company')), selected: grouped, onSelected: (v) => setState(() => grouped = v)),
            IconButton(
              icon: const Icon(Lucide.share2),
              onPressed: list.isEmpty
                  ? null
                  : () => showSheet(context, (c) => Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(
                          leading: const Icon(Lucide.fileText),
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
                          leading: const Icon(Lucide.fileSpreadsheet),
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
                          leading: const Icon(Lucide.fileText),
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
        setState(() => found = [for (final x in (r as List? ?? [])) if ('${x['id']}' != widget.selfId) Map<String, dynamic>.from(x as Map)]);
      } catch (e, st) {
        logError('company name matches', e, st);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (q.isEmpty || found.isEmpty) return const SizedBox.shrink();
    final exact = found.any((r) => [r['code'], r['name'], r['arabic_name']].any((v) => '${v ?? ''}'.trim().toLowerCase() == q.toLowerCase()));
    final fg = exact ? AppColors.danger : const Color(0xFFB45309);
    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: fg.withValues(alpha: .06), borderRadius: BorderRadius.circular(12), border: Border.all(color: fg.withValues(alpha: .4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 4), child: Text(exact ? tr('This name already exists') : '${tr('Existing companies with')} “$q”', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg))),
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
                      Text('${(r['code'] ?? '').toString().trim().isNotEmpty ? r['code'] : r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      if ((r['code'] ?? '').toString().trim().isNotEmpty && r['code'] != r['name']) Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                    ]),
                  ),
                  if (r['is_active'] == false) Text(tr('inactive'), style: TextStyle(fontSize: 10, color: AppColors.muted)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}
