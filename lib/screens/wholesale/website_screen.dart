// Website tab (store-admin → Website): WhatsApp number, website banners (shop_banners), banner ads (shop_ads).
import 'package:flutter/material.dart';

import '../../core/calc.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/widgets.dart';
import '../price_compare_screen.dart' show uploadProductFile;

class WebsiteScreen extends StatelessWidget {
  const WebsiteScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Column(children: [
        TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: tr('General')), Tab(text: tr('Banners')), Tab(text: tr('Banner Ads')), Tab(text: tr('Popup Ads'))]),
        const Expanded(child: TabBarView(children: [_General(), _Items(table: 'shop_banners'), _Items(table: 'shop_ads'), _Items(table: 'shop_popup_ads')])),
      ]),
    );
  }
}

class _General extends StatefulWidget {
  const _General();
  @override
  State<_General> createState() => _GeneralState();
}

class _GeneralState extends State<_General> {
  final wa = TextEditingController();
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    db.from('app_settings').select('store_whatsapp').eq('id', 1).maybeSingle().then((r) => safeSet(() {
          wa.text = '${r?['store_whatsapp'] ?? ''}';
          loaded = true;
        }));
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Loading();
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(controller: wa, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Store WhatsApp number'), helperText: tr('Website orders are sent to this number'))),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: () async {
          try {
            try {
              await db.rpc('ensure_app_settings');
            } catch (_) {}
            await db.from('app_settings').update({'store_whatsapp': wa.text.trim().isEmpty ? null : wa.text.trim()}).eq('id', 1);
            toast('Saved');
          } catch (e) {
            toastError(e);
          }
        },
        child: Text(tr('Save')),
      ),
    ]);
  }
}

class _Items extends StatefulWidget {
  final String table;
  const _Items({required this.table});
  @override
  State<_Items> createState() => _ItemsState();
}

