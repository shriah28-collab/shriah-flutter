part of 'shop_management_screen.dart';

class _Cashiers extends StatefulWidget {
  final String shopId, shopName;
  const _Cashiers({super.key, required this.shopId, required this.shopName});
  @override
  State<_Cashiers> createState() => _CashiersState();
}

class _CashiersState extends State<_Cashiers> {
  List<Map<String, dynamic>>? list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = rows(await db.from('cashiers').select('id,name,shop_id').eq('shop_id', widget.shopId).eq('is_deleted', false).order('name'));
      if (mounted) setState(() => list = r);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _edit([Map<String, dynamic>? c]) async {
    final ctl = TextEditingController(text: '${c?['name'] ?? ''}');
    Future<void> save(BuildContext popup) async {
      final nm = ctl.text.trim();
      if (nm.isEmpty) return toast("Enter the cashier's name", error: true);
      if ((list ?? []).any((x) => x['id'] != c?['id'] && _norm(x['name']) == nm.toLowerCase())) {
        return toast('This shop already has a cashier with this name', error: true);
      }
      try {
        if (c == null) {
          await db.from('cashiers').insert({'name': nm, 'shop_id': widget.shopId, 'created_by': AppSession.instance.user!.id});
        } else {
          await mustChange(db.from('cashiers').update({'name': nm}).eq('id', c['id']));
        }
        toast(c == null ? 'Cashier added' : 'Cashier updated');
        if (popup.mounted) Navigator.pop(popup);
        await _load();
      } catch (e) {
        showActionError(e);
      }
    }

    await showSheet<void>(
      context,
      (p) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PopupTitle('${tr(c == null ? 'New cashier' : 'Edit cashier')} · ${widget.shopName}'),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.paddingOf(p).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
                key: const Key('cashier-name'),
                controller: ctl,
                autofocus: true,
                decoration: InputDecoration(hintText: tr('Cashier name')),
                onSubmitted: (_) => save(p)),
            const SizedBox(height: 14),
            FilledButton(key: const Key('cashier-save'), onPressed: () => save(p), child: Text(tr('Save'))),
          ]),
        ),
      ]),
    );
  }

  Future<void> _remove(Map<String, dynamic> c) async {
    if (!await confirm(context, '${tr('Remove cashier')} "${c['name']}"?',
        message: 'Their past entries stay intact. You can restore the cashier from the Recycle Bin.', ok: 'Move to Bin')) {
      return;
    }
    try {
      await softDelete('cashiers', '${c['id']}');
      toast('Moved to Recycle Bin');
      await _load();
    } catch (e) {
      showActionError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = list;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration:
          BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border.withValues(alpha: .8))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Lucide.userRound, size: 14, color: AppColors.muted),
          const SizedBox(width: 6),
          Expanded(
              child: Text('${tr('Cashiers')} (${l?.length ?? 0})'.toUpperCase(),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .5, color: AppColors.muted))),
          OutlinedButton.icon(
            key: const Key('cashier-add'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 11), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            onPressed: _edit,
            icon: const Icon(Lucide.plus, size: 14),
            label: Text(tr('Add cashier'), style: const TextStyle(fontSize: 13)),
          ),
        ]),
        const SizedBox(height: 8),
        if (l == null)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tr('Loading…'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)))
        else if (l.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
            child:
                Text('${tr('No cashiers yet for')} ${widget.shopName}.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          )
        else
          for (final (i, c) in l.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border.withValues(alpha: .6)),
            Row(children: [
              InitialCircle('${c['name']}', size: 28),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
              IconButton(visualDensity: VisualDensity.compact, tooltip: tr('Edit'), icon: const Icon(Lucide.pencil, size: 15), onPressed: () => _edit(c)),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr('Remove'),
                  icon: const Icon(Lucide.trash2, size: 15, color: AppColors.danger),
                  onPressed: () => _remove(c)),
            ]),
          ],
      ]),
    );
  }
}

