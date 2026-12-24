part of 'website_screen.dart';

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
    if (linkType == 'url' && (link == null || !(RegExp(r'^https?://', caseSensitive: false).hasMatch(link) || link.startsWith('/')))) {
      return toast('Enter a valid link starting with https:// or /', error: true);
    }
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
