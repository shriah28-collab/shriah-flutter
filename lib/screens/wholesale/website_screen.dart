// Website tab (store-admin.tsx WebsiteSection): overview card, website banners (shop_banners), website ads (shop_ads),
// popup ads (shop_popup_ads) and storefront notifications (shop_notifications).
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/log.dart';
import '../../core/rules.dart' show showActionError;
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/widgets.dart';
import '../pages.dart';
import '../price_compare_screen.dart' show uploadProductFile;
import 'website_settings_screen.dart';

typedef _Row = Map<String, dynamic>;

const _parts = [('banners', 'Website Banners'), ('ads', 'Website Ads'), ('popups', 'Popup Ads'), ('notifications', 'Notifications')];

class WebsiteScreen extends StatefulWidget {
  /// banners, ads, popups or notifications; [only] shows that part alone, without the card and the tabs.
  final String? part;
  final bool only;
  const WebsiteScreen({super.key, this.part, this.only = false});
  @override
  State<WebsiteScreen> createState() => _WebsiteScreenState();
}

class _WebsiteScreenState extends State<WebsiteScreen> {
  late String part = widget.part ?? allowed.firstOrNull?.$1 ?? 'banners';
  int ads = 0;

  List<(String, String)> get allowed => _parts.where((p) => AppSession.instance.access!.can('wholesale.website.${p.$1}_manage')).toList();

  Widget get _body => switch (part) {
        'notifications' => const _Alerts(),
        'ads' => const _Items('shop_ads'),
        'popups' => const _Items('shop_popup_ads'),
        _ => const _Items('shop_banners')
      };

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
        if (!widget.only) ...[
          _Overview(onAds: (n) => safeSet(() => ads = n)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                for (final p in allowed)
                  GestureDetector(
                    key: Key('web-${p.$1}'),
                    onTap: () => setState(() => part = p.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                          color: part == p.$1 ? AppColors.card : null, borderRadius: BorderRadius.circular(12), boxShadow: part == p.$1 ? softShadow() : null),
                      child: Text('${tr(p.$2)}${p.$1 == 'ads' && ads > 0 ? ' ($ads)' : ''}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: part == p.$1 ? null : AppColors.muted)),
                    ),
                  ),
              ]),
            ),
          ),
        ],
        KeyedSubtree(key: ValueKey(part), child: _body),
      ]);
}

void openWebsiteSettings(BuildContext context, [String tab = 'branding']) => openPage(context, 'Website Settings', (_) => WebsiteSettingsBody(tab: tab));