class _DeliveryMen extends StatefulWidget {
  final String shopId;
  const _DeliveryMen({super.key, required this.shopId});
  @override
  State<_DeliveryMen> createState() => _DeliveryMenState();
}

class _DeliveryMenState extends State<_DeliveryMen> {
  final name = TextEditingController();
  List<Map<String, dynamic>> men = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    name.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = rows(await db.from('shop_delivery_men').select().eq('shop_id', widget.shopId).eq('active', true).order('name'));
      if (mounted) setState(() => men = r);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
      await _load();
    } catch (e) {
      '$e'.contains('duplicate') ? toast('This name is already added', error: true) : toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  void _add() {
    final n = name.text.trim();
    if (n.isEmpty || busy) return;
    _run(() async {
      await db.from('shop_delivery_men').insert({'shop_id': widget.shopId, 'name': n});
      name.clear();
    });
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppColors.soft.withValues(alpha: .2),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border.withValues(alpha: .8))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Lucide.bike, size: 14, color: AppColors.muted),
            const SizedBox(width: 6),
            Text(tr('Delivery Men').toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .5, color: AppColors.muted)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (men.isEmpty) Text(tr('No delivery men yet'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            for (final m in men)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
                decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text('${m['name']}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary))),
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: busy ? null : () => _run(() => mustChange(db.from('shop_delivery_men').update({'active': false}).eq('id', m['id']))),
                    child: Padding(padding: const EdgeInsets.all(5), child: Icon(Lucide.x, size: 14, color: AppColors.primary)),
                  ),
                ]),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: name, decoration: InputDecoration(hintText: tr('Delivery man name')), onSubmitted: (_) => _add())),
            const SizedBox(width: 8),
            FilledButton.icon(onPressed: busy || name.text.trim().isEmpty ? null : _add, icon: const Icon(Lucide.plus, size: 16), label: Text(tr('Add'))),
          ]),
        ]),
      );
}

/// Add / edit form (shop-form-dialog.tsx). [all] is used to warn about a possible duplicate shop.
Future<bool> shopForm(BuildContext context, {Map<String, dynamic>? shop, List<Map<String, dynamic>> all = const []}) async =>
    await showSheet<bool>(context, (_) => _ShopForm(shop: shop, all: all), drag: false) == true;

/// One field of the shop form.
typedef _F = (String key, String label, String hint, int lines);

