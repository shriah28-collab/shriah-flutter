// Price Compare helpers with a screen: product picker, Matching Rules, Multi Scan
// (web product-picker-dialog.tsx, match-rules-dialog.tsx and the Multi Scan part of routes/_app/price-compare.tsx).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../ui/lucide.dart';
import '../core/ai.dart';
import '../core/calc.dart' show fetchAllRows;
import '../core/company_dir.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/pc_search.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/price_compare.dart';
import '../logic/price_search.dart';
import '../ui/voice.dart';
import '../ui/widgets.dart';
import '../core/image_store.dart';

Widget pcThumb(dynamic url, double size) => ClipRRect(
      borderRadius: BorderRadius.circular(size * .24),
      child: Container(
        width: size,
        height: size,
        color: AppColors.soft,
        child: '${url ?? ''}'.isEmpty
            ? Icon(Lucide.package, size: size * .45, color: AppColors.muted)
            : Image(image: StoredImage('$url'), fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Lucide.package, size: size * .45, color: AppColors.muted)),
      ),
    );

/// Search box with the products it finds below.
class _ProductSearch extends StatefulWidget {
  final void Function(Map<String, dynamic> p) onPick;
  final int limit;
  final bool showAll;
  const _ProductSearch({required this.onPick, this.limit = 8, this.showAll = false});
  @override
  State<_ProductSearch> createState() => _ProductSearchState();
}

class _ProductSearchState extends State<_ProductSearch> {
  final q = TextEditingController();
  List<Map<String, dynamic>>? found;
  Timer? _wait;
  int _ask = 0;

  @override
  void initState() {
    super.initState();
    if (widget.showAll) _run();
  }

  @override
  void dispose() {
    _wait?.cancel();
    q.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final ask = ++_ask, text = q.text.trim();
    if (text.isEmpty && !widget.showAll) return safeSet(() => found = null);
    try {
      final r = await PcSearch.instance.search(text, limit: widget.limit);
      if (ask == _ask) safeSet(() => found = r);
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          key: const Key('pcs-find'),
          controller: q,
          decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 20), hintText: tr('Search product…')),
          onChanged: (_) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 250), _run);
          },
        ),
        const SizedBox(height: 8),
        for (final (i, p) in (found ?? const <Map<String, dynamic>>[]).indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              key: Key('pcs-hit-$i'),
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: AppColors.border)),
              leading: pcThumb(p['image_url'], 36),
              title: Text('${p['name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              onTap: () => widget.onPick(p),
            ),
          ),
        if (found != null && found!.isEmpty) Padding(padding: const EdgeInsets.all(6), child: Text(tr('No products found.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
      ]);
}