/// WebsiteOverviewCard
class _Overview extends StatefulWidget {
  final ValueChanged<int> onAds;
  const _Overview({required this.onAds});
  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  Map ws = {};
  String? updated;
  int? banners, ads, products;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final now = DateTime.now().toUtc();
      final r = await Future.wait<dynamic>([
        db.from('website_settings').select('settings,updated_at').eq('id', 1).maybeSingle(),
        db.from('shop_banners').select('id,start_date,end_date').eq('is_active', true),
        db.from('shop_ads').select('id').eq('is_active', true),
        fetchAllRows(() => db.from('shop_products_safe').select('id').eq('is_deleted', false).order('id')),
      ]);
      DateTime? at(dynamic v) => v == null ? null : DateTime.tryParse('$v')?.toUtc();
      safeSet(() {
        ws = (r[0] as Map?)?['settings'] as Map? ?? {};
        updated = (r[0] as Map?)?['updated_at']?.toString();
        banners = rows(r[1]).where((b) => !(at(b['start_date'])?.isAfter(now) ?? false) && !(at(b['end_date'])?.isBefore(now) ?? false)).length;
        ads = rows(r[2]).length;
        products = (r[3] as List).length;
      });
      widget.onAds(ads!);
    } catch (e, st) {
      logError('website overview', e, st);
    }
  }

  Future<void> _settings(String tab) async {
    openWebsiteSettings(context, tab);
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    final settings = a.can('wholesale.more_menu.view') && a.can('wholesale.more_menu.website_settings');
    final off = ws['maintenanceMode'] == true, tone = off ? AppColors.danger : AppColors.success;
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    Widget link(String l, String tab) => Expanded(
          child: Material(
            color: AppColors.soft.withValues(alpha: .5),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _settings(tab),
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Text(tr(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)))),
          ),
        );
    Widget stat(int i, String l, String v) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            decoration: i == 0 ? null : BoxDecoration(border: Border(left: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
            child: Column(children: [
              Text(v, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              Text(tr(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))
            ]),
          ),
        );
    return Panel(
      margin: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
                  child: Icon(Lucide.globe, size: 20, color: AppColors.primary)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                        child: Text(or(ws['websiteTitle'], or(ws['companyName'], tr('Wholesale Store'))),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                    const SizedBox(width: 8),
                    TonePill('• ${tr(off ? 'Offline' : 'Live')}', tone, filled: true),
                  ]),
                  Text('shriah.shop/store', style: small),
                  if (updated != null) Text('${tr('Settings updated')} ${fmtDateTime(updated)}', style: small),
                  if (!off && ws['enableOnlineOrders'] == false)
                    Text(tr('Online orders are turned off'), style: const TextStyle(fontSize: 12, color: AppColors.warning)),
                ]),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: FilledButton.icon(
                      onPressed: () => launchUrl(Uri.parse('https://shriah.shop/store'), mode: LaunchMode.externalApplication),
                      icon: const Icon(Lucide.externalLink, size: 16),
                      label: FitText(tr('Visit Website')))),
              if (settings) ...[
                const SizedBox(width: 8),
                Expanded(
                    child: OutlinedButton.icon(
                        key: const Key('web-settings'),
                        onPressed: () => _settings('branding'),
                        icon: const Icon(Lucide.settings2, size: 16),
                        label: FitText(tr('Website Settings'))))
              ],
            ]),
            if (settings) ...[
              const SizedBox(height: 8),
              Row(children: [link('Branding & Text', 'branding'), const SizedBox(width: 8), link('WhatsApp Order Number', 'orders')])
            ],
          ]),
        ),
        Container(
          decoration:
              BoxDecoration(color: AppColors.soft.withValues(alpha: .3), border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
          child: Row(children: [
            stat(0, 'Status', tr(off ? 'Offline' : 'Live')),
            stat(1, 'Active banners', '${banners ?? '—'}'),
            stat(2, 'Active ads', '${ads ?? '—'}'),
            stat(3, 'Products', '${products ?? '—'}')
          ]),
        ),
      ]),
    );
  }
}

/// Heading, one line of help and the add button above a list.
Widget _head(String title, String help, String button, VoidCallback onAdd) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(title), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            Text(tr(help), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        const SizedBox(width: 10),
        FilledButton.icon(
            key: const Key('web-add'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: onAdd,
            icon: const Icon(Lucide.plus, size: 16),
            label: Text(tr(button))),
      ]),
    );

Widget _emptyBox(IconData i, String t) => Panel(
    padding: const EdgeInsets.all(30),
    child: Column(children: [
      Icon(i, size: 30, color: AppColors.muted),
      const SizedBox(height: 8),
      Text(tr(t), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))
    ]));

