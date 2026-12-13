// Port of src/routes/_app/shop-management.tsx (+ shop-form-dialog, shop-cashiers, delivery men manager).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/widgets.dart';

const _statusLabel = {'active': 'Active', 'inactive': 'Inactive', 'archived': 'Archived'};
String shopDisplayName(Map s) => '${s['display_name'] ?? ''}'.trim().isNotEmpty ? '${s['display_name']}'.trim() : '${s['name']}';

const _groups = <String, List<List<String>>>{
  'Identity': [['name', 'Shop Display Name *'], ['display_name', 'Short display name'], ['name_en', 'English Name'], ['name_ar', 'Arabic Name'], ['legal_name', 'Legal Name (EN)'], ['legal_name_ar', 'Legal Name (AR)']],
  'Registration & Legal': [['vat_number', 'VAT Number'], ['cr_number', 'CR Number'], ['license_number', 'License'], ['unified_number', 'Unified Number'], ['reg_identifier', 'Reg. Identifier'], ['reg_expiry', 'Reg. Expiry (YYYY-MM-DD)']],
  'Contact': [['mobile', 'Mobile'], ['alt_mobile', 'Alt. Mobile'], ['landline', 'Landline'], ['whatsapp', 'WhatsApp'], ['email', 'Email'], ['website', 'Website']],
  'Address': [['country', 'Country'], ['region', 'Region'], ['city', 'City'], ['district', 'District'], ['street_en', 'Street (EN)'], ['street_ar', 'Street (AR)'], ['building_number', 'Building No.'], ['additional_number', 'Additional No.'], ['postal_code', 'Postal Code'], ['short_address', 'Short Address'], ['address', 'Full Address'], ['address_ar', 'Address (AR)']],
  'Invoice Overrides': [['invoice_name_en', 'Name (EN)'], ['invoice_name_ar', 'Name (AR)'], ['invoice_contact', 'Contact'], ['invoice_address_en', 'Address (EN)'], ['invoice_address_ar', 'Address (AR)'], ['invoice_notes', 'Notes']],
  'Notes': [['description', 'Description'], ['internal_notes', 'Internal notes']],
};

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
              icon: Icons.add,
              tooltip: tr('Add Shop'),
              onPressed: () async {
                if (await shopForm(context)) _k.currentState?.reload();
              },
            )
          : null,
      body: AsyncBody<List<Map<String, dynamic>>>(
        key: _k,
        load: () async => sortShops(rows(await db.from('shops').select().eq('is_deleted', false))),
        builder: (context, shops, reload) {
          int cnt(String s) => shops.where((x) => x['status'] == s).length;
          final t = q.toLowerCase();
          final list = shops.where((s) => (filter == 'all' || s['status'] == filter) &&
              (t.isEmpty || '${s['name']} ${s['display_name'] ?? ''} ${s['shop_code'] ?? ''} ${s['vat_number'] ?? ''} ${s['cr_number'] ?? ''} ${s['mobile'] ?? ''} ${s['city'] ?? ''}'.toLowerCase().contains(t))).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [
            Row(children: [
              Expanded(child: StatTile('Total Shops', shops.length, money: false)),
              Expanded(child: StatTile('Active', cnt('active'), money: false, color: AppColors.success)),
            ]),
            Row(children: [
              Expanded(child: StatTile('Inactive', cnt('inactive'), money: false, color: AppColors.warning)),
              Expanded(child: StatTile('Archived', cnt('archived'), money: false, color: AppColors.muted)),
            ]),
            TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 19), hintText: tr('Search by name, code, VAT, CR, mobile or city…')), onChanged: (v) => setState(() => q = v.trim())),
            Wrap(spacing: 6, children: [
              for (final f in ['all', 'active', 'inactive', 'archived'])
                ChoiceChip(label: Text(f == 'all' ? '${tr('All')} (${shops.length})' : tr(_statusLabel[f]!)), selected: filter == f, onSelected: (_) => setState(() => filter = f)),
            ]),
            if (list.isEmpty) EmptyState(shops.isEmpty ? 'No shops yet. Add your first shop to get started.' : 'No shops match your search.'),
            if (list.isNotEmpty)
              Panel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.border),
                    () {
                      final s = list[i];
                      final n = shopDisplayName(s);
                      final ini = n.trim().isEmpty ? '?' : n.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
                      return ListTile(
                        leading: CircleAvatar(backgroundColor: AppColors.soft, child: Text(ini, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary))),
                        title: Row(children: [
                          Flexible(child: Text(n, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500))),
                          const SizedBox(width: 6),
                          Pill(tr(_statusLabel[s['status']] ?? '${s['status']}').toUpperCase(), color: s['status'] == 'active' ? AppColors.success : (s['status'] == 'inactive' ? AppColors.warning : AppColors.muted)),
                        ]),
                        subtitle: Text('${s['shop_code'] ?? ''}', style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5)),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShopDetail(shop: s, all: shops)));
                          reload();
                        },
                      );
                    }(),
                  ],
                ]),
              ),
          ]);
        },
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
    if (r != null && mounted) setState(() {
      s = r;
      _v++;
    });
  }

  Future<void> _setStatus(String st, String label) async {
    try {
      await db.from('shops').update({'status': st}).eq('id', s['id']);
      toast(label);
      await _refresh();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = AppSession.instance.access!.isAdmin;
    return Scaffold(
      appBar: AppBar(title: Text(shopDisplayName(s)), actions: [
        if (admin)
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              if (await shopForm(context, shop: s)) await _refresh();
            },
          ),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (s['logo_url'] != null)
          FutureBuilder<String>(
            future: db.storage.from('shop-logos').createSignedUrl('${s['logo_url']}', 3600),
            builder: (c, x) => x.hasData ? Center(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(x.data!, height: 80))) : const SizedBox.shrink(),
          ),
        KV('Shop Code', '${s['shop_code'] ?? '—'}'),
        KV('Status', tr(_statusLabel[s['status']] ?? '')),
        KV('Type', s['shop_type'] == 'simple_cash' ? tr('Simple Cash') : tr('Full ERP')),
        KV('Opening cash', sar(s['opening_cash'])),
        KV('Opening Credit / Baki (SAR)', sar(s['opening_credit'])),
        _Cashiers(key: ValueKey('c$_v'), shopId: '${s['id']}'),
        if (admin) _DeliveryMen(key: ValueKey('d$_v'), shopId: '${s['id']}'),
        for (final g in _groups.entries)
          if (g.value.any((f) => s[f[0]] != null && '${s[f[0]]}'.isNotEmpty))
            SectionCard(
              title: g.key,
              child: Column(children: [for (final f in g.value) if (s[f[0]] != null && '${s[f[0]]}'.isNotEmpty) KV(f[1].replaceAll(' *', ''), '${s[f[0]]}')]),
            ),
        SectionCard(title: 'Record', child: Column(children: [KV('Created', fmtDate(s['created_at'])), KV('Last Updated', fmtDateTime(s['updated_at']))])),
        if (admin) ...[
          if (s['status'] == 'inactive') OutlinedButton(onPressed: () => _setStatus('active', 'Shop activated'), child: Text(tr('Activate'))),
          if (s['status'] == 'active') OutlinedButton(onPressed: () => _setStatus('inactive', 'Shop deactivated'), child: Text(tr('Deactivate'))),
          if (s['status'] != 'archived')
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                if (await confirm(context, 'Archive this shop?', message: tr('It will be hidden from shop pickers.'), danger: true)) await _setStatus('archived', 'Shop archived — hidden from pickers');
              },
              child: Text(tr('Archive')),
            ),
          if (s['status'] == 'archived') OutlinedButton(onPressed: () => _setStatus('active', 'Shop restored'), child: Text(tr('Restore'))),
        ],
      ]),
    );
  }
}