const _sections = <(String, String, String, IconData, List<_F>)>[
  (
    'identity',
    'Shop Identity',
    'Names, logo and status',
    Lucide.store,
    [
      ('name_en', 'Shop English Name', 'Optional English name', 1),
      ('name_ar', 'Shop Arabic Name', 'الاسم بالعربية (اختياري)', 1),
      ('legal_name', 'Legal Business Name (English)', 'Optional registered name', 1),
      ('legal_name_ar', 'Legal Business Name (Arabic)', 'الاسم القانوني بالعربية', 1),
      ('display_name', 'App Display Name', 'Optional short name shown in the app', 1),
    ]
  ),
  (
    'legal',
    'Legal & Registration',
    'VAT, CR and official numbers',
    Lucide.badgeCheck,
    [
      ('vat_number', 'VAT Registration Number', '15-digit VAT number', 1),
      ('cr_number', 'Commercial Registration (CR)', '10-digit CR number', 1),
      ('license_number', 'Business License Number', 'Optional', 1),
      ('unified_number', 'Unified National Number', 'Optional', 1),
      ('reg_identifier', 'Additional Registration Identifier', 'Optional', 1),
      ('reg_expiry', 'Registration Expiry Date', '', 1),
    ]
  ),
  (
    'contact',
    'Contact Information',
    'Phone, WhatsApp, email and website',
    Lucide.contact,
    [
      ('mobile', 'Primary Mobile Number', '+966 5x xxx xxxx', 1),
      ('alt_mobile', 'Alternative Mobile Number', 'Optional', 1),
      ('landline', 'Landline Number', 'Optional', 1),
      ('whatsapp', 'WhatsApp Number', 'Optional', 1),
      ('email', 'Email Address', 'Optional', 1),
      ('website', 'Website URL', 'https://example.com', 1),
    ]
  ),
  (
    'address',
    'National Address',
    'Location and street details',
    Lucide.mapPin,
    [
      ('country', 'Country', '', 1),
      ('region', 'Region / Province', '', 1),
      ('city', 'City', '', 1),
      ('district', 'District', 'Optional', 1),
      ('street_en', 'Street Name (English)', 'Optional', 1),
      ('street_ar', 'Street Name (Arabic)', 'اسم الشارع', 1),
      ('building_number', 'Building Number', 'Optional', 1),
      ('additional_number', 'Additional Number', 'Optional', 1),
      ('postal_code', 'Postal Code', 'Optional', 1),
      ('short_address', 'Short National Address', 'e.g. RARA1234', 1),
      ('address', 'Full Address (English)', 'Street, building, landmark…', 2),
      ('address_ar', 'Full Address (Arabic)', 'العنوان الكامل بالعربية', 2),
    ]
  ),
  (
    'branding',
    'Branding & Invoice',
    'Optional invoice display overrides',
    Lucide.fileText,
    [
      ('invoice_name_en', 'Invoice Display Name (English)', 'Defaults to shop name', 1),
      ('invoice_name_ar', 'Invoice Display Name (Arabic)', 'اسم الفاتورة بالعربية', 1),
      ('invoice_contact', 'Invoice Contact Number', 'Defaults to shop mobile', 1),
      ('invoice_address_en', 'Invoice Address (English)', 'Defaults to shop address', 2),
      ('invoice_address_ar', 'Invoice Address (Arabic)', 'عنوان الفاتورة بالعربية', 2),
      ('invoice_notes', 'Additional Invoice Notes', 'Optional notes shown on invoices', 2),
    ]
  ),
  (
    'additional',
    'Additional Details',
    'Notes and record information',
    Lucide.info,
    [
      ('description', 'Shop Description', 'Optional description', 2),
      ('internal_notes', 'Internal Notes', 'Internal only — never shown to customers', 2),
    ]
  ),
];
const _errorSection = {'name': 'identity', 'vat_number': 'legal', 'cr_number': 'legal', 'email': 'contact', 'website': 'contact'};
const _numeric = {'vat_number', 'cr_number', 'unified_number', 'building_number', 'additional_number', 'postal_code'};
const _phones = {'mobile', 'alt_mobile', 'landline', 'whatsapp', 'invoice_contact'};

String _digits(dynamic v) => '${v ?? ''}'.replaceAll(RegExp(r'\D'), '');

/// Numbers are stored with or without the country code: compare the last 9 digits.
String _localPhone(dynamic v) {
  final d = _digits(v);
  return d.length >= 9 ? d.substring(d.length - 9) : d;
}

/// Same reasons as findDuplicateShops (src/lib/shops.ts).
List<(Map<String, dynamic>, List<String>)> findDuplicateShops(List<Map<String, dynamic>> shops, String Function(String) v, Object? excludeId) {
  final names = [v('name'), v('name_en'), v('name_ar')].map(_norm).where((x) => x.isNotEmpty).toSet();
  final vat = _digits(v('vat_number')), cr = _norm(v('cr_number')), mobile = _localPhone(v('mobile'));
  final out = <(Map<String, dynamic>, List<String>)>[];
  for (final s in shops) {
    if (s['id'] == excludeId) continue;
    final reasons = [
      if (['name', 'display_name', 'name_en', 'name_ar', 'legal_name', 'legal_name_ar'].any((k) => names.contains(_norm(s[k])))) 'same name',
      if (vat.length >= 5 && _digits(s['vat_number']) == vat) 'same VAT number',
      if (cr.isNotEmpty && _norm(s['cr_number']) == cr) 'same CR number',
      if (mobile.length >= 7 && (_localPhone(s['mobile']) == mobile || _localPhone(s['alt_mobile']) == mobile)) 'same mobile number',
    ];
    if (reasons.isNotEmpty) out.add((s, reasons));
  }
  return out;
}