Widget _act(IconData i, String tip, VoidCallback? f, {Color? color}) => IconButton(
      tooltip: tr(tip),
      onPressed: f,
      icon: Icon(i, size: 16, color: f == null ? null : color),
      style: IconButton.styleFrom(
          minimumSize: const Size(36, 40), fixedSize: const Size(36, 40), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    );

class _Items extends StatefulWidget {
  final String table;
  const _Items(this.table);
  @override
  State<_Items> createState() => _ItemsState();
}

class _ItemsState extends State<_Items> {
  List<_Row>? list;
  List<_Row> products = [], categories = [];
  Object? error;
  bool get popup => widget.table == 'shop_popup_ads';
  bool get banner => widget.table == 'shop_banners';

  @override
  void initState() {
    super.initState();
    _load();
    Future.wait<dynamic>([
      fetchAllRows(() => db.from('shop_products_safe').select('id,name').eq('is_deleted', false).order('name').order('id')),
      db.from('shop_categories').select('id,name').order('sort_order'),
    ]).then(
        (r) => safeSet(() {
              products = rows(r[0]);
              categories = rows(r[1]);
            }),
        onError: (Object e, StackTrace st) => logError('website link names', e, st));
  }

  Future<void> _load() async {
    try {
      final r = rows(await db.from(widget.table).select().order('sort_order').order('created_at', ascending: false));
      safeSet(() {
        list = r;
        error = null;
      });
    } catch (e) {
      safeSet(() => error = e);
    }
  }

  Future<void> _run(Future<void> Function() job, [String? done]) async {
    try {
      await job();
      if (done != null) toast(done);
    } catch (e) {
      showActionError(e);
    }
    await _load();
  }

  /// Puts the rows in the new order and numbers them 0, 1, 2 …, so equal numbers cannot get stuck.
  Future<void> _move(int i, int by) => _run(() async {
        final l = [...list!];
        l.insert(i + by, l.removeAt(i));
        for (final (n, x) in l.indexed) {
          if (toNum(x['sort_order']) != n) await mustChange(db.from(widget.table).update({'sort_order': n}).eq('id', x['id']));
        }
      });

  Future<void> _form([_Row? e]) async {
    final next = (list ?? []).fold<int>(-1, (m, x) => toNum(x['sort_order']) > m ? toNum(x['sort_order']).toInt() : m) + 1;
    if (await pushSheet<bool>(context, (_) => _ItemForm(widget.table, e, next, products, categories)) == true) _load();
  }

  String _link(Map x) {
    final t = '${x['link_type'] ?? (x['button_link'] != null ? 'url' : 'none')}', v = x['link_value'] ?? x['button_link'];
    String name(List<_Row> l) => '${l.where((p) => p['id'] == v).firstOrNull?['name'] ?? '—'}';
    return switch (t) {
      'product' => '${tr('Product')} · ${name(products)}',
      'category' => '${tr('Category')} · ${name(categories)}',
      'url' => '${tr('Link')} · ${v ?? '—'}',
      _ => tr('No link')
    };
  }

  Widget _card(int i, _Row x) {
    final on = x['is_active'] == true, image = x['image_url']?.toString();
    DateTime? at(dynamic v) => v == null ? null : DateTime.tryParse('$v');
    final now = DateTime.now(), scheduled = banner && ((at(x['start_date'])?.isAfter(now) ?? false) || (at(x['end_date'])?.isBefore(now) ?? false));
    final showing = popup && on && list!.indexWhere((y) => y['is_active'] == true) == i;
    final sub = popup
        ? '${tr('Order')} ${x['sort_order']} · ${_link(x)} · ${toNum(x['auto_minimize_seconds']) > 0 ? '${tr('Minimizes after')} ${x['auto_minimize_seconds']}s' : tr('Stays open')}'
        : banner
            ? '${tr('Order')} ${x['sort_order']} · ${_link(x)}'
            : _link(x);
    return Panel(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(8),
      onTap: () => _form(x),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: popup ? 60 : 84,
            height: 60,
            color: AppColors.soft,
            child: (image ?? '').isEmpty
                ? Icon(popup ? Lucide.megaphone : Lucide.image, size: 18, color: AppColors.muted)
                : Image.network(image!,
                    cacheWidth: 200, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Lucide.imageOff, size: 18, color: AppColors.muted)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(or(x['title'], tr('Untitled')),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 3),
            Wrap(spacing: 4, children: [
              if (!popup && !banner)
                TonePill(tr(switch ('${x['placement']}') { 'home' => 'Home', 'success' => 'Order Success', _ => 'Both' }), AppColors.muted),
              if (!on) TonePill(tr(popup ? 'Off' : 'Inactive'), AppColors.muted, filled: true),
              if (scheduled && on) TonePill(tr('Scheduled'), AppColors.muted),
              if (showing) TonePill(tr('Showing'), AppColors.success, filled: true),
            ]),
          ]),
        ),
        Column(children: [
          _act(Lucide.chevronUp, 'Move up', i == 0 ? null : () => _move(i, -1)),
          _act(Lucide.chevronDown, 'Move down', i == list!.length - 1 ? null : () => _move(i, 1))
        ]),
        Column(children: [
          _act(on ? Lucide.eye : Lucide.eyeOff, on ? 'Turn off' : 'Turn on',
              () => _run(() async => await mustChange(db.from(widget.table).update({'is_active': !on}).eq('id', x['id'])))),
          _act(Lucide.trash2, 'Delete', () async {
            if (!await confirm(context, popup ? 'Delete popup ad?' : 'Delete banner?', message: 'This cannot be undone.', ok: 'Delete', danger: true)) return;
            await _run(() async => await mustChange(db.from(widget.table).delete().eq('id', x['id'])), 'Deleted');
          }, color: AppColors.danger),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (popup)
          _head('Popup Ads', 'Shown when a customer opens the website, then shrink to a small floating badge.', 'Add Popup', _form)
        else if (banner)
          _head('Website Banners', 'Shown on the customer storefront top carousel.', 'Add Banner', _form)
        else
          _head('Banner ads', 'Simple banners for the home page and order success page.', 'New banner', _form),
        if (error != null)
          ErrorView(error!, onRetry: _load)
        else if (list == null)
          const Loading()
        else if (list!.isEmpty)
          _emptyBox(popup ? Lucide.megaphone : Lucide.image, popup ? 'No popup ads yet.' : 'No banners yet. Add your first banner.')
        else
          for (final (i, x) in list!.indexed) _card(i, x),
      ]);
}