class _ItemsState extends State<_Items> {
  final _k = GlobalKey<AsyncBodyState>();
  bool get popup => widget.table == 'shop_popup_ads';
  bool get ads => widget.table == 'shop_ads' || popup;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(heroTag: null, 
        onPressed: () async {
          if (await _form()) _k.currentState?.reload();
        },
        child: const Icon(Icons.add),
      ),
      body: AsyncBody<List<Map<String, dynamic>>>(
        key: _k,
        load: () async => rows(await db.from(widget.table).select().order('sort_order')),
        builder: (context, list, reload) {
          if (list.isEmpty) return EmptyState(popup ? 'No popup ads yet. Shown when a customer opens the website, then shrink to a small floating badge.' : ads ? 'No banner ads' : 'No banners');
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 80), children: [
            for (var i = 0; i < list.length; i++)
              Card(
                child: Column(children: [
                  if (list[i]['image_url'] != null)
                    ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(16)), child: Image.network('${list[i]['image_url']}', height: 120, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 40))),
                  ListTile(
                    title: Text('${list[i]['title'] ?? tr('Untitled')}'),
                    subtitle: Text([if (ads && !popup) '${list[i]['placement']}', if (popup) '${list[i]['auto_minimize_seconds'] ?? 5}s', '${list[i]['link_type'] ?? 'none'}', if (!ads && list[i]['end_date'] != null) '→ ${list[i]['end_date']}'].join(' · ')),
                    trailing: Switch(
                      value: list[i]['is_active'] == true,
                      onChanged: (v) async {
                        try {
                          await db.from(widget.table).update({'is_active': v}).eq('id', list[i]['id']);
                          reload();
                        } catch (e) {
                          toastError(e);
                        }
                      },
                    ),
                    onTap: () async {
                      if (await _form(list[i])) reload();
                    },
                  ),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (i > 0) IconButton(icon: const Icon(Icons.arrow_upward, size: 18), onPressed: () => _swap(list[i], list[i - 1], reload)),
                    if (i < list.length - 1) IconButton(icon: const Icon(Icons.arrow_downward, size: 18), onPressed: () => _swap(list[i], list[i + 1], reload)),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                      onPressed: () async {
                        if (!await confirm(context, 'Delete?', danger: true)) return;
                        try {
                          await db.from(widget.table).delete().eq('id', list[i]['id']);
                          reload();
                        } catch (e) {
                          toastError(e);
                        }
                      },
                    ),
                  ]),
                ]),
              ),
          ]);
        },
      ),
    );
  }

  Future<void> _swap(Map a, Map b, Future<void> Function() reload) async {
    try {
      await db.from(widget.table).update({'sort_order': b['sort_order']}).eq('id', a['id']);
      await db.from(widget.table).update({'sort_order': a['sort_order']}).eq('id', b['id']);
      reload();
    } catch (e) {
      toastError(e);
    }
  }

  Future<bool> _form([Map<String, dynamic>? e]) async {
    final x = e ?? {};
    final title = TextEditingController(text: '${x['title'] ?? ''}'), sub = TextEditingController(text: '${x[ads ? 'subtitle' : 'description'] ?? ''}');
    final btn = TextEditingController(text: '${x['button_text'] ?? ''}'), link = TextEditingController(text: '${x['link_value'] ?? x['button_link'] ?? ''}');
    final secs = TextEditingController(text: '${x['auto_minimize_seconds'] ?? 5}');
    String? image = x['image_url']?.toString();
    var linkType = '${x['link_type'] ?? (x['button_link'] != null ? 'url' : 'none')}', placement = '${x['placement'] ?? 'home'}';
    String? start = x['start_date']?.toString(), end = x['end_date']?.toString();
    var active = x['is_active'] != false;
    final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Scaffold(
          appBar: AppBar(title: Text(tr(e == null ? 'Add' : 'Edit'))),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            InkWell(
              onTap: () async {
                final f = await pickAttachment(ctx, allowPdf: false);
                if (f == null) return;
                try {
                  final u = await uploadProductFile(f);
                  set(() => image = u);
                } catch (err) {
                  toastError(err);
                }
              },
              child: Container(
                height: 140,
                decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(14)),
                child: image == null ? const Center(child: Icon(Icons.add_photo_alternate_outlined, size: 36)) : ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.network(image!, fit: BoxFit.cover)),
              ),
            ),
            TextField(controller: title, decoration: InputDecoration(labelText: tr('Title'))),
            TextField(controller: sub, decoration: InputDecoration(labelText: tr(ads ? 'Subtitle' : 'Description'))),
            if (ads) TextField(controller: btn, decoration: InputDecoration(labelText: tr('Button text'))),
            if (popup) TextField(controller: secs, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Shrink to badge after (seconds)'))),
            if (ads && !popup)
              DropdownButtonFormField<String>(isExpanded: true, initialValue: placement, decoration: InputDecoration(labelText: tr('Placement')), items: [for (final p in const ['home', 'success', 'both']) DropdownMenuItem(value: p, child: Text(tr(p)))], onChanged: (v) => set(() => placement = v ?? placement)),
            DropdownButtonFormField<String>(isExpanded: true, initialValue: linkType, decoration: InputDecoration(labelText: tr('Link')), items: [for (final p in const ['none', 'product', 'category', 'url']) DropdownMenuItem(value: p, child: Text(tr(p)))], onChanged: (v) => set(() => linkType = v ?? linkType)),
            if (linkType != 'none') TextField(controller: link, decoration: InputDecoration(labelText: tr(linkType == 'url' ? 'URL' : 'ID'))),
            if (!ads)
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () async { final d = await pickDate(ctx, DateTime.now()); set(() => start = d == null ? null : '${d.toIso8601String().substring(0, 10)}'); }, child: Text('${tr('Start')}: ${start ?? '—'}'))),
                const SizedBox(width: 6),
                Expanded(child: OutlinedButton(onPressed: () async { final d = await pickDate(ctx, DateTime.now()); set(() => end = d == null ? null : '${d.toIso8601String().substring(0, 10)}'); }, child: Text('${tr('End')}: ${end ?? '—'}'))),
              ]),
            SwitchListTile(title: Text(tr('Active')), value: active, onChanged: (v) => set(() => active = v)),
            FilledButton(
              onPressed: () async {
                String? t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
                if (popup) {
                  if (image == null && t(title) == null) return toast('Add an image or a title', error: true);
                  final lv = linkType == 'none' ? null : t(link);
                  if (linkType == 'product' && lv == null) return toast('Choose a product', error: true);
                  if (linkType == 'category' && lv == null) return toast('Choose a category', error: true);
                  if (linkType == 'url' && (lv == null || !(RegExp(r'^https?://', caseSensitive: false).hasMatch(lv) || lv.startsWith('/')))) return toast('Enter a valid link starting with https:// or /', error: true);
                } else if (image == null) {
                  return toast('Banner image is required', error: true);
                }
                final payload = popup
                    ? {
                        'title': t(title), 'subtitle': t(sub), 'image_url': image, 'button_text': t(btn), 'button_link': linkType == 'url' ? t(link) : null,
                        'link_type': linkType, 'link_value': linkType == 'none' ? null : t(link), 'is_active': active,
                        'auto_minimize_seconds': int.tryParse(secs.text.trim()) ?? 5, 'updated_at': DateTime.now().toUtc().toIso8601String(),
                      }
                    : ads
                    ? {'title': t(title), 'subtitle': t(sub), 'image_url': image, 'button_text': t(btn), 'placement': placement, 'link_type': linkType, 'link_value': linkType == 'none' ? null : t(link), 'is_active': active}
                    : {'image_url': image, 'title': t(title), 'description': t(sub), 'link_type': linkType, 'link_value': linkType == 'none' ? null : t(link), 'is_active': active, 'start_date': start, 'end_date': end};
                try {
                  if (e == null) {
                    final n = rows(await db.from(widget.table).select('id')).length;
                    await db.from(widget.table).insert({...payload, 'sort_order': n});
                  } else {
                    await db.from(widget.table).update(payload).eq('id', e['id']);
                  }
                  toast('Saved');
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (err) {
                  toastError(err);
                }
              },
              child: Text(tr('Save')),
            ),
          ]),
        ),
      ),
    ));
    return r == true;
  }
}