class _Cashiers extends StatelessWidget {
  final String shopId;
  const _Cashiers({super.key, required this.shopId});
  @override
  Widget build(BuildContext context) {
    final k = GlobalKey<AsyncBodyState>();
    final admin = AppSession.instance.access!.isAdmin;
    Future<void> edit([Map? c]) async {
      final n = await promptText(context, c == null ? 'Add cashier' : 'Rename cashier', initial: '${c?['name'] ?? ''}');
      if (n == null || n.trim().isEmpty) return;
      try {
        if (c == null) {
          await db.from('cashiers').insert({'name': n.trim(), 'shop_id': shopId, 'created_by': AppSession.instance.user!.id});
        } else {
          await db.from('cashiers').update({'name': n.trim()}).eq('id', c['id']);
        }
        toast('Saved');
        k.currentState?.reload();
      } catch (e) {
        toastError(e);
      }
    }

    return SectionCard(
      title: 'Cashiers',
      trailing: admin ? IconButton(icon: const Icon(Icons.add), onPressed: edit) : null,
      child: AsyncBody<List<Map<String, dynamic>>>(
        key: k,
        load: () async => rows(await db.from('cashiers').select('id,name,shop_id').eq('shop_id', shopId).eq('is_deleted', false).order('name')),
        builder: (c, list, reload) => Column(children: [
          if (list.isEmpty) Text(tr('No cashiers')),
          for (final x in list)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${x['name']}'),
              trailing: admin
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(icon: const Icon(Icons.edit, size: 18), onPressed: () => edit(x)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                        onPressed: () async {
                          if (!await confirm(c, 'Remove cashier?', danger: true)) return;
                          try {
                            await softDelete('cashiers', '${x['id']}');
                            reload();
                          } catch (e) {
                            showActionError(e);
                          }
                        },
                      ),
                    ])
                  : null,
            ),
        ]),
      ),
    );
  }
}

