// Loads what the Price Compare search needs and keeps what people teach it (web smart-search.ts, voice.ts, tag-queue.ts, queries.ts).
import '../logic/price_search.dart';
import 'calc.dart';
import 'company_dir.dart';
import 'log.dart';
import 'session.dart';

const pcProductCols =
    'id,name,barcode,category,brand,unit,notes,image_url,sale_price,sale_price_unit,pcs_per_ctn,ar_reading,user_id,created_by_name,created_by_role,created_at';

class PcSearch {
  PcSearch._();
  static final instance = PcSearch._();
  Future<SearchIndex>? _index;
  DateTime _at = DateTime(2000);
  String? _owner;

  /// After a product, name, rule or tag changed: the next search reads everything again.
  void reset() => _index = null;

  Future<SearchIndex> index() {
    final me = AppSession.instance.user?.id;
    if (_index == null || _owner != me || DateTime.now().difference(_at).inSeconds > 60) {
      _owner = me;
      _at = DateTime.now();
      final task = _build();
      _index = task;
      task.then((_) {}, onError: (Object _) {
        if (identical(_index, task)) _index = null;
      });
    }
    return _index!;
  }

  /// Extra words only: when one of these cannot load, the search still works by name, barcode and company.
  Future<List<Map<String, dynamic>>> _extra(String what, dynamic Function() q) async {
    try {
      return await fetchAllRows(q);
    } catch (e, st) {
      logError('pc search $what', e, st);
      return const [];
    }
  }

  Future<SearchIndex> _build() async {
    final r = await Future.wait([
      fetchAllRows(() => db.from('price_compare_products').select(pcProductCols).order('created_at', ascending: false).order('id')),
      fetchAllRows(() => db.from('price_compare_records').select('product_id,supplier_name').order('id')),
      _extra('names', () => db.from('price_compare_name_aliases').select('product_id,invoice_name,item_code').order('id')),
      _extra('rules', () => db.from('price_compare_match_rules').select('kind,words').order('created_at').order('id')),
      _extra('voice', () => db.from('price_compare_voice_aliases').select('product_id,heard').order('id')),
      _extra('tags', () => db.from('price_compare_ai_tags').select('product_id,tag_key').eq('enabled', true).order('id')),
    ]);
    return SearchIndex(r[0], records: r[1], aliases: r[2], rules: MatchRules(r[3]), voice: r[4], tags: r[5], localName: cachedLocalName);
  }

  Future<List<Map<String, dynamic>>> search(String q, {int limit = 200}) async => (await index()).search(q, limit: limit);
}

// ---------------- voice names ----------------
Future<List<Map<String, dynamic>>> loadVoiceMemory({String? productId}) async {
  var q = db.from('price_compare_voice_aliases').select('id,heard_key,heard,hits,manual,product_id');
  if (productId != null) q = q.eq('product_id', productId);
  return rows(await q.order('hits', ascending: false).limit(400));
}

Future<void> learnVoice(String heard, String productId) async {
  if (voiceKey(heard).isEmpty) return;
  await db.rpc('pc_voice_learn', params: {'p_heard': heard, 'p_product': productId});
  PcSearch.instance.reset();
}

Future<void> teachVoice(String productId, Iterable<String> phrases) async {
  final byKey = {
    for (final p in phrases)
      if (voiceKey(p).isNotEmpty) voiceKey(p): p.trim()
  };
  if (byKey.isEmpty) return;
  await db.from('price_compare_voice_aliases').upsert(
    [
      for (final e in byKey.entries) {'heard_key': e.key, 'heard': e.value, 'product_id': productId, 'hits': 100, 'manual': true}
    ],
    onConflict: 'heard_key,product_id',
  );
  PcSearch.instance.reset();
}

// ---------------- matching rules ----------------
Future<void> addMatchRule(String kind, Iterable<String> words) async {
  final clean = {
    for (final w in words)
      if (w.trim().isNotEmpty) w.trim().toUpperCase()
  }.toList();
  if (clean.isEmpty) throw Exception('Write at least one word.');
  if (kind == 'same' && clean.length < 2) throw Exception('Write two or more words that mean the same.');
  await db.from('price_compare_match_rules').insert({'kind': kind, 'words': clean});
  PcSearch.instance.reset();
}

// ---------------- own search tags ----------------
Future<void> addManualTag(String productId, String text) async {
  final tag = text.replaceAll(RegExp(r'\s+'), ' ').trim(), key = tagKey(tag);
  if (key.isEmpty) return;
  await db.from('price_compare_ai_tags').upsert(
      {'product_id': productId, 'tag': tag, 'tag_key': key, 'lang': tagLang(tag), 'source': 'manual', 'enabled': true},
      onConflict: 'product_id,tag_key');
  PcSearch.instance.reset();
}
