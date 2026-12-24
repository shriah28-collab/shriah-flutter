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
      if ((list ?? []).any((x) => x['id'] != c?['id'] && _norm(x['name']) == nm.toLowerCase()))
        return toast('This shop already has a cashier with this name', error: true);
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
        message: 'Their past entries stay intact. You can restore the cashier from the Recycle Bin.', ok: 'Move to Bin')) return;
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

class _ShopForm extends StatefulWidget {
  final Map<String, dynamic>? shop;
  final List<Map<String, dynamic>> all;
  const _ShopForm({required this.shop, required this.all});
  @override
  State<_ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends State<_ShopForm> {
  late final Map<String, dynamic> e = widget.shop ?? const {'country': 'Saudi Arabia'};
  late final ctl = <String, TextEditingController>{
    for (final k in [
      'name',
      for (final s in _sections)
        for (final f in s.$5) f.$1
    ])
      k: TextEditingController(text: '${e[k] ?? ''}'),
    'opening_cash': TextEditingController(text: '${e['opening_cash'] ?? 0}'),
    'opening_credit': TextEditingController(text: '${e['opening_credit'] ?? 0}'),
  };
  late String status = '${e['status'] ?? 'active'}', type = '${e['shop_type'] ?? 'full_erp'}';
  late final String _start = _snapshot();
  String? open = 'identity';
  Map<String, String> _errors = {};
  PickedFile? logo;
  bool busy = false;

  String v(String k) => ctl[k]!.text.trim();
  String _snapshot() => [for (final c in ctl.values) c.text, status, type].join('\u0001');
  bool get dirty => logo != null || _snapshot() != _start;

  @override
  void initState() {
    super.initState();
    _start; // remember the untouched form
    for (final c in ctl.values) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _close() async {
    if (busy) return;
    if (dirty &&
        !await confirm(context, 'Discard unsaved changes?',
            message: 'You have unsaved changes in this shop form. Closing now will lose them.', ok: 'Discard changes')) return;
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> _save() async {
    if (busy) return;
    final err = <String, String>{
      if (v('name').isEmpty) 'name': 'Shop Display Name is required.',
      if (v('email').isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v('email'))) 'email': 'Enter a valid email address.',
      if (v('website').isNotEmpty && !RegExp(r'^[^\s]+\.[^\s]{2,}$').hasMatch(v('website'))) 'website': 'Enter a valid website address.',
      if (v('vat_number').isNotEmpty && !RegExp(r'^\d{15}$').hasMatch(v('vat_number'))) 'vat_number': 'Saudi VAT numbers are 15 digits.',
      if (v('cr_number').isNotEmpty && !RegExp(r'^\d{10}$').hasMatch(v('cr_number'))) 'cr_number': 'CR numbers are 10 digits.',
    };
    if (err.isNotEmpty) {
      setState(() {
        _errors = err;
        open = _errorSection[err.keys.first];
      });
      return toast('Please fix the highlighted fields.', error: true);
    }
    setState(() {
      _errors = {};
      busy = true;
    });
    final shop = widget.shop;
    final payload = <String, dynamic>{
      for (final k in ctl.keys) k: v(k).isEmpty ? null : v(k),
      'name': v('name'),
      'status': status,
      'shop_type': type,
      'opening_cash': needNum(v('opening_cash'), tr('Opening cash')),
      'opening_credit': needNum(v('opening_credit'), tr('Opening credit')),
    };
    try {
      final String id;
      if (shop != null) {
        id = '${shop['id']}';
        await mustChange(db.from('shops').update(payload).eq('id', id));
      } else {
        id = '${(await db.from('shops').insert({...payload, 'created_by': AppSession.instance.user!.id}).select('id').single())['id']}';
      }
      final l = logo;
      if (l != null) {
        final path = '$id/logo-${DateTime.now().millisecondsSinceEpoch}.${l.ext}';
        await db.storage.from('shop-logos').uploadBinary(path, l.bytes, fileOptions: FileOptions(contentType: l.contentType, upsert: true));
        await mustChange(db.from('shops').update({'logo_url': path}).eq('id', id));
      }
      toast(shop != null ? 'Shop updated' : 'Shop created');
      if (mounted) Navigator.pop(context, true);
    } catch (x) {
      toastError(x);
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _input(String k, String label, String hint, {int lines = 1, bool money = false}) {
    final rtl = k.endsWith('_ar');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormLabel(label),
      if (k == 'reg_expiry')
        DateField(future: true, label: '', value: ctl[k]!.text, onChanged: (d) => ctl[k]!.text = d)
      else
        TextField(
          key: Key(money ? 'shop-${k.replaceAll('_', '-')}' : 'shop-$k'),
          controller: ctl[k],
          minLines: lines,
          maxLines: lines == 1 ? 1 : 4,
          textDirection: rtl ? TextDirection.rtl : null,
          keyboardType: money
              ? const TextInputType.numberWithOptions(decimal: true)
              : _numeric.contains(k)
                  ? TextInputType.number
                  : _phones.contains(k)
                      ? TextInputType.phone
                      : k == 'email'
                          ? TextInputType.emailAddress
                          : null,
          decoration: InputDecoration(
              hintText: hint.isEmpty ? null : tr(hint),
              hintTextDirection: rtl ? TextDirection.rtl : null,
              errorText: _errors[k] == null ? null : tr(_errors[k]!)),
        ),
    ]);
  }

  /// Two or three choices next to each other (Shop Type, Shop Status).
  Widget _choice(List<(String, String, Color?)> items, String value, ValueChanged<String> onChanged) => Row(children: [
        for (final (i, x) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              key: Key('shop-pick-${x.$1}'),
              onTap: () => setState(() => onChanged(x.$1)),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: value == x.$1 ? (x.$3 ?? AppColors.primary.withValues(alpha: .1)) : AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: value == x.$1 ? (x.$3 ?? AppColors.primary) : AppColors.border),
                ),
                child: Text(tr(x.$2),
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500, color: value == x.$1 ? (x.$3 == null ? AppColors.primary : Colors.white) : AppColors.muted)),
              ),
            ),
          ),
        ],
      ]);

  Widget _logoBox() {
    final l = logo;
    return GestureDetector(
      onTap: () async {
        final f = await pickAttachment(context, allowPdf: false);
        if (f == null || !mounted) return;
        if (f.bytes.length > 5 * 1024 * 1024) return toast('Logo must be 5 MB or smaller.', error: true);
        setState(() => logo = f);
      },
      child: Container(
        width: 64,
        height: 64,
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        decoration:
            BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: l != null
            ? Image.memory(l.bytes, width: 64, height: 64, fit: BoxFit.cover)
            : _has(e['logo_url'])
                ? _Logo(e, size: 62)
                : Icon(Lucide.imagePlus, size: 20, color: AppColors.muted),
      ),
    );
  }

  Widget _section((String, String, String, IconData, List<_F>) s) {
    final isOpen = open == s.$1;
    final errs = _errors.keys.where((k) => _errorSection[k] == s.$1).length;
    final fields = <Widget>[
      if (s.$1 == 'identity')
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _logoBox(),
          const SizedBox(width: 12),
          Expanded(child: _input('name', 'Shop Display Name *', 'e.g. Azzouz')),
          if (_has(e['shop_code'])) ...[
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              FormLabel('Shop Code'),
              Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8)),
                  child: Text('${e['shop_code']}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
            ]),
          ],
        ]),
      if (s.$1 == 'branding')
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
          child: Text(
            tr('These are optional invoice display overrides. When left empty, invoices fall back to the Shop Identity and Address information. The same Shop Logo is used for branding and invoices — no separate upload needed.'),
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ),
      for (final f in s.$5) _input(f.$1, f.$2, f.$3, lines: f.$4),
      if (s.$1 == 'identity') ...[
        _input('opening_cash', 'Opening Cash (SAR)', '0', money: true),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _input('opening_credit', 'Opening Credit / Baki (SAR)', '0', money: true),
          const SizedBox(height: 4),
          Text(tr('Total customer baki before this shop started using the app. Credit Sale adds to it, Due Receivable reduces it. Not counted as sale.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FormLabel('Shop Type'),
          _choice(const [('full_erp', 'Full ERP', null), ('simple_cash', 'Simple Cash', null)], type, (x) => type = x),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FormLabel('Shop Status'),
          _choice([('active', 'Active', AppColors.primary), ('inactive', 'Inactive', AppColors.warning)], status, (x) => status = x),
        ]),
      ],
      if (s.$1 == 'additional' && widget.shop != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            KV('Created', fmtDateTime(e['created_at'])),
            KV('Last Updated', fmtDateTime(e['updated_at'])),
            KV('Shop Code', '${e['shop_code'] ?? '—'}')
          ]),
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: errs > 0
                ? AppColors.danger.withValues(alpha: .6)
                : isOpen
                    ? AppColors.primary.withValues(alpha: .4)
                    : AppColors.border.withValues(alpha: .8)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: Key('shop-sec-${s.$1}'),
          onTap: () => setState(() => open = isOpen ? null : s.$1),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: isOpen ? AppColors.primary.withValues(alpha: .14) : AppColors.soft, borderRadius: BorderRadius.circular(12)),
                child: Icon(s.$4, size: 16, color: isOpen ? AppColors.primary : AppColors.muted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                        child: Text(tr(s.$2), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    if (errs > 0)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(99)),
                        child: Text('$errs', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                      ),
                  ]),
                  Text(tr(s.$3), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              Icon(isOpen ? Lucide.chevronUp : Lucide.chevronDown, size: 16, color: AppColors.muted),
            ]),
          ),
        ),
        if (isOpen)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, f) in fields.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: f),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dup = findDuplicateShops(widget.all, v, widget.shop?['id']);
    return PopScope(
      canPop: !dirty && !busy,
      onPopInvokedWithResult: (done, _) {
        if (!done) _close();
      },
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PopupTitle(widget.shop == null ? 'Add New Shop' : 'Edit Shop', icon: Lucide.building2, trailing: RoundClose(onTap: _close)),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final s in _sections) _section(s),
              if (dup.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.warning.withValues(alpha: .4))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Lucide.triangleAlert, size: 14, color: AppColors.warning),
                      const SizedBox(width: 6),
                      Text(tr('Possible duplicate shop'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.warning)),
                    ]),
                    for (final d in dup)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('${d.$1['name']} (${d.$1['shop_code'] ?? '—'}) — ${d.$2.map(tr).join(', ')}',
                            style: const TextStyle(fontSize: 12, color: AppColors.warning)),
                      ),
                    const SizedBox(height: 6),
                    Text(tr('Review before saving. Shops are never merged automatically.'), style: const TextStyle(fontSize: 12, color: AppColors.warning)),
                  ]),
                ),
            ]),
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
          child: Row(children: [
            TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.foreground),
                onPressed: _close,
                icon: const Icon(Lucide.x, size: 16),
                label: Text(tr('Cancel'))),
            const SizedBox(width: 8),
            Expanded(
                child: FilledButton(
                    key: const Key('shop-save'),
                    onPressed: busy ? null : _save,
                    child: Text(tr(busy
                        ? 'Saving…'
                        : widget.shop == null
                            ? 'Save Shop'
                            : 'Update Shop')))),
          ]),
        ),
      ]),
    );
  }
}
