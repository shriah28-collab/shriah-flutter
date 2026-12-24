// Port of src/routes/_app/invoice-settings.tsx. ZATCA device onboarding (private keys, CSID) stays on the
// server/web; everything stored in invoice_settings and zatca_seller_profile is editable here.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/lucide.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../shell.dart';
import '../../ui/unsaved.dart';

const _sellerReq = [
  ['legal_name', 'Legal business name'],
  ['vat_number', 'VAT registration number'],
  ['cr_number', 'CR / registration number'],
  ['building_no', 'Building number (4 digits)'],
  ['street', 'Street'],
  ['district', 'District'],
  ['city', 'City'],
  ['postal_code', 'Postal code (5 digits)'],
  ['country', 'Country code'],
];
const _sellerOpt = [
  ['legal_name_ar', 'Arabic business name'],
  ['additional_address', 'Additional address'],
  ['phone', 'Phone'],
  ['email', 'Email'],
  ['website', 'Website'],
  ['logo_url', 'Logo image link']
];
const _a4Cols = [
  ('no', '#', false),
  ('name', 'Product / Service', true),
  ('sku', 'SKU', false),
  ('description', 'Description', false),
  ('qty', 'Quantity', true),
  ('unit', 'Unit', false),
  ('unit_price', 'Unit Price', false),
  ('discount', 'Discount', false),
  ('taxable', 'Taxable Amount', false),
  ('vat_pct', 'VAT %', false),
  ('vat', 'VAT Amount', false),
  ('total', 'Line Total', true),
];
const _am80Fields = [
  ('name', 'Product', true),
  ('sku', 'SKU', false),
  ('qty', 'Quantity', true),
  ('unit_price', 'Unit Price', false),
  ('vat', 'VAT', false),
  ('total', 'Line Total', true)
];

List<Map<String, dynamic>> _normCols(dynamic saved, List<(String, String, bool)> cat) {
  final list = <Map<String, dynamic>>[
    for (final c in (saved is List ? saved : const []))
      if (c is Map && cat.any((k) => k.$1 == c['key'])) {'key': c['key'], 'on': c['on'] == true},
  ];
  for (final k in cat) {
    if (!list.any((c) => c['key'] == k.$1)) list.add({'key': k.$1, 'on': true});
  }
  return [
    for (final c in list) {'key': c['key'], 'on': cat.firstWhere((k) => k.$1 == c['key']).$3 ? true : c['on'] == true}
  ];
}

bool isValidVat(String? v) => RegExp(r'^3\d{13}3$').hasMatch(v ?? '');

const _sections = [
  ('overview', 'Overview'),
  ('business', 'Business Information'),
  ('footer', 'Footer & Terms'),
  ('balance', 'Customer Balance'),
  ('columns', 'Invoice Columns'),
  ('numbering', 'Invoice Numbering'),
  ('tax', 'VAT & Tax'),
  ('a4', 'A4 Invoice Design'),
  ('am80', '88mm Invoice'),
  ('notes', 'Credit & Debit Notes'),
  ('payments', 'Payments & Terms'),
  ('zatca', 'ZATCA / FATOORA'),
  ('automation', 'Automation'),
  ('permissions', 'Permissions & Security'),
  ('validation', 'Validation & Readiness'),
  ('history', 'Settings History'),
];

class InvoiceSettingsScreen extends StatefulWidget {
  const InvoiceSettingsScreen({super.key});
  @override
  State<InvoiceSettingsScreen> createState() => _InvoiceSettingsScreenState();
}