/// Pick one existing product; null when closed.
Future<Map<String, dynamic>?> pickPcProduct(BuildContext context) => pushSheet<Map<String, dynamic>>(context, (c) => Scaffold(
        appBar: SheetBar(title: Text(tr('Choose product'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [_ProductSearch(showAll: true, limit: 60, onPick: (p) => Navigator.pop(c, p))]),
      ));

// ---------------- AI search tags for all products (web ai-tags-panel.tsx) ----------------
class _TagQueue extends StatefulWidget {
  const _TagQueue();
  @override
  State<_TagQueue> createState() => _TagQueueState();
}

class _TagQueueState extends State<_TagQueue> {
  int? waiting, failed, total;
  bool running = false;

  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    try {
      final r = await fetchAllRows(() => db.from('price_compare_products').select('id,tag_status').order('id'));
      int n(Set<String> s) => r.where((p) => s.contains('${p['tag_status'] ?? 'pending'}')).length;
      safeSet(() {
        total = r.length;
        waiting = n({'pending', 'processing'});
        failed = n({'failed'});
      });
    } catch (e, st) {
      logError('tag queue', e, st);
    }
  }

  /// Two products per call, until none is left, the person stops it or the page is closed.
  Future<void> _run() async {
    setState(() => running = true);
    var bad = 0;
    try {
      while (mounted && running) {
        final r = await callAi('ai_tag_batch', {'limit': 2});
        if (toNum(r['processed']) == 0) break;
        bad = toNum(r['done']) == 0 ? bad + 1 : 0;
        await _count();
        if (bad >= 3) throw Exception(tr('AI stopped: several products failed in a row.'));
      }
    } catch (e) {
      toastError(e);
    }
    PcSearch.instance.reset();
    safeSet(() => running = false);
  }

  @override
  Widget build(BuildContext context) => total == null
      ? const SizedBox.shrink()
      : Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('AI search tags'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('$total ${tr('products')} · $waiting ${tr('waiting')} · $failed ${tr('failed')}', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
            if (waiting! > 0) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('mr-tags-run'),
                onPressed: running ? () => setState(() => running = false) : _run,
                icon: Icon(running ? Lucide.x : Lucide.sparkles, size: 17),
                label: Text(tr(running ? 'Stop' : 'Make tags for waiting products')),
              ),
              Text(tr('Uses AI credit: about 0.01 USD per product.'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ]),
        );
}

// ---------------- Matching Rules ----------------
const _ruleKinds = [
  ('same', 'Same meaning', 'These words mean the same product word.', 'e.g. THOWEEL, TOWEL'),
  ('must', 'Must match', 'If one name has this word and the other not, they are different products.', 'e.g. ZERO'),
  ('ignore', 'Ignore', 'Not counted when names are compared.', 'e.g. NEW'),
];

/// Matching Rules (voice & names). Pops with true when a product was changed.
class MatchRulesScreen extends StatefulWidget {
  const MatchRulesScreen({super.key});
  @override
  State<MatchRulesScreen> createState() => _MatchRulesScreenState();
}

class _MatchRulesScreenState extends State<MatchRulesScreen> {
  Map<String, dynamic>? product;
  List<Map<String, dynamic>> rules = [], voice = [], names = [], tags = [];
  bool saving = false, changed = false, tagging = false;
  final reading = TextEditingController(), say = TextEditingController(), tag = TextEditingController();
  final words = {for (final k in _ruleKinds) k.$1: TextEditingController()};

  @override
  void initState() {
    super.initState();
    _loadRules();
  }

  @override
  void dispose() {
    for (final c in [reading, say, tag, ...words.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _rows(String table, String cols, {String? order}) async {
    try {
      var q = db.from(table).select(cols);
      if (product != null && order == null) q = q.eq('product_id', product!['id']);
      return List<Map<String, dynamic>>.from(order == null ? await q.limit(1000) : await q.order(order).limit(1000));
    } catch (e, st) {
      logError('match rules $table', e, st);
      return [];
    }
  }

  Future<void> _loadRules() async {
    final r = await _rows('price_compare_match_rules', 'id,kind,words', order: 'created_at');
    safeSet(() => rules = r);
  }

  Future<void> _loadProduct() async {
    final id = product?['id'];
    final r = await Future.wait([
      loadVoiceMemory(productId: '$id').catchError((Object e, StackTrace st) {
        logError('voice names', e, st);
        return <Map<String, dynamic>>[];
      }),
      _rows('price_compare_name_aliases', 'id,invoice_name'),
      _rows('price_compare_ai_tags', 'id,tag,source,enabled'),
    ]);
    if (product?['id'] != id) return;
    safeSet(() {
      voice = r[0];
      names = r[1];
      tags = r[2]..sort((a, b) => '${a['tag']}'.compareTo('${b['tag']}'));
    });
  }

  String get _suggestion => product == null ? '' : cachedLocalName('${product!['name']}');

  void _choose(Map<String, dynamic>? p) {
    FocusScope.of(context).unfocus();
    setState(() {
      product = p;
      voice = names = tags = [];
      say.clear();
      tag.clear();
      reading.text = p == null ? '' : ('${p['ar_reading'] ?? ''}'.isNotEmpty ? '${p['ar_reading']}' : _suggestion);
    });
    if (p != null) _loadProduct();
  }

  /// Runs a change, then loads the lists again.
  Future<void> _do(Future<void> Function() f, {bool global = false}) async {
    try {
      await f();
      PcSearch.instance.reset();
      await (global ? _loadRules() : _loadProduct());
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _delete(String table, dynamic id, {bool global = false}) => _do(() => db.from(table).delete().eq('id', id), global: global);

  Future<void> _saveReading() async {
    final next = reading.text.trim(), p = product!;
    if (next == '${p['ar_reading'] ?? ''}') return toast('Nothing to change');
    setState(() => saving = true);
    try {
      final r = await db.rpc('pc_save_product', params: {'_request': uuidV4(), '_id': p['id'], '_product': {'ar_reading': next.isEmpty ? null : next}, '_changes': []});
      product = Map<String, dynamic>.from((r is List ? r.first : r) as Map);
      changed = true;
      PcSearch.instance.reset();
      toast('Saved');
    } catch (e) {
      toastError(e);
    }
    safeSet(() => saving = false);
  }

  Widget _chip(String text, {bool own = false, bool off = false, VoidCallback? onTap, required VoidCallback onRemove}) => InputChip(
        label: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: off ? AppColors.muted : (own ? AppColors.primary : null), decoration: off ? TextDecoration.lineThrough : null)),
        backgroundColor: own && !off ? AppColors.primary.withValues(alpha: .1) : AppColors.soft,
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        onDeleted: onRemove,
        deleteIcon: const Icon(Lucide.x, size: 15),
      );

  Widget _section(String title, String help, List<Widget> children) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr(title), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(tr(help), style: TextStyle(fontSize: 11, color: AppColors.muted)),
          const SizedBox(height: 8),
          ...children,
        ]),
      );

  Widget _chips(List<Widget> list) => list.isEmpty ? Text(tr('None yet'), style: TextStyle(fontSize: 11, color: AppColors.muted)) : Wrap(spacing: 6, runSpacing: 2, children: list);

  Widget _addRow(String key, TextEditingController c, String hint, Future<void> Function() add, {Widget? mic}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: TextField(key: Key('mr-$key'), controller: c, decoration: InputDecoration(hintText: tr(hint), isDense: true), onSubmitted: (_) => add())),
          if (mic != null) mic,
          const SizedBox(width: 6),
          IconButton.filled(key: Key('mr-$key-add'), icon: const Icon(Lucide.plus, size: 20), onPressed: add),
        ]),
      );

  Iterable<String> _split(TextEditingController c) => c.text.split(RegExp(r'[,،=\n]+')).map((s) => s.trim()).where((s) => s.isNotEmpty);

  /// New AI tags for this product; tags typed by hand stay.
  Future<void> _aiTags() async {
    final id = '${product!['id']}';
    setState(() => tagging = true);
    await _do(() async {
      final r = await callAi('ai_tag_batch', {'limit': 1, 'productId': id});
      if (toNum(r['done']) == 0) throw Exception(tr('AI could not make good tags for this product.'));
      toast('Saved');
    });
    safeSet(() => tagging = false);
  }

  Future<void> _addVoice() async {
    if (_split(say).isEmpty) return;
    final phrases = _split(say).toList();
    await _do(() async {
      await teachVoice('${product!['id']}', phrases);
      say.clear();
      toast('Saved');
    });
  }

  Future<void> _addRule(String kind) async {
    final c = words[kind]!, list = _split(c).toList();
    if (list.isEmpty) return;
    await _do(() async {
      if (kind == 'same') {
        await addMatchRule(kind, list);
      } else {
        for (final w in list) {
          await addMatchRule(kind, [w]);
        }
      }
      c.clear();
    }, global: true);
  }

  @override
  Widget build(BuildContext context) {
    final p = product;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, changed);
      },
      child: Scaffold(
        appBar: SheetBar(title: Text(tr('Matching Rules'))),
        bottomNavigationBar: p == null
            ? null
            : FormFooter(FilledButton(key: const Key('mr-save'), onPressed: saving ? null : _saveReading, child: Text(tr(saving ? 'Saving…' : 'Save all changes')))),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          if (p == null)
            _ProductSearch(onPick: _choose)
          else ...[
            Panel(
              borderColor: AppColors.primary.withValues(alpha: .3),
              child: Row(children: [
                pcThumb(p['image_url'], 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p['name']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    Text(tr('Selected once · used for all sections below'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
                  ]),
                ),
                TextButton(onPressed: () => _choose(null), child: Text(tr('Change'))),
              ]),
            ),
            _section('1 · Voice names', 'Tap the microphone and say it the way people say it, or type. Several with commas. Then tap +.', [
              _chips([
                for (final v in voice)
                  _chip('${v['heard'] ?? v['heard_key']}${v['manual'] != true && toNum(v['hits']) > 1 ? ' ×${v['hits']}' : ''}', own: v['manual'] == true, onRemove: () => _delete('price_compare_voice_aliases', v['id'])),
              ]),
              _addRow('voice', say, 'What people say…', _addVoice, mic: MicButton(onHeard: (h) => setState(() => say.text = {..._split(say), ...h}.join(', ')))),
              const SizedBox(height: 4),
              Text(tr('Blue = taught here · grey = learned from searches'), style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
            ]),
            _section('2 · Arabic reading (Bangla)', 'Shown as the main name in Bangla mode and used in search', [
              TextField(key: const Key('mr-reading'), controller: reading, maxLength: 200, minLines: 1, maxLines: 2, decoration: const InputDecoration(counterText: '')),
              if (_suggestion.isNotEmpty)
                Row(children: [
                  Expanded(child: Text('${tr('Suggestion')}: $_suggestion', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted))),
                  TextButton(onPressed: () => setState(() => reading.text = _suggestion), child: Text(tr('Use'))),
                ]),
            ]),
            _section('3 · Invoice names', 'How invoices write this product · made when you link a name during Import', [
              _chips([for (final n in names) _chip('${n['invoice_name']}', onRemove: () => _delete('price_compare_name_aliases', n['id']))]),
            ]),
            _section('4 · Search tags', 'Blue = typed by you · grey = AI · tap a tag to turn it off', [
              _chips([
                for (final t in tags)
                  _chip(
                    '${t['tag']}',
                    own: t['source'] == 'manual',
                    off: t['enabled'] == false,
                    onTap: () => _do(() => db.from('price_compare_ai_tags').update({'enabled': t['enabled'] == false}).eq('id', t['id'])),
                    onRemove: () => _delete('price_compare_ai_tags', t['id']),
                  ),
              ]),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('mr-ai-tags'),
                  onPressed: tagging ? null : _aiTags,
                  icon: const Icon(Lucide.sparkles, size: 16),
                  label: Text(tr(tagging ? 'AI is making tags…' : 'Make tags with AI')),
                ),
              ),
              _addRow('tag', tag, 'Add your own tag…', () async {
                if (tag.text.trim().isEmpty) return;
                await _do(() async {
                  await addManualTag('${p['id']}', tag.text);
                  tag.clear();
                });
              }),
            ]),
          ],
          if (p == null && AppSession.instance.access!.isAdmin) const _TagQueue(),
          Panel(
            padding: EdgeInsets.zero,
            child: Material(type: MaterialType.transparency, child: ExpansionTile(
              key: const Key('mr-global'),
              shape: const Border(),
              title: Text(tr('Global word rules (all products)'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              subtitle: Text(tr('Used by Import from Invoice (“Looks like: …”).'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
              childrenPadding: const EdgeInsets.all(12),
              children: [
                for (final (kind, title, help, hint) in _ruleKinds)
                  _section(title, help, [
                    _chips([
                      for (final r in rules.where((r) => r['kind'] == kind)) _chip((r['words'] as List).join(' = '), onRemove: () => _delete('price_compare_match_rules', r['id'], global: true)),
                    ]),
                    _addRow(kind, words[kind]!, hint, () => _addRule(kind)),
                  ]),
              ],
            )),
          ),
        ]),
      ),
    );
  }
}

