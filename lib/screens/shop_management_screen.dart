// Port of src/routes/_app/shop-management.tsx (+ shop-form-dialog, shop-cashiers, delivery men manager).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/widgets.dart';
import '../core/num_input.dart';

part 'shop_management_cashiers.dart';
part 'shop_management_form.dart';

const _statusLabel = {'active': 'Active', 'inactive': 'Inactive', 'archived': 'Archived'};
String shopDisplayName(Map s) => '${s['display_name'] ?? ''}'.trim().isNotEmpty ? '${s['display_name']}'.trim() : '${s['name']}';

const _groups = <String, List<List<String>>>{
  'Identity': [
    ['name_en', 'English Name'],
    ['name_ar', 'Arabic Name'],
    ['legal_name', 'Legal Name (EN)'],
    ['legal_name_ar', 'Legal Name (AR)']
  ],
  'Registration & Legal': [
    ['vat_number', 'VAT Number'],
    ['cr_number', 'CR Number'],
    ['license_number', 'License'],
    ['unified_number', 'Unified Number'],
    ['reg_identifier', 'Reg. Identifier'],
    ['reg_expiry', 'Reg. Expiry']
  ],
  'Contact': [
    ['mobile', 'Mobile'],
    ['alt_mobile', 'Alt. Mobile'],
    ['landline', 'Landline'],
    ['whatsapp', 'WhatsApp'],
    ['email', 'Email'],
    ['website', 'Website']
  ],
  'Address': [
    ['country', 'Country'],
    ['region', 'Region'],
    ['city', 'City'],
    ['district', 'District'],
    ['street_en', 'Street (EN)'],
    ['street_ar', 'Street (AR)'],
    ['building_number', 'Building No.'],
    ['additional_number', 'Additional No.'],
    ['postal_code', 'Postal Code'],
    ['short_address', 'Short Address'],
    ['address', 'Full Address'],
    ['address_ar', 'Address (AR)']
  ],
  'Invoice Overrides': [
    ['invoice_name_en', 'Name (EN)'],
    ['invoice_name_ar', 'Name (AR)'],
    ['invoice_contact', 'Contact'],
    ['invoice_address_en', 'Address (EN)'],
    ['invoice_address_ar', 'Address (AR)'],
    ['invoice_notes', 'Notes']
  ],
};
const _detailIcons = {'mobile': Lucide.phone, 'alt_mobile': Lucide.phone, 'landline': Lucide.phone, 'whatsapp': Lucide.messageCircle, 'email': Lucide.mail};

String _norm(dynamic v) => '${v ?? ''}'.trim().toLowerCase();
bool _has(dynamic v) => v != null && '$v'.trim().isNotEmpty;

/// Free-text search over the same fields as shopMatchesQuery (src/lib/shops.ts).
bool _matches(Map s, String q) =>
    q.isEmpty ||
    [
      'name',
      'display_name',
      'name_en',
      'name_ar',
      'legal_name',
      'legal_name_ar',
      'shop_code',
      'vat_number',
      'cr_number',
      'unified_number',
      'mobile',
      'landline',
      'city',
      'email',
    ].any((k) => _norm(s[k]).contains(q));

Color _statusColor(String? s) => switch (s) { 'active' => AppColors.success, 'inactive' => AppColors.warning, _ => AppColors.muted };

Widget _statusBadge(String? s) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: s == 'archived' ? AppColors.soft : _statusColor(s).withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
      child: Text(tr(_statusLabel[s] ?? '$s').toUpperCase(),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .5, color: _statusColor(s))),
    );

/// Shop logo, or the first letters of its name.
class _Logo extends StatelessWidget {
  final Map shop;
  final double size;
  const _Logo(this.shop, {this.size = 44});
  @override
  Widget build(BuildContext context) {
    final w = '${shop['name']}'.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2).map((x) => x[0].toUpperCase()).join();
    final letters = Text(w.isEmpty ? 'S' : w, style: TextStyle(fontSize: size * .31, fontWeight: FontWeight.w700, color: AppColors.primary));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration:
          BoxDecoration(shape: BoxShape.circle, color: AppColors.soft.withValues(alpha: .5), border: Border.all(color: AppColors.border.withValues(alpha: .6))),
      child: !_has(shop['logo_url'])
          ? letters
          : FutureBuilder<String>(
              future: _logoUrl('${shop['logo_url']}'),
              builder: (c, x) => x.hasData
                  ? Image.network(x.data!, cacheWidth: 240, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, __, ___) => letters)
                  : letters,
            ),
    );
  }
}