class _ItemForm extends StatefulWidget {
  final String table;
  final _Row? old;
  final int next;
  final List<_Row> products, categories;
  const _ItemForm(this.table, this.old, this.next, this.products, this.categories);
  @override
  State<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<_ItemForm> {
  bool get popup => widget.table == 'shop_popup_ads';
  bool get banner => widget.table == 'shop_banners';
  late final e = widget.old;
  late final title = TextEditingController(text: '${e?['title'] ?? ''}'),
      sub = TextEditingController(text: '${(banner ? (e?['description']) : (e?['subtitle'])) ?? ''}');
  late final button = TextEditingController(text: '${e?['button_text'] ?? ''}'),
      url = TextEditingController(text: linkType == 'url' ? '${e?['link_value'] ?? e?['button_link'] ?? ''}' : '');
  late final secs = TextEditingController(text: '${e?['auto_minimize_seconds'] ?? 5}'),
      order = TextEditingController(text: '${e?['sort_order'] ?? widget.next}');
  late String linkType = '${e?['link_type'] ?? (e?['button_link'] != null ? 'url' : 'none')}', placement = '${e?['placement'] ?? 'home'}';
  late String? target = linkType == 'product' || linkType == 'category' ? (e?['link_value'])?.toString() : null, image = e?['image_url']?.toString();
  late String? start = _day(e?['start_date']), end = _day(e?['end_date']);
  late bool active = e == null || e!['is_active'] == true;
  bool busy = false;

  static String? _day(dynamic v) => parseTs(v) == null ? null : ymd(parseTs(v)!);

  /// Unchanged days keep the exact time that was set on the web.
  String? _time(String? day, dynamic before, String clock) => day == null
      ? null
      : day == _day(before)
          ? '$before'
          : '${day}T$clock+03:00';

  @override
  void dispose() {
    for (final c in [title, sub, button, url, secs, order]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final f = await pickAttachment(context, allowPdf: false);
    if (f == null) return;
    safeSet(() => busy = true);
    try {
      final u = await uploadProductFile(f);
      safeSet(() => image = u);
    } catch (err) {
      toastError(err);
    }
    safeSet(() => busy = false);
  }

  Future<void> _save() async {
    String? t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final link = linkType == 'none'
        ? null
        : linkType == 'url'
            ? t(url)
            : target;
    if (popup ? image == null && t(title) == null : image == null) return toast(popup ? 'Add an image or a title' : 'Banner image is required', error: true);
    if (linkType == 'product' && link == null) return toast('Choose a product', error: true);
    if (linkType == 'category' && link == null) return toast('Choose a category', error: true);
    if (linkType == 'url' && (link == null || !(RegExp(r'^https?://', caseSensitive: false).hasMatch(link) || link.startsWith('/'))))
      return toast('Enter a valid link starting with https:// or /', error: true);
    setState(() => busy = true);
    final payload = <String, dynamic>{
      'title': t(title),
      'image_url': image,
      'link_type': linkType,
      'link_value': link,
      'is_active': active,
      'sort_order': int.tryParse(order.text.trim()) ?? 0,
      if (banner) ...{'description': t(sub), 'start_date': _time(start, e?['start_date'], '00:00:00'), 'end_date': _time(end, e?['end_date'], '23:59:59')},
      if (!banner && !popup) ...{'subtitle': t(sub), 'button_text': t(button), 'placement': placement},
      if (popup) ...{
        'subtitle': t(sub),
        'button_text': t(button),
        'button_link': linkType == 'url' ? link : null,
        'auto_minimize_seconds': int.tryParse(secs.text.trim()) ?? 5,
        'updated_at': DateTime.now().toUtc().toIso8601String()
      },
    };
    try {
      if (e == null) {
        await db.from(widget.table).insert(payload);
      } else {
        await mustChange(db.from(widget.table).update(payload).eq('id', e!['id']));
      }
      toast('Saved');
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      showActionError(err);
      safeSet(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = linkType == 'product' ? widget.products : widget.categories;
    return Scaffold(
      appBar: SheetBar(
          title: Text(tr(popup
              ? (e == null ? 'Add Popup' : 'Edit Popup')
              : e == null
                  ? 'Add Banner'
                  : 'Edit Banner'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
        Labeled(
          tr(popup ? 'Image' : 'Banner image *'),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: busy ? null : _pick,
            child: Container(
              height: 150,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                  color: AppColors.soft.withValues(alpha: .35), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Stack(fit: StackFit.expand, children: [
                if (image == null)
                  Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Lucide.imagePlus, size: 27, color: AppColors.muted),
                    const SizedBox(height: 4),
                    Text(tr('Tap to add an image'), style: TextStyle(fontSize: 12, color: AppColors.muted))
                  ])
                else ...[
                  Image.network(image!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Lucide.imageOff, color: AppColors.muted)),
                  Positioned(right: 8, top: 8, child: RoundClose(onTap: () => setState(() => image = null))),
                ],
                if (busy) ColoredBox(color: AppColors.background.withValues(alpha: .6), child: const Loading()),
              ]),
            ),
          ),
        ),
        Labeled(tr('Title (optional)'),
            child: TextField(key: const Key('web-title'), controller: title, decoration: InputDecoration(hintText: tr('e.g. Mega Sale')))),
        Labeled(tr(banner ? 'Description (optional)' : 'Subtitle (optional)'),
            child: TextField(controller: sub, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Short message')))),
        if (!banner) Labeled(tr('Button text (optional)'), child: TextField(controller: button)),
        if (!banner && !popup)
          Labeled(tr('Show on'),
              child: SelectBox(
                  value: placement,
                  options: const [('home', 'Home page'), ('success', 'Order success page'), ('both', 'Both')],
                  onChanged: (v) => setState(() => placement = v))),
        Labeled(
          tr('Link type'),
          child: SelectBox(
            value: linkType,
            options: const [('none', 'No link'), ('product', 'Product'), ('category', 'Category'), ('url', 'External URL')],
            onChanged: (v) => setState(() {
              linkType = v;
              target = null;
            }),
          ),
        ),
        if (linkType == 'product' || linkType == 'category')
          Labeled(tr(linkType == 'product' ? 'Choose product' : 'Choose category'),
              child: SelectBox(
                  value: target,
                  hint: linkType == 'product' ? 'Select product' : 'Select category',
                  options: [for (final x in names) ('${x['id']}', '${x['name']}')],
                  onChanged: (v) => setState(() => target = v))),
        if (linkType == 'url')
          Labeled('URL', child: TextField(controller: url, keyboardType: TextInputType.url, decoration: const InputDecoration(hintText: 'https://…'))),
        if (banner)
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final (i, l, v, set) in [
              (0, 'Start date (optional)', start, (String? x) => start = x),
              (1, 'End date (optional)', end, (String? x) => end = x)
            ]) ...[
              if (i == 1) const SizedBox(width: 8),
              Expanded(
                child: Labeled(
                  tr(l),
                  child: Row(children: [
                    Expanded(child: DateField(future: true, label: '', value: v ?? '', onChanged: (x) => setState(() => set(x)))),
                    if (v != null) _act(Lucide.x, 'Clear', () => setState(() => set(null))),
                  ]),
                ),
              ),
            ],
          ]),
        if (popup) Labeled(tr('Shrink to badge after (seconds)'), child: TextField(controller: secs, keyboardType: TextInputType.number)),
        Labeled(tr('Display order'), child: TextField(controller: order, keyboardType: TextInputType.number)),
        SwitchRow(title: Text(tr('Active')), value: active, onChanged: (v) => setState(() => active = v)),
      ]),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel')))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: busy ? null : _save, child: Text(tr('Save')))),
        ]),
      ),
    );
  }
}