class _DeliveryMen extends StatelessWidget {
  final String shopId;
  const _DeliveryMen({super.key, required this.shopId});
  @override
  Widget build(BuildContext context) {
    final k = GlobalKey<AsyncBodyState>();
    return SectionCard(
      title: 'Delivery men',
      trailing: IconButton(
        icon: const Icon(Icons.add),
        onPressed: () async {
          final n = await promptText(context, 'Add delivery man');
          if (n == null || n.trim().isEmpty) return;
          try {
            await db.from('shop_delivery_men').insert({'shop_id': shopId, 'name': n.trim()});
            k.currentState?.reload();
          } catch (e) {
            toastError(e);
          }
        },
      ),
      child: AsyncBody<List<Map<String, dynamic>>>(
        key: k,
        load: () async => rows(await db.from('shop_delivery_men').select().eq('shop_id', shopId).eq('active', true).order('name')),
        builder: (c, list, reload) => Column(children: [
          if (list.isEmpty) Text(tr('No delivery men')),
          for (final x in list)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${x['name']}'),
              trailing: IconButton(
                icon: const Icon(Icons.remove_circle_outline, size: 18),
                onPressed: () async {
                  try {
                    await db.from('shop_delivery_men').update({'active': false}).eq('id', x['id']);
                    reload();
                  } catch (e) {
                    toastError(e);
                  }
                },
              ),
            ),
        ]),
      ),
    );
  }
}