final _logoUrls = <String, Future<String>>{};
Future<String> _logoUrl(String path) => _logoUrls[path] ??= db.storage.from('shop-logos').createSignedUrl(path, 3600);

class ShopManagementScreen extends StatefulWidget {
  const ShopManagementScreen({super.key});
  @override
  State<ShopManagementScreen> createState() => _ShopManagementScreenState();
}

class _ShopManagementScreenState extends State<ShopManagementScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '', filter = 'all';

  @override
  Widget build(BuildContext context) {
    final admin = AppSession.instance.access!.isAdmin;
    return Scaffold(
      floatingActionButton: admin
          ? RoundFab(
              key: const Key('shop-add'),
              icon: Lucide.plus,
              tooltip: tr('Add Shop'),
              onPressed: () async {
                final shops =
                    _k.currentState == null ? const <Map<String, dynamic>>[] : sortShops(rows(await db.from('shops').select().eq('is_deleted', false)));
                if (context.mounted && await shopForm(context, all: shops)) _k.currentState?.reload();
              },
            )
          : null,
      body: AsyncBody<List<Map<String, dynamic>>>(
        key: _k,
        load: () async => sortShops(rows(await db.from('shops').select().eq('is_deleted', false))),
        builder: (context, shops, reload) {
          int cnt(String s) => shops.where((x) => x['status'] == s).length;
          final t = q.toLowerCase();
          final list = shops.where((s) => (filter == 'all' || s['status'] == filter) && _matches(s, t)).toList();
          Widget stat(String label, int v, IconData icon, Color? color) => Expanded(
                child: Panel(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(icon, size: 15, color: color ?? AppColors.foreground),
                      const SizedBox(width: 4),
                      Flexible(
                          child: Text(tr(label),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted))),
                    ]),
                    const SizedBox(height: 4),
                    Text('$v', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: color ?? AppColors.foreground)),
                  ]),
                ),
              );
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 100), children: [
            Row(children: [
              stat('Total Shops', shops.length, Lucide.store, null),
              const SizedBox(width: 10),
              stat('Active', cnt('active'), Lucide.circleCheck, _statusColor('active'))
            ]),
            const SizedBox(height: 10),
            Row(children: [
              stat('Inactive', cnt('inactive'), Lucide.circleOff, _statusColor('inactive')),
              const SizedBox(width: 10),
              stat('Archived', cnt('archived'), Lucide.archive, AppColors.muted)
            ]),
            const SizedBox(height: 14),
            TextField(
              key: const Key('shop-search'),
              decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search by name, code, VAT, CR, mobile or city…')),
              onChanged: (v) => setState(() => q = v.trim()),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final f in ['all', 'active', 'inactive', 'archived'])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      key: Key('sm-$f'),
                      onTap: () => setState(() => filter = f),
                      child: Container(
                        height: 36,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 15),
                        decoration: BoxDecoration(
                            gradient: filter == f ? primaryGradient() : null,
                            borderRadius: BorderRadius.circular(16),
                            border: filter == f ? null : Border.all(color: AppColors.border)),
                        child: Text(f == 'all' ? '${tr('All')} (${shops.length})' : tr(_statusLabel[f]!),
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: filter == f ? Colors.white : AppColors.muted)),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border.withValues(alpha: .7))),
              child: Material(
                type: MaterialType.transparency,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
                      child: Text(tr(shops.isEmpty ? 'No shops yet. Add your first shop to get started.' : 'No shops match your search.'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)),
                    ),
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.border.withValues(alpha: .6)),
                    _shopTile(list[i], () async {
                      await showSheet<void>(context, (_) => ShopDetail(shop: list[i], all: shops));
                      reload();
                    }),
                  ],
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _shopTile(Map<String, dynamic> s, VoidCallback onTap) {
    Widget small(IconData i, dynamic v) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(i, size: 11, color: AppColors.muted), const SizedBox(width: 2), Text('$v', style: TextStyle(fontSize: 12, color: AppColors.muted))]);
    return InkWell(
      key: Key('shop-row-${s['id']}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          _Logo(s),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                    child: Text(shopDisplayName(s),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                const SizedBox(width: 8),
                _statusBadge(s['status']?.toString()),
              ]),
              const SizedBox(height: 3),
              Wrap(spacing: 8, children: [
                Text('${s['shop_code'] ?? ''}', style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppColors.muted)),
                if (_has(s['city'])) small(Lucide.mapPin, s['city']),
                if (_has(s['mobile'])) small(Lucide.phone, s['mobile']),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class ShopDetail extends StatefulWidget {
  final Map<String, dynamic> shop;
  final List<Map<String, dynamic>> all;
  const ShopDetail({super.key, required this.shop, required this.all});
  @override
  State<ShopDetail> createState() => _ShopDetailState();
}

class _ShopDetailState extends State<ShopDetail> {
  late Map<String, dynamic> s = widget.shop;
  int _v = 0;

  Future<void> _refresh() async {
    final r = await db.from('shops').select().eq('id', s['id']).maybeSingle();
    if (r != null && mounted) {
      setState(() {
        s = r;
        _v++;
      });
    }
  }

  Future<void> _setStatus(String st, String label) async {
    try {
      await mustChange(db.from('shops').update({'status': st}).eq('id', s['id']));
      toast(label);
      await _refresh();
    } catch (e) {
      toastError(e);
    }
  }

  Widget _group(String title, List<Widget> children) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr(title).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .6, color: AppColors.muted)),
        const SizedBox(height: 6),
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border.withValues(alpha: .7))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ]);

  Widget _line(String label, String value, {IconData? icon}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(children: [
          Text(tr(label), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(width: 12),
          Expanded(
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (icon != null) ...[Icon(icon, size: 12), const SizedBox(width: 4)],
              Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500))),
            ]),
          ),
        ]),
      );

  Widget _action(IconData icon, String label, VoidCallback onTap, {bool danger = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton.icon(
          style: danger ? OutlinedButton.styleFrom(foregroundColor: AppColors.danger) : null,
          onPressed: onTap,
          icon: Icon(icon, size: 16),
          label: Text(tr(label)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final admin = AppSession.instance.access!.isAdmin;
    final st = '${s['status']}';
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 14, 14),
        child: Row(children: [
          _Logo(s, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(shopDisplayName(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Text('${s['shop_code'] ?? ''}', style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          _statusBadge(st),
          const SizedBox(width: 10),
          RoundClose(onTap: () => Navigator.maybePop(context)),
        ]),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.paddingOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Cashiers(key: ValueKey('c$_v'), shopId: '${s['id']}', shopName: shopDisplayName(s)),
            const SizedBox(height: 16),
            if (admin) ...[_DeliveryMen(key: ValueKey('d$_v'), shopId: '${s['id']}'), const SizedBox(height: 16)],
            for (final g in _groups.entries)
              if (g.key != 'Invoice Overrides' || g.value.any((f) => _has(s[f[0]])))
                _group(g.key, [
                  for (final f in g.value)
                    if (_has(s[f[0]])) _line(f[1], f[0] == 'reg_expiry' ? fmtDate(s[f[0]]) : '${s[f[0]]}', icon: _detailIcons[f[0]])
                ]),
            _group('Opening', [
              _line('Shop Type', tr(s['shop_type'] == 'simple_cash' ? 'Simple Cash' : 'Full ERP')),
              _line('Opening Cash (SAR)', num2(s['opening_cash'])),
              _line('Opening Credit / Baki (SAR)', num2(s['opening_credit'])),
            ]),
            if (_has(s['description']) || _has(s['internal_notes']))
              _group('Notes', [
                if (_has(s['description'])) Text('${s['description']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                if (_has(s['internal_notes']))
                  Text('${tr('Internal')}: ${s['internal_notes']}', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.muted)),
              ]),
            _group('Record', [_line('Created', fmtDate(s['created_at'])), _line('Last Updated', fmtDateTime(s['updated_at']))]),
            if (admin) ...[
              Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 16),
              _action(Lucide.pencil, 'Edit Shop', () async {
                if (await shopForm(context, shop: s, all: widget.all)) await _refresh();
              }),
              if (st != 'active') _action(Lucide.circleCheck, 'Activate', () => _setStatus('active', 'Shop activated')),
              if (st == 'active') _action(Lucide.circleOff, 'Deactivate', () => _setStatus('inactive', 'Shop deactivated')),
              if (st != 'archived')
                _action(Lucide.archive, 'Archive Shop', () => _setStatus('archived', 'Shop archived — hidden from new entries, history kept'), danger: true)
              else
                _action(Lucide.archiveRestore, 'Restore from Archive', () => _setStatus('active', 'Shop restored')),
            ],
          ]),
        ),
      ),
    ]);
  }
}