class _InvoiceSettingsScreenState extends State<InvoiceSettingsScreen> {
  Map<String, dynamic>? st, seller, egs, next;
  String savedSt = '', savedSeller = '';
  Map<String, dynamic>? origSt, origSeller;
  List<Map<String, dynamic>> hist = [], last = [];
  String sec = 'overview';
  bool saving = false;
  int fk = 0;
  String? err;
  final newReason = {'credit': TextEditingController(), 'debit': TextEditingController()};

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _stable(Map? m) {
    if (m == null) return '';
    final keys = m.keys.where((k) => !['updated_at', 'updated_by', 'created_at'].contains(k)).toList()..sort();
    return jsonEncode({for (final k in keys) k: m[k]});
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        db.from('invoice_settings').select().eq('id', 1).maybeSingle(),
        db.from('zatca_seller_profile').select().eq('id', 1).maybeSingle(),
        db.from('zatca_egs').select().eq('id', 1).maybeSingle().then((x) => x, onError: (_) => null),
        db.rpc('invoice_next_numbers').then((x) => x, onError: (_) => null),
        db.from('zatca_events').select().isFilter('invoice_id', null).order('created_at', ascending: false).limit(40).then((x) => x, onError: (_) => []),
        db
            .from('zatca_invoices')
            .select('zatca_status,submitted_at')
            .inFilter('zatca_status', ['cleared', 'reported', 'failed', 'rejected'])
            .order('submitted_at', ascending: false)
            .limit(20)
            .then((x) => x, onError: (_) => []),
      ]);
      final s = Map<String, dynamic>.from((r[0] as Map?) ?? {});
      s['a4'] = Map<String, dynamic>.from((s['a4'] as Map?) ?? {});
      s['a4_columns'] = _normCols(s['a4_columns'], _a4Cols);
      s['am80_fields'] = _normCols(s['am80_fields'], _am80Fields);
      s['credit_reasons'] = List<String>.from((s['credit_reasons'] as List?) ?? []);
      s['debit_reasons'] = List<String>.from((s['debit_reasons'] as List?) ?? []);
      s['inv_prefix'] ??= 'INV-';
      s['cn_prefix'] ??= 'CN-';
      s['dn_prefix'] ??= 'DN-';
      s['number_digits'] ??= 6;
      s['payment_terms_days'] ??= 0;
      safeSet(() {
        st = s;
        seller = Map<String, dynamic>.from((r[1] as Map?) ?? {});
        egs = r[2] == null ? null : Map<String, dynamic>.from(r[2] as Map);
        final n = r[3];
        next = n is Map ? Map<String, dynamic>.from(n) : (n is List && n.isNotEmpty ? Map<String, dynamic>.from(n.first as Map) : {});
        hist = [for (final x in (r[4] as List)) Map<String, dynamic>.from(x as Map)];
        last = [for (final x in (r[5] as List)) Map<String, dynamic>.from(x as Map)];
        savedSt = _stable(st);
        savedSeller = _stable(seller);
        origSt = jsonDecode(jsonEncode(st)) as Map<String, dynamic>;
        origSeller = jsonDecode(jsonEncode(seller)) as Map<String, dynamic>;
        fk++;
      });
    } catch (e) {
      safeSet(() => err = '$e');
    }
  }

  bool get dirtySt => st != null && _stable(st) != savedSt;
  bool get dirtySeller => seller != null && _stable(seller) != savedSeller;
  bool get dirty => dirtySt || dirtySeller;

  List<String> get sellerErrors {
    final s = seller ?? {};
    String v(String k) => '${s[k] ?? ''}'.trim();
    return [
      if (v('legal_name').isEmpty) 'Legal business name is missing',
      if (!isValidVat(s['vat_number']?.toString())) 'VAT number must be 15 digits, starting and ending with 3',
      if (v('cr_number').isEmpty) 'CR / registration number is missing',
      if (!RegExp(r'^\d{4}$').hasMatch(v('building_no'))) 'Building number must be 4 digits',
      if (v('street').isEmpty) 'Street is missing',
      if (v('district').isEmpty) 'District is missing',
      if (v('city').isEmpty) 'City is missing',
      if (!RegExp(r'^\d{5}$').hasMatch(v('postal_code'))) 'Postal code must be 5 digits',
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(v('country'))) 'Country must be a 2-letter code (SA)',
    ];
  }

  bool _prefixOk(String p) => RegExp(r'^[A-Za-z0-9-]{1,10}$').hasMatch(p);
  bool get prefixErr {
    final p = ['${st!['inv_prefix']}', '${st!['cn_prefix']}', '${st!['dn_prefix']}'];
    return !p.every(_prefixOk) || p.toSet().length < 3;
  }

  String _numPreview(String p, dynamic n) =>
      '$p${st!['year_in_number'] == true ? '${DateTime.now().year}-' : ''}${'${n ?? 1}'.padLeft((st!['number_digits'] as num).toInt(), '0')}';

  bool get emailErr => '${seller!['email'] ?? ''}'.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch('${seller!['email']}');
  bool get labelErr {
    final a = '${st!['old_balance_label'] ?? ''}'.trim(), b = '${st!['outstanding_label'] ?? ''}'.trim();
    return a.isEmpty || b.isEmpty || a.length > 40 || b.length > 40;
  }

  void _setK(String k, dynamic v) => setState(() => st![k] = v);
  void _setA4(String k, dynamic v) => setState(() => (st!['a4'] as Map)[k] = v);

  Future<void> _save() async {
    if (prefixErr) return toast('Prefixes must be different and use only letters, numbers and dashes.', error: true);
    if (emailErr) return toast('Email address is not valid.', error: true);
    if (labelErr) return toast('Balance labels are required (max 40 characters).', error: true);
    if ('${st!['footer_text'] ?? ''}'.length > 1000) return toast('Footer text is too long (max 1000 characters).', error: true);
    final numberingChanged = ['inv_prefix', 'cn_prefix', 'dn_prefix', 'number_digits', 'year_in_number'].any((k) => st![k] != origSt![k]);
    if (numberingChanged &&
        !await confirm(context, 'Change invoice numbering?',
            message: 'Only future documents will use the new format. Issued documents keep their numbers.', ok: 'Save numbering')) return;
    safeSet(() => saving = true);
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      if (dirtySt) {
        final rest = {...st!}..removeWhere((k, _) => ['updated_at', 'updated_by', 'id'].contains(k));
        await db.from('invoice_settings').update({...rest, 'updated_at': now}).eq('id', 1).select().single();
      }
      if (dirtySeller) {
        final rest = {...seller!}..removeWhere((k, _) => ['updated_at', 'id'].contains(k));
        await db.from('zatca_seller_profile').update({...rest, 'updated_at': now}).eq('id', 1).select().single();
      }
      toast('Saved — new invoices and prints (A4 and 88mm by AM) use these settings now');
      await _load();
      if (mounted) UnsavedGuard.saved(context);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => saving = false);
  }

  // ---- UI helpers ----
  Widget _card(String title, List<Widget> children, {String? desc}) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr(title), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          if (desc != null)
            Padding(padding: const EdgeInsets.only(top: 2, bottom: 8), child: Text(tr(desc), style: TextStyle(fontSize: 12, color: AppColors.muted)))
          else
            const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _tag(String t) => Container(
        margin: const EdgeInsets.only(left: 4),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(4)),
        child: Text(tr(t), style: TextStyle(fontSize: 12, color: AppColors.muted)),
      );

  Widget _toggle(String label, bool v, ValueChanged<bool> on, {String tag = 'Display only'}) => Row(children: [
        Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [Text(tr(label), style: const TextStyle(fontSize: 14)), _tag(tag)])),
        Switch(value: v, onChanged: on),
      ]);

  Widget _input(String label, String value, ValueChanged<String> on, {String? tag, int lines = 1, bool error = false, TextInputType? kb, int? maxLen}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [Text(tr(label), style: TextStyle(fontSize: 12, color: AppColors.muted)), if (tag != null) _tag(tag)]),
          const SizedBox(height: 4),
          TextFormField(
            key: Key('is-$label-$fk'),
            initialValue: value,
            maxLines: lines,
            maxLength: maxLen,
            keyboardType: kb,
            decoration: InputDecoration(
                isDense: true,
                counterText: '',
                enabledBorder:
                    error ? OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.danger)) : null),
            onChanged: on,
          ),
        ]),
      );

  Widget _badge(String level, String text) {
    final c = level == 'ok'
        ? AppColors.primary
        : level == 'error'
            ? AppColors.danger
            : level == 'warn'
                ? AppColors.warning
                : AppColors.muted;
    final i = level == 'ok'
        ? Lucide.circleCheck
        : level == 'error'
            ? Lucide.circleX
            : level == 'warn'
                ? Lucide.triangleAlert
                : Lucide.info;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 12, color: c),
        const SizedBox(width: 4),
        Flexible(child: Text(tr(text), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c)))
      ]),
    );
  }

  int? get certDays {
    final x = egs?['certificate_expires_at'];
    return x == null ? null : DateTime.parse('$x').difference(DateTime.now()).inDays;
  }

  (String, String) get conn {
    if (egs == null || egs!['onboarding_status'] == 'not_configured') return ('Not configured', 'warn');
    if (egs!['last_error'] != null) return ('Connection error', 'error');
    if (egs!['onboarding_status'] == 'active') return certDays != null && certDays! < 30 ? ('Certificate expiring', 'warn') : ('Connected', 'ok');
    return ('Onboarding required', 'warn');
  }

  List<(String, String, String)> get checks {
    final se = sellerErrors;
    final active = egs?['onboarding_status'] == 'active';
    final cd = certDays;
    return [
      ('Business information', se.isEmpty ? 'ok' : 'error', se.isEmpty ? 'Complete' : '${se.length} item(s) to fix'),
      (
        'VAT number',
        isValidVat(seller!['vat_number']?.toString()) ? 'ok' : 'error',
        isValidVat(seller!['vat_number']?.toString()) ? 'Valid format' : 'Invalid'
      ),
      ('Invoice numbering', prefixErr ? 'error' : 'ok', 'Next: ${_numPreview('${st!['inv_prefix']}', next?['inv'])}'),
      ('A4 template', 'ok', 'Active, multi-page'),
      (
        'Credit notes',
        (st!['credit_reasons'] as List).isNotEmpty ? 'ok' : 'warn',
        (st!['credit_reasons'] as List).isNotEmpty ? 'Ready' : 'Add at least one reason'
      ),
      (
        'Debit notes',
        (st!['debit_reasons'] as List).isNotEmpty ? 'ok' : 'warn',
        (st!['debit_reasons'] as List).isNotEmpty ? 'Ready' : 'Add at least one reason'
      ),
      ('XML generation', se.isEmpty ? 'ok' : 'warn', se.isEmpty ? 'Ready' : 'Works, but business details are incomplete'),
      ('Digital signature / Phase 2 QR', active ? 'ok' : 'warn', active ? 'Active' : 'Needs Production CSID'),
      ('ZATCA ${egs?['environment'] ?? 'sandbox'} connection', conn.$2, conn.$1),
      (
        'Certificate',
        cd == null
            ? 'info'
            : cd < 0
                ? 'error'
                : cd < 30
                    ? 'warn'
                    : 'ok',
        cd == null
            ? 'No certificate yet'
            : cd < 0
                ? 'Expired'
                : 'Valid · $cd days left'
      ),
      (
        'Automatic submission',
        st!['auto_submit'] == true ? (active ? 'ok' : 'warn') : 'info',
        st!['auto_submit'] == true ? (active ? 'On' : "On, but ZATCA isn't connected") : 'Off — submit from each invoice'
      ),
    ];
  }

  Widget _checkList({bool prefix = false}) => Column(children: [
        for (final c in checks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Text(tr(c.$1), style: const TextStyle(fontSize: 13))),
              Flexible(
                  child: _badge(
                      c.$2,
                      prefix && c.$2 == 'error'
                          ? 'Error · ${c.$3}'
                          : prefix && c.$2 == 'warn'
                              ? 'Warning · ${c.$3}'
                              : c.$3)),
            ]),
          ),
      ]);

  List<Widget> _body() {
    final s = st!;
    switch (sec) {
      case 'overview':
        final se = sellerErrors;
        final tiles = [
          ('Invoice system', 'A4 invoice', 'ok'),
          (
            'ZATCA environment',
            egs?['environment'] == 'production'
                ? 'Production'
                : egs?['environment'] == 'simulation'
                    ? 'Simulation'
                    : 'Sandbox',
            'info'
          ),
          ('ZATCA connection', conn.$1, conn.$2),
          ('Business profile', se.isEmpty ? 'Complete' : 'Incomplete', se.isEmpty ? 'ok' : 'error'),
          ('A4 template', 'Active', 'ok'),
          ('Credit / Debit notes', 'Ready', 'ok'),
        ];
        return [
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 2.1,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final t in tiles)
                Panel(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(tr(t.$1), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    const SizedBox(height: 4),
                    _badge(t.$3, t.$2),
                  ]),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _card(
              'Default Invoice',
              [
                Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                  TextSpan(text: '${tr('Current')}: '),
                  TextSpan(
                      text: origSt!['default_format'] == 'a4' ? 'A4 Invoice' : '88mm by AM',
                      style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground)),
                ])),
                const SizedBox(height: 8),
                for (final f in const [('a4', 'A4 Invoice'), ('am80', '88mm by AM')])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InkWell(
                      key: Key('is-format-${f.$1}'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _setK('default_format', f.$1),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: s['default_format'] == f.$1 ? AppColors.primary.withValues(alpha: .1) : AppColors.card,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: s['default_format'] == f.$1 ? AppColors.primary : AppColors.border),
                        ),
                        child: Row(children: [
                          Icon(s['default_format'] == f.$1 ? Icons.radio_button_checked : Icons.radio_button_off,
                              size: 18, color: s['default_format'] == f.$1 ? AppColors.primary : AppColors.muted),
                          const SizedBox(width: 8),
                          Text(f.$2),
                        ]),
                      ),
                    ),
                  ),
              ],
              desc: 'This determines which invoice format opens from the normal Invoice / Print Invoice actions. The other format remains available manually.'),
          _card('Invoice system readiness', [_checkList()]),
        ];
      case 'business':
        final se = sellerErrors;
        return [
          _card(
              'Business & seller information',
              [
                if (se.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.danger.withValues(alpha: .4))),
                    child: Text(
                        '${tr('Business information is incomplete. Complete the required fields before issuing a compliant invoice.')}\n${se.map((e) => '• ${tr(e)}').join('\n')}',
                        style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                  ),
                Text(tr('ZATCA required information'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 6),
                for (final f in _sellerReq)
                  _input(f[1], '${seller![f[0]] ?? ''}', (v) => setState(() => seller![f[0]] = f[0] == 'country' ? v.toUpperCase() : v),
                      tag: 'Required for ZATCA'),
                const SizedBox(height: 6),
                Text(tr('Optional invoice display information'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 6),
                for (final f in _sellerOpt)
                  _input(f[1], '${seller![f[0]] ?? ''}', (v) => setState(() => seller![f[0]] = v), tag: 'Optional', error: f[0] == 'email' && emailErr),
                if ('${seller!['logo_url'] ?? ''}'.startsWith('http'))
                  Align(
                      alignment: Alignment.centerLeft, child: Image.network('${seller!['logo_url']}', height: 56, errorBuilder: (a, b, c) => const SizedBox())),
                Text(tr('Used by both the A4 invoice and 88mm by AM. Already issued A4 tax invoices keep the legal details they were issued with.'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
              desc: 'Used on every new invoice and in the ZATCA XML. Already issued invoices keep the details they were issued with.'),
        ];
      case 'numbering':
        return [
          _card(
              'Invoice numbering',
              [
                for (final p in const [
                  ('inv_prefix', 'Invoice prefix', 'inv'),
                  ('cn_prefix', 'Credit note prefix', 'cn'),
                  ('dn_prefix', 'Debit note prefix', 'dn')
                ]) ...[
                  _input(p.$2, '${s[p.$1]}', (v) => _setK(p.$1, v.toUpperCase()), error: !_prefixOk('${s[p.$1]}'), maxLen: 10),
                  Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('${tr('Next')}: ${_numPreview('${s[p.$1]}', next?[p.$3])}', style: TextStyle(fontSize: 12, color: AppColors.muted))),
                ],
                _input('Number of digits', '${s['number_digits']}', (v) => _setK('number_digits', ((int.tryParse(v) ?? 6).clamp(4, 10))),
                    kb: TextInputType.number),
                _toggle('Add year (e.g. INV-2026-000001)', s['year_in_number'] == true, (v) => _setK('year_in_number', v), tag: 'Optional'),
                if (prefixErr)
                  Text(tr('Prefixes must be different and use only letters, numbers and dashes (max 10).'),
                      style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                Text(tr('Changes apply to future documents only. Numbers keep counting up and are never reused.'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
              desc: "Human-readable numbers only. The technical counter, UUID and hash chain are controlled by the system and can't be edited or reset."),
        ];
      case 'tax':
        return [
          _card(
              'VAT & tax',
              [
                for (final r in const [
                  ('Price entry', 'Tax inclusive (wholesale prices include VAT)'),
                  ('VAT category', 'Standard rated (S)'),
                  ('VAT rate', '15%'),
                  ('Rounding', 'Halala-exact; VAT = 15% of taxable total')
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Text(tr(r.$1))),
                      Expanded(child: Text(tr(r.$2), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700)))
                    ]),
                  ),
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                      tr("Zero-rated, exempt and out-of-scope sales aren't supported yet: wholesale products don't have their own VAT category. These settings are shown for reference and can't be changed here, so invoices, notes and XML can never calculate differently."),
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ),
              ],
              desc: 'All amounts come from one calculation used by the A4 invoice, notes and XML.'),
        ];
      case 'a4':
        final a4 = s['a4'] as Map;
        return [
          _card(
              'A4 invoice design',
              [
                Text(tr('Branding & seller'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                _toggle('Show company logo', a4['show_logo'] == true, (v) => _setA4('show_logo', v)),
                _toggle('Show Arabic business name', a4['show_name_ar'] == true, (v) => _setA4('show_name_ar', v)),
                Text(tr('Contact details, footer and product columns are set in Footer & Terms and Invoice Columns (shared with 88mm by AM).'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [Text(tr('QR code position')), _tag('Display only')])),
                  SizedBox(
                      width: 130,
                      child: SegmentTabs(items: [
                        ['left', 'Left'],
                        ['right', 'Right']
                      ], value: '${a4['qr_position'] ?? 'right'}', onChanged: (v) => _setA4('qr_position', v))),
                ]),
              ],
              desc: 'Changes how the A4 page looks for new documents. They never change amounts, the QR code or the XML.'),
          _card('Long invoices', [
            Text(
                tr('Always on: long invoices continue onto page 2, 3 and so on at normal size, with the table header repeated, "Page X of Y" at the bottom and totals kept together. This can\'t be turned off.'),
                style: const TextStyle(fontSize: 13)),
          ]),
        ];
      case 'am80':
        return [
          _card(
              '88mm by AM',
              [
                for (final l in const [
                  'Business name, Arabic name, address, phone, VAT and CR come from Business Information.',
                  'Footer text, contact lines, bank, terms, signature and stamp come from Footer & Terms.',
                  'Previous balance / total outstanding follow Customer Balance.',
                  'Which product details show is set under Invoice Columns → 88mm by AM Fields.',
                  'Subtotal, VAT and total use the same calculation as the A4 invoice and the ZATCA XML.',
                ])
                  Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• ${tr(l)}', style: const TextStyle(fontSize: 13))),
              ],
              desc: 'Your existing 88mm by AM receipt — same layout, now reading the shared settings.'),
        ];
      case 'footer':
        final on = s['show_footer'] == true;
        return [
          _card(
              'Footer & Terms',
              [
                _toggle('Show footer', on, (v) => _setK('show_footer', v)),
                Opacity(
                  opacity: on ? 1 : .5,
                  child: IgnorePointer(
                    ignoring: !on,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _input('Footer text', '${s['footer_text'] ?? ''}', (v) => _setK('footer_text', v), tag: 'Display only', lines: 3, maxLen: 1000),
                      for (final f in const [
                        ('footer_show_phone', 'Show phone'),
                        ('footer_show_email', 'Show email'),
                        ('footer_show_website', 'Show website'),
                        ('footer_show_instructions', 'Show payment instructions'),
                        ('footer_show_bank', 'Show bank information'),
                        ('footer_show_terms', 'Show terms & conditions'),
                        ('footer_show_signature', 'Signature area'),
                        ('footer_show_stamp', 'Stamp area'),
                      ])
                        _toggle(f.$2, s[f.$1] == true, (v) => _setK(f.$1, v)),
                      const SizedBox(height: 6),
                      _input('Terms & conditions', '${s['default_terms'] ?? ''}', (v) => _setK('default_terms', v), tag: 'Optional', lines: 3),
                      _input('Payment instructions', '${s['payment_instructions'] ?? ''}', (v) => _setK('payment_instructions', v), tag: 'Optional', lines: 3),
                      Text(tr('Bank details are under Payments & Terms. Phone / email / website come from Business Information.'),
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                ),
              ],
              desc: 'Shared content. A4 and 88mm by AM each lay it out to fit their size.'),
        ];
      case 'balance':
        return [
          _card(
              'Customer Balance',
              [
                _toggle('Show previous balance', s['show_old_balance'] == true, (v) => _setK('show_old_balance', v)),
                _toggle('Show total outstanding', s['show_total_outstanding'] == true, (v) => _setK('show_total_outstanding', v)),
                const SizedBox(height: 6),
                _input('Balance label', '${s['old_balance_label'] ?? ''}', (v) => _setK('old_balance_label', v),
                    error: '${s['old_balance_label'] ?? ''}'.trim().isEmpty, maxLen: 40),
                _input('Total outstanding label', '${s['outstanding_label'] ?? ''}', (v) => _setK('outstanding_label', v),
                    error: '${s['outstanding_label'] ?? ''}'.trim().isEmpty, maxLen: 40),
                Opacity(
                  opacity: s['show_old_balance'] == true ? 1 : .5,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                    child: DefaultTextStyle(
                      style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: AppColors.foreground),
                      child: Column(children: [
                        Row(children: [Expanded(child: Text('${s['old_balance_label'] ?? ''}')), const Text('SAR 500.00')]),
                        Row(children: [Expanded(child: Text(tr('Current Invoice'))), const Text('SAR 250.00')]),
                        if (s['show_total_outstanding'] == true)
                          Row(children: [
                            Expanded(child: Text('${s['outstanding_label'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                            const Text('SAR 750.00', style: TextStyle(fontWeight: FontWeight.w700))
                          ]),
                        const Divider(),
                        Row(children: [
                          Expanded(child: Text(tr('Tax invoice total (ZATCA)'), style: const TextStyle(fontSize: 12))),
                          const Text('SAR 250.00', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700))
                        ]),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                    tr('The balance comes from the customer ledger (opening balance, sales, payments, returns and adjustments) — the same figure shown in customer due.'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
              desc: 'Previous Balance is shown for account information only and is not included in current invoice VAT/ZATCA totals.'),
        ];
      case 'columns':
        Widget colCard(String k, String title, List<(String, String, bool)> cat, String desc) {
          final cols = (s[k] as List).cast<Map<String, dynamic>>();
          return _card(
              title,
              [
                for (var i = 0; i < cols.length; i++)
                  () {
                    final def = cat.firstWhere((x) => x.$1 == cols[i]['key']);
                    return Container(
                      decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: AppColors.border))),
                      child: Row(children: [
                        Expanded(
                          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                            Text(tr(def.$2), style: const TextStyle(fontSize: 14)),
                            if (def.$3)
                              Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(4)),
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    Icon(Lucide.lock, size: 10, color: AppColors.muted),
                                    const SizedBox(width: 2),
                                    Text(tr('Required'), style: TextStyle(fontSize: 12, color: AppColors.muted))
                                  ])),
                          ]),
                        ),
                        if (k == 'a4_columns') ...[
                          IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: tr('Move up'),
                              icon: const Icon(Lucide.arrowUp, size: 16),
                              onPressed: i == 0 ? null : () => setState(() => cols.insert(i - 1, cols.removeAt(i)))),
                          IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: tr('Move down'),
                              icon: const Icon(Lucide.arrowDown, size: 16),
                              onPressed: i == cols.length - 1 ? null : () => setState(() => cols.insert(i + 1, cols.removeAt(i)))),
                        ],
                        Switch(value: cols[i]['on'] == true, onChanged: def.$3 ? null : (v) => setState(() => cols[i]['on'] = v)),
                      ]),
                    );
                  }(),
                if (k == 'a4_columns') ...[
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Container(
                      decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(8)),
                      child: Row(children: [
                        for (final c in cols.where((c) => c['on'] == true))
                          Container(
                              color: AppColors.soft,
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              child: Text(tr(cat.firstWhere((x) => x.$1 == c['key']).$2), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                      ]),
                    ),
                  ),
                ],
              ],
              desc: desc);
        }
        return [
          colCard('a4_columns', 'A4 Product Columns', _a4Cols, 'Turn columns on/off and set their order. Hidden columns stay in the invoice data and XML.'),
          colCard('am80_fields', '88mm by AM Fields', _am80Fields, '88mm stays a compact stacked receipt; these choose which details show.'),
        ];
      case 'notes':
        return [
          _card(
              'Credit & debit notes',
              [
                _toggle('Allow partial credit (some lines or quantities)', s['allow_partial_credit'] == true, (v) => _setK('allow_partial_credit', v),
                    tag: 'Optional'),
                for (final k in const ['credit', 'debit']) ...[
                  const SizedBox(height: 10),
                  Text(tr(k == 'credit' ? 'Credit note reasons' : 'Debit note reasons'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final r in (s['${k}_reasons'] as List<String>))
                      InputChip(
                          label: Text(r, style: const TextStyle(fontSize: 12)), onDeleted: () => setState(() => (s['${k}_reasons'] as List<String>).remove(r))),
                  ]),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: TextField(controller: newReason[k], decoration: InputDecoration(isDense: true, hintText: tr('New reason')))),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: () {
                        final v = newReason[k]!.text.trim();
                        final list = s['${k}_reasons'] as List<String>;
                        if (v.isNotEmpty && !list.contains(v)) setState(() => list.add(v));
                        newReason[k]!.clear();
                      },
                      child: Text(tr('Add')),
                    ),
                  ]),
                  Text(tr('"Other" with a written explanation is always available.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ],
              desc:
                  "Numbers: ${_numPreview('${s['cn_prefix']}', next?['cn'])} / ${_numPreview('${s['dn_prefix']}', next?['dn'])} (change in Invoice Numbering). Issued notes can't be edited or deleted."),
        ];
      case 'payments':
        return [
          _card(
              'Payments & terms',
              [
                Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [Text(tr('Default payment terms'), style: TextStyle(fontSize: 12, color: AppColors.muted)), _tag('Display only')]),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  for (final d in const [(0, 'Due immediately'), (7, '7 days'), (15, '15 days'), (30, '30 days')])
                    ChoicePill(
                        label: Text(tr(d.$2)),
                        selected: s['payment_terms_days'] == d.$1,
                        onSelected: (_) => setState(() {
                              s['payment_terms_days'] = d.$1;
                              fk++;
                            })),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      key: Key('is-terms-$fk'),
                      initialValue: '${s['payment_terms_days']}',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(isDense: true),
                      onChanged: (v) => _setK('payment_terms_days', (int.tryParse(v) ?? 0).clamp(0, 365)),
                    ),
                  ),
                ]),
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(tr('Payment method comes from each sale.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
                _input('Bank name', '${s['bank_name'] ?? ''}', (v) => _setK('bank_name', v), tag: 'Optional'),
                _input('Account name', '${s['bank_account_name'] ?? ''}', (v) => _setK('bank_account_name', v), tag: 'Optional'),
                _input('IBAN', '${s['iban'] ?? ''}', (v) => _setK('iban', v.toUpperCase().replaceAll(RegExp(r'\s'), '')), tag: 'Optional'),
                _input('Payment instructions', '${s['payment_instructions'] ?? ''}', (v) => _setK('payment_instructions', v), tag: 'Optional', lines: 3),
                _input('Default invoice note', '${s['default_note'] ?? ''}', (v) => _setK('default_note', v), tag: 'Optional', lines: 3),
                _input('Default terms & conditions', '${s['default_terms'] ?? ''}', (v) => _setK('default_terms', v), tag: 'Optional', lines: 3),
              ],
              desc:
                  "Defaults copied onto new invoices. Changing them later doesn't change issued invoices. Payment status and ZATCA status are separate — paying never marks an invoice as cleared."),
        ];
      case 'zatca':
        String lastOk(String st) {
          final x = last.where((e) => e['zatca_status'] == st).firstOrNull?['submitted_at'];
          return x == null ? '—' : fmtDateTime(x);
        }
        return [
          _card('Submission behaviour', [
            Text('• ${tr('Standard tax invoices & their notes: ZATCA Clearance — must be cleared before they count as issued to the customer.')}',
                style: const TextStyle(fontSize: 13)),
            Text('• ${tr('Simplified tax invoices & their notes: ZATCA Reporting — reported after issue.')}', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text(tr('Last successful clearance'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
              Text(lastOk('cleared'), style: const TextStyle(fontSize: 12))
            ]),
            Row(children: [
              Expanded(child: Text(tr('Last successful reporting'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
              Text(lastOk('reported'), style: const TextStyle(fontSize: 12))
            ]),
          ]),
          _card('ZATCA connection', [
            Row(children: [
              Expanded(child: Text(tr('Environment'))),
              _badge(
                  'info',
                  egs?['environment'] == 'production'
                      ? 'Production'
                      : egs?['environment'] == 'simulation'
                          ? 'Simulation'
                          : 'Sandbox')
            ]),
            const SizedBox(height: 6),
            Row(children: [Expanded(child: Text(tr('Connection'))), _badge(conn.$2, conn.$1)]),
            if (egs?['last_error'] != null)
              Padding(
                  padding: const EdgeInsets.only(top: 6), child: Text('${egs!['last_error']}', style: const TextStyle(fontSize: 12, color: AppColors.danger))),
            const SizedBox(height: 10),
            Text(tr('Device onboarding (OTP, CSID and private key) is done on the server for security — open it in the web app.'),
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse('https://shriah.shop/invoice-settings'), mode: LaunchMode.externalApplication),
              icon: const Icon(Lucide.externalLink, size: 16),
              label: Text(tr('Open ZATCA setup in web app')),
            ),
          ]),
        ];
      case 'automation':
        return [
          _card(
              'Automation',
              [
                _toggle('Automatic ZATCA submission after issuing', s['auto_submit'] == true, (v) => _setK('auto_submit', v), tag: 'Optional'),
                Text(
                    tr('Off: the file is generated, and you send it with "Generate / Submit" on the invoice. Only works once ZATCA is connected. Failed sends are not retried automatically — you retry from the invoice, so nothing is sent twice.'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
                _toggle('Show failed / rejected submissions on this page', s['failure_alert'] == true, (v) => _setK('failure_alert', v), tag: 'Optional'),
                _toggle('Certificate expiry warning (30 days before)', s['cert_expiry_warning'] == true, (v) => _setK('cert_expiry_warning', v),
                    tag: 'Optional'),
                Text(tr('Invoice date is always the moment you issue it; the supply date is the sale date.'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
              desc: 'Automation never edits, deletes or re-numbers an issued document, and never hides ZATCA errors.'),
        ];
      case 'permissions':
        return [
          _card('Permissions & security', [
            for (final l in const [
              'Issue invoices, print, download XML and create credit/debit notes: staff who can open Wholesale sales.',
              'Invoice Settings and business details: admins, and users given "Manage Invoice Settings" in Rules & Permission. Everyone else only uses the settings when printing.',
              'Private key and ZATCA secrets: kept on the server, never shown or sent to the browser.',
              "Issued documents, the counter and the hash chain: can't be edited, reset or deleted by anyone.",
            ])
              Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• ${tr(l)}', style: const TextStyle(fontSize: 13))),
            const SizedBox(height: 6),
            OutlinedButton(onPressed: () => goRoute(context, 'rules-by-ahsan'), child: Text(tr('Manage in Rules & Permission'))),
          ]),
        ];
      case 'validation':
        final se = sellerErrors;
        return [
          _card('Validation & readiness', [
            _checkList(prefix: true),
            if (se.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(se.map((e) => '• ${tr(e)}').join('\n'), style: const TextStyle(fontSize: 12, color: AppColors.danger))),
            if (s['failure_alert'] == true && last.any((x) => ['failed', 'rejected'].contains(x['zatca_status'])))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(tr('Some recent documents failed or were rejected by ZATCA. Open them from Wholesale sales to see why and retry.'),
                    style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              ),
            const SizedBox(height: 8),
            Text(tr('Errors must be fixed before issuing compliant invoices. Warnings can wait but need attention.'),
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ];
      case 'history':
        return [
          _card(
              'Settings history',
              [
                if (hist.isEmpty) Text(tr('No changes yet.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                for (final h in hist)
                  () {
                    final det = (h['detail'] as Map?) ?? {};
                    final o = (det['old'] as Map?) ?? {}, n = (det['new'] as Map?) ?? {};
                    final changed = n.keys.where((k) => jsonEncode(o[k]) != jsonEncode(n[k]) && k != 'updated_by').toList();
                    final summary = det['summary'] is List && (det['summary'] as List).isNotEmpty
                        ? (det['summary'] as List).join(' · ')
                        : '${h['event'] ?? ''}'.replaceAll('_', ' ');
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12), children: [
                        TextSpan(text: '${fmtDateTime(h['created_at'])} · ', style: TextStyle(color: AppColors.muted)),
                        TextSpan(text: summary, style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (changed.isNotEmpty) TextSpan(text: ' — ${changed.take(6).join(', ')}', style: TextStyle(color: AppColors.muted)),
                      ])),
                    );
                  }(),
              ],
              desc: 'Who changed what. Secrets are never recorded.'),
        ];
    }
    return [];
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!(a.isAdmin || a.hasPage('invoice-settings'))) {
      return EmptyState("You don't have permission to manage Invoice Settings. Ask an admin to grant \"Manage Invoice Settings\" in Rules & Permission.");
    }
    if (err != null && st == null) return ErrorView(err!, onRetry: _load);
    if (st == null || seller == null) return const Loading();
    return Stack(children: [
      Column(children: [
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), children: [
            for (final s in _sections)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoicePill(key: Key('is-sec-${s.$1}'), label: Text(tr(s.$2)), selected: sec == s.$1, onSelected: (_) => setState(() => sec = s.$1)),
              ),
          ]),
        ),
        Expanded(child: ListView(key: ValueKey('is-$sec-$fk'), padding: const EdgeInsets.fromLTRB(14, 8, 14, 100), children: _body())),
      ]),
      if (dirty)
        Positioned(
          left: 14,
          right: 14,
          bottom: 12,
          child: Row(children: [
            SizedBox(
              height: 48,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(backgroundColor: AppColors.card),
                onPressed: saving
                    ? null
                    : () => setState(() {
                          st = jsonDecode(jsonEncode(origSt)) as Map<String, dynamic>;
                          st!['credit_reasons'] = List<String>.from(st!['credit_reasons'] as List);
                          st!['debit_reasons'] = List<String>.from(st!['debit_reasons'] as List);
                          st!['a4_columns'] = [for (final c in st!['a4_columns'] as List) Map<String, dynamic>.from(c as Map)];
                          st!['am80_fields'] = [for (final c in st!['am80_fields'] as List) Map<String, dynamic>.from(c as Map)];
                          seller = jsonDecode(jsonEncode(origSeller)) as Map<String, dynamic>;
                          fk++;
                        }),
                child: Text(tr('Reset')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
                child: GradientButton(tr(saving ? 'Saving…' : 'Save changes'),
                    key: const Key('is-save'), icon: Lucide.save, height: 48, onPressed: saving ? null : _save)),
          ]),
        ),
    ]);
  }
}