Future<bool> shopForm(BuildContext context, {Map<String, dynamic>? shop}) async {
  final e = shop ?? {};
  final ctl = <String, TextEditingController>{
    for (final g in _groups.values)
      for (final f in g) f[0]: TextEditingController(text: e[f[0]] == null ? '' : '${e[f[0]]}'),
  };
  final opening = TextEditingController(text: '${e['opening_cash'] ?? 0}');
  final openingCredit = TextEditingController(text: '${e['opening_credit'] ?? 0}');
  var status = '${e['status'] ?? 'active'}', type = '${e['shop_type'] ?? 'full_erp'}';
  PickedFile? logo;
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      Future<void> save() async {
        String v(String k) => ctl[k]!.text.trim();
        if (v('name').isEmpty) return toast('Shop Display Name is required.', error: true);
        if (v('email').isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v('email'))) return toast('Enter a valid email address.', error: true);
        if (v('vat_number').isNotEmpty && !RegExp(r'^\d{15}$').hasMatch(v('vat_number'))) return toast('Saudi VAT numbers are 15 digits.', error: true);
        if (v('cr_number').isNotEmpty && !RegExp(r'^\d{10}$').hasMatch(v('cr_number'))) return toast('CR numbers are 10 digits.', error: true);
        final payload = <String, dynamic>{
          for (final k in ctl.keys) k: v(k).isEmpty ? null : v(k),
          'name': v('name'), 'status': status, 'opening_cash': double.tryParse(opening.text) ?? 0, 'opening_credit': double.tryParse(openingCredit.text) ?? 0, 'shop_type': type,
        };
        try {
          String id;
          if (shop != null) {
            id = '${shop['id']}';
            await db.from('shops').update(payload).eq('id', id);
          } else {
            final row = await db.from('shops').insert({...payload, 'created_by': AppSession.instance.user!.id}).select('id').single();
            id = '${row['id']}';
          }
          if (logo != null) {
            final path = '$id/logo-${DateTime.now().millisecondsSinceEpoch}.${logo!.ext}';
            await db.storage.from('shop-logos').uploadBinary(path, logo!.bytes, fileOptions: FileOptions(contentType: logo!.contentType, upsert: true));
            await db.from('shops').update({'logo_url': path}).eq('id', id);
          }
          toast(shop != null ? 'Shop updated' : 'Shop created');
          if (ctx.mounted) Navigator.pop(ctx, true);
        } catch (err) {
          toastError(err);
        }
      }

      return Scaffold(
        appBar: AppBar(title: Text(tr(shop == null ? 'Add New Shop' : 'Edit Shop'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          OutlinedButton.icon(
            onPressed: () async {
              final f = await pickAttachment(ctx, allowPdf: false);
              if (f != null) set(() => logo = f);
            },
            icon: Icon(logo == null ? Icons.image_outlined : Icons.check_circle),
            label: Text(logo == null ? tr('Logo') : logo!.name),
          ),
          Wrap(spacing: 6, children: [
            for (final st in _statusLabel.keys) ChoiceChip(label: Text(tr(_statusLabel[st]!)), selected: status == st, onSelected: (_) => set(() => status = st)),
          ]),
          Wrap(spacing: 6, children: [
            for (final t in const [['full_erp', 'Full ERP'], ['simple_cash', 'Simple Cash']]) ChoiceChip(label: Text(tr(t[1])), selected: type == t[0], onSelected: (_) => set(() => type = t[0])),
          ]),
          TextField(controller: opening, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Opening cash'))),
          TextField(
            key: const Key('shop-opening-credit'),
            controller: openingCredit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr('Opening Credit / Baki (SAR)'),
              helperText: tr('Total customer baki before this shop started using the app. Credit Sale adds to it, Due Receivable reduces it. Not counted as sale.'),
              helperMaxLines: 4,
            ),
          ),
          for (final g in _groups.entries)
            ExpansionTile(
              initiallyExpanded: g.key == 'Identity',
              title: Text(tr(g.key)),
              children: [
                for (final f in g.value)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: TextField(key: Key('shop-${f[0]}'), controller: ctl[f[0]], decoration: InputDecoration(labelText: tr(f[1]))),
                  ),
              ],
            ),
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('shop-save'), onPressed: save, child: Text(tr('Save'))))),
      );
    }),
  ));
  return r == true;
}
