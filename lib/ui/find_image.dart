// Find Image (web components/find-product-image-dialog.tsx): product pictures from the web, saved in the shop's own storage.
import 'package:flutter/material.dart';

import '../core/ai.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/theme.dart';
import '../logic/find_image.dart';
import 'lucide.dart';
import 'widgets.dart';

const imageSources = {'serper': 'Serper', 'serpapi': 'SerpApi', 'brave': 'Brave', 'duckduckgo': 'DuckDuckGo', 'bing': 'Bing'};

class _Found {
  final List<FoundImage> list;
  final String? next;
  final String note;
  final bool allOff;
  const _Found(this.list, this.next, this.note, this.allOff);
}

/// Results of this session: opening Find Image again for the same words spends no search.
final Map<String, _Found> _kept = {};

Future<_Found> _search(String text, {String? source}) async {
  final key = text.trim().toLowerCase();
  if (source == null && _kept[key] != null) return _kept[key]!;
  final r = await callAi('img_search', {'text': text.trim(), if (source != null) 'provider': source});
  final list = [for (final x in (r['suggestions'] as List? ?? const []).whereType<Map>()) FoundImage.of(x)].where((x) => x.image.startsWith('http')).toList();
  final note = switch (r['from']) { 'library' => tr('Pictures you saved before — no credit used.'), 'cache' => tr('Saved earlier — no credit used.'), _ => '${r['note'] ?? ''}' };
  final f = _Found(list, r['next']?.toString(), note, r['allOff'] == true);
  if (list.isNotEmpty) _kept[key] = f;
  return f;
}

Future<String> _keep(FoundImage x, String query) async => '${(await callAi('img_save', {
      'url': x.image,
      if (x.thumbnail != x.image && x.thumbnail.startsWith('http')) 'fallbackUrl': x.thumbnail,
      'queryText': query.trim(),
      if (x.title.isNotEmpty) 'title': x.title.length > 300 ? x.title.substring(0, 300) : x.title,
    }))['url']}';

/// Finds and saves the best picture without asking; null when nothing good was found.
Future<String?> autoFindImage(String query) async {
  if (query.trim().isEmpty) return null;
  final f = await _search(query);
  for (final x in rankImages(f.list).take(3)) {
    try {
      return await _keep(x, query);
    } catch (e, st) {
      logError('find image save', e, st); // that website blocks downloads: try the next picture
    }
  }
  return null;
}

/// Lets the person choose; the saved picture's address, or null when closed.
Future<String?> pickWebImage(BuildContext context, String query) => showSheet<String>(context, (_) => _FindImage(query));

class _FindImage extends StatefulWidget {
  final String query;
  const _FindImage(this.query);
  @override
  State<_FindImage> createState() => _FindImageState();
}

class _FindImageState extends State<_FindImage> {
  late final q = TextEditingController(text: widget.query);
  final broken = <String>{};
  _Found? found;
  bool busy = false, bigOnly = false;
  String? saving, error;
  int shown = 6;

  @override
  void initState() {
    super.initState();
    if (widget.query.trim().isNotEmpty) _run();
  }

  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  Future<void> _run({String? source}) async {
    final text = q.text.trim();
    if (busy || text.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
      if (source == null) {
        found = null;
        shown = 6;
      }
    });
    try {
      final f = await _search(text.length > 200 ? text.substring(0, 200) : text, source: source);
      safeSet(() => found = f);
    } catch (e, st) {
      logError('find image', e, st);
      safeSet(() => error = friendlyError(e));
    }
    safeSet(() => busy = false);
  }

  Future<void> _pick(FoundImage x) async {
    if (saving != null) return;
    setState(() => saving = x.image);
    try {
      final url = await _keep(x, q.text);
      toast('Image added');
      if (mounted) Navigator.pop(context, url);
    } catch (e) {
      toastError(e);
      safeSet(() => saving = null);
    }
  }

  Widget _tile(FoundImage x) => ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Material(
          color: Colors.white,
          child: InkWell(
            onTap: () => _pick(x),
            child: Stack(fit: StackFit.expand, children: [
              Image.network(x.thumbnail, fit: BoxFit.contain, errorBuilder: (_, __, ___) {
                WidgetsBinding.instance.addPostFrameCallback((_) => safeSet(() => broken.add(x.image)));
                return const SizedBox.shrink();
              }),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  color: Colors.black54,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(x.source, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.white)),
                ),
              ),
              if (saving == x.image) const ColoredBox(color: Colors.white70, child: Loading()),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final f = found;
    final all = [for (final x in f?.list ?? const <FoundImage>[]) if (!broken.contains(x.image) && (!bigOnly || x.width == 0 || x.width >= 500)) x];
    final small = TextStyle(fontSize: 11, color: AppColors.muted);
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), children: [
      Row(children: [Icon(Lucide.sparkles, size: 18, color: AppColors.primary), const SizedBox(width: 8), Text(tr('Find product image'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: TextField(key: const Key('fi-query'), controller: q, textInputAction: TextInputAction.search, decoration: InputDecoration(hintText: tr('Name, barcode or brand')), onSubmitted: (_) => _run())),
        const SizedBox(width: 8),
        IconButton.filled(key: const Key('fi-go'), tooltip: tr('Search'), onPressed: busy ? null : _run, icon: const Icon(Lucide.search, size: 20)),
      ]),
      const SizedBox(height: 12),
      if (busy) const SizedBox(height: 140, child: Loading()),
      if (error != null) Text(error!, style: const TextStyle(color: AppColors.danger)),
      if (!busy && all.isNotEmpty) ...[
        GridView.count(
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [for (final x in all.take(shown)) _tile(x)],
        ),
        const SizedBox(height: 8),
        if (all.length > shown) OutlinedButton(onPressed: () => setState(() => shown += 6), child: Text('${tr('Show more')} (${all.length - shown})')),
      ],
      if (!busy && f != null) ...[
        if (f.list.isNotEmpty) Row(children: [Checkbox(value: bigOnly, onChanged: (v) => setState(() => bigOnly = v ?? false)), Text(tr('Large pictures only'), style: small)]),
        if (all.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(tr(f.allOff ? 'All search sources are off. Turn one on in Settings → Find Image.' : 'No images found. Try a different keyword.'), textAlign: TextAlign.center)),
        if (f.note.isNotEmpty && !f.allOff) Text(f.note, style: small),
        if (f.next != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton(key: const Key('fi-next'), onPressed: () => _run(source: f.next), child: Text('${tr('Not right? Try')} ${imageSources[f.next] ?? f.next} (${tr('1 more search')})')),
          ),
      ],
      const SizedBox(height: 8),
      Text(tr('Tap a picture to use it. A copy is kept in your own storage.'), style: small),
    ]);
  }
}