/// NotificationsTab (components/store-admin/notifications-tab.tsx) — storefront alerts in shop_notifications.
const _alertTypes = {'offer': 'Offer', 'stock': 'Stock update', 'new_product': 'New product', 'important': 'Important'};

class _Alerts extends StatefulWidget {
  const _Alerts();
  @override
  State<_Alerts> createState() => _AlertsState();
}

class _AlertsState extends State<_Alerts> {
  List<_Row>? list;
  Object? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = rows(await db.from('shop_notifications').select().order('created_at', ascending: false));
      safeSet(() {
        list = r;
        error = null;
      });
    } catch (e) {
      safeSet(() => error = e);
    }
  }

  Future<void> _form([_Row? n]) async {
    final title = TextEditingController(text: '${n?['title'] ?? ''}'), msg = TextEditingController(text: '${n?['message'] ?? ''}');
    var type = '${n?['type'] ?? 'important'}';
    var active = n?['is_active'] != false, pinned = n?['is_pinned'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => SheetDialog(
          title: Text(tr(n == null ? 'New notification' : 'Edit notification')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Labeled(tr('Title *'), child: TextField(controller: title)),
              Labeled(tr('Message'), child: TextField(controller: msg, minLines: 3, maxLines: 5)),
              Labeled(tr('Type'),
                  child: SelectBox(value: type, options: [for (final e in _alertTypes.entries) (e.key, e.value)], onChanged: (v) => set(() => type = v))),
              Row(children: [
                Expanded(child: SwitchRow(title: Text(tr('Active')), value: active, onChanged: (v) => set(() => active = v))),
                const SizedBox(width: 8),
                Expanded(
                    child: SwitchRow(
                        title: Text(tr('Pinned (banner)'), maxLines: 1, overflow: TextOverflow.ellipsis),
                        value: pinned,
                        onChanged: (v) => set(() => pinned = v))),
              ]),
            ]),
          ),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
            SaveButton(
              onPressed: () async {
                if (title.text.trim().isEmpty) return toast('Title required', error: true);
                final payload = {
                  'title': title.text.trim(),
                  'message': msg.text.trim().isEmpty ? null : msg.text.trim(),
                  'type': type,
                  'is_active': active,
                  'is_pinned': pinned
                };
                try {
                  if (n == null) {
                    await db.from('shop_notifications').insert(payload);
                  } else {
                    await mustChange(db.from('shop_notifications').update(payload).eq('id', n['id']));
                  }
                  toast('Saved');
                  if (d.mounted) Navigator.pop(d, true);
                } catch (e) {
                  showActionError(e);
                }
              },
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(onPressed: _form, icon: const Icon(Lucide.plus, size: 16), label: Text(tr('New notification')))),
        ),
        if (error != null)
          ErrorView(error!, onRetry: _load)
        else if (list == null)
          const Loading()
        else if (list!.isEmpty)
          _emptyBox(Lucide.bell, 'No alerts yet'),
        for (final n in list ?? const <_Row>[])
          Panel(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            onTap: () => _form(n),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${n['title']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                    TonePill(tr(_alertTypes[n['type']] ?? '${n['type']}'), AppColors.muted),
                    if (n['is_pinned'] == true) TonePill(tr('Pinned'), AppColors.primary, filled: true),
                    if (n['is_active'] == false) TonePill(tr('Inactive'), AppColors.muted),
                  ]),
                  if ('${n['message'] ?? ''}'.isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('${n['message']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                ]),
              ),
              _act(Lucide.pencil, 'Edit', () => _form(n)),
              _act(Lucide.trash2, 'Delete', () async {
                if (!await confirm(context, 'Delete this notification?', ok: 'Delete', danger: true)) return;
                try {
                  await mustChange(db.from('shop_notifications').delete().eq('id', n['id']));
                } catch (e) {
                  showActionError(e);
                }
                _load();
              }, color: AppColors.danger),
            ]),
          ),
      ]);
}
