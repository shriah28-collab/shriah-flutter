part of 'purchase_tax_screen.dart';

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
                                          pdfHeader('Purchase Tax Ledger', subtitle: fmtRange(f, t)),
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
                                    '*Purchase Tax Ledger* ${fmtRange(f, t)}\nBefore tax: ${fsar(net)}\nInput VAT: ${fsar(vat)}\nAfter tax: ${fsar(gross)}\n\n');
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