// ---------------- Multi Scan ----------------
/// What the person chose in the Multi Scan list: open this product, or add the barcode as a new one.
typedef ScanChoice = ({Map<String, dynamic>? open, String? add});

class MultiScanScreen extends StatefulWidget {
  final ScanSession session;
  final bool canAdd;
  final Future<Map<String, List<Map<String, dynamic>>>> Function(List<String> ids) prices;
  const MultiScanScreen({super.key, required this.session, required this.canAdd, required this.prices});
  @override
  State<MultiScanScreen> createState() => _MultiScanScreenState();
}

class _MultiScanScreenState extends State<MultiScanScreen> {
  final cam = MobileScannerController(detectionSpeed: DetectionSpeed.normal, detectionTimeoutMs: 400, formats: const [BarcodeFormat.all]);
  final _busy = <String>{};
  final by = <String, List<Map<String, dynamic>>>{};
  bool review = false;
  ScanSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    _loadPrices();
  }

  @override
  void dispose() {
    cam.dispose();
    super.dispose();
  }

  Future<void> _loadPrices() async {
    final ids = [for (final i in s.items) if (i.product != null && !by.containsKey('${i.product!['id']}')) '${i.product!['id']}'];
    if (ids.isEmpty) return;
    try {
      final r = await widget.prices(ids);
      safeSet(() {
        for (final id in ids) {
          by[id] = r[id] ?? const [];
        }
      });
    } catch (e, st) {
      logError('multi scan prices', e, st);
    }
  }

  Future<void> _code(String code) async {
    if (!s.ready(code, DateTime.now()) || !_busy.add(code)) return;
    try {
      final known = s.find(code);
      final hit = known != null ? known.product : (await db.from('price_compare_products').select(pcProductCols).eq('barcode', code).limit(1)).firstOrNull;
      safeSet(() => s.add(code, hit, DateTime.now()));
      _loadPrices();
    } catch (e) {
      toast('Barcode lookup failed. Scan it again.', error: true);
    } finally {
      _busy.remove(code);
    }
  }

  String _best(ScanItem i) {
    final low = lowestOf(by['${i.product!['id']}'] ?? const [], pcsOf(i.product!));
    return low == null ? tr('No price yet') : '${tr('Best')} ${low.lowest.toStringAsFixed(2)}/${tr(low.unit)} · ${CompanyDirectory.instance.label(low.company)}';
  }

  Widget _count(String label, int n, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [Text(tr(label), style: TextStyle(fontSize: 11, color: AppColors.muted)), Text('$n', style: const TextStyle(fontWeight: FontWeight.w700))]),
        ),
      );

  Widget _list() => ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [_count('Scanned', s.scanned, AppColors.muted), _count('Matched', s.matched, const Color(0xFF10B981)), _count('Not found', s.notFound, AppColors.danger)]),
        const SizedBox(height: 8),
        if (s.items.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(tr('Nothing scanned yet.'), style: TextStyle(color: AppColors.muted))),
        for (final i in s.items.reversed)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(i.product == null ? tr('Not found') : packName('${i.product!['name']}', pcsOf(i.product!)), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: i.product == null ? AppColors.danger : null)),
            subtitle: Text('${i.product == null ? '' : '${_best(i)} · '}${i.code}', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
            onTap: i.product == null ? null : () => Navigator.pop<ScanChoice>(context, (open: i.product, add: null)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (i.product == null && widget.canAdd) TextButton(onPressed: () => Navigator.pop<ScanChoice>(context, (open: null, add: i.code)), child: Text(tr('Add Product'))),
              IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Lucide.minus, size: 18), onPressed: i.qty == 1 ? null : () => setState(() => s.change(i.code, -1))),
              Text('${i.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Lucide.plus, size: 18), onPressed: () => setState(() => s.change(i.code, 1))),
              IconButton(visualDensity: VisualDensity.compact, tooltip: tr('Remove'), icon: const Icon(Lucide.x, size: 18), onPressed: () => setState(() => s.remove(i.code))),
            ]),
          ),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr('Multi Scan')), actions: [IconButton(tooltip: tr('Flash'), icon: const Icon(Lucide.zap), onPressed: () => cam.toggleTorch())]),
        body: Column(children: [
          if (!review)
            SizedBox(
              height: 230,
              child: MobileScanner(
                controller: cam,
                errorBuilder: (c, e, _) => Center(child: Text(tr('Camera not available'))),
                onDetect: (cap) {
                  for (final b in cap.barcodes) {
                    final v = (b.rawValue ?? '').trim();
                    if (v.isNotEmpty) _code(v);
                  }
                },
              ),
            ),
          Expanded(child: _list()),
        ]),
        bottomNavigationBar: FooterBar([
          OutlinedButton(onPressed: s.items.isEmpty ? null : () => setState(s.undo), child: Text(tr('Undo last scan'), textAlign: TextAlign.center)),
          OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: s.items.isEmpty
                      ? null
                      : () async {
                          if (await confirm(context, 'Clear all scanned products?', message: 'This action cannot be undone.', ok: 'Clear all', danger: true)) safeSet(s.clear);
                        },
                  child: Text(tr('Clear all')),
                ),
          FilledButton(
                  key: const Key('ms-done'),
                  onPressed: () async {
                    if (!review && s.items.isNotEmpty) {
                      await cam.stop();
                      return safeSet(() => review = true);
                    }
                    Navigator.pop(context);
                  },
                  child: Text(tr(review || s.items.isEmpty ? 'Done' : 'Finish')),
                ),
        ]),
      );
}
