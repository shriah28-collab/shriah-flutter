// Price Compare search, matching rules, voice memory and Multi Scan: rules without a screen or network.
// Port of web lib/price-compare/{smart-search,fuzzy-match,voice,tags,scan-session}.ts (tested in test/price_search_test.dart).
import 'dart:math';

// ---------------- similar words ----------------
int _lev(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty || b.isEmpty) return max(a.length, b.length);
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, i);
    for (var j = 1; j <= b.length; j++) {
      cur[j] = min(min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[b.length];
}

/// One slip in a short word, two in a long one (COCOLATE ≈ CHOCOLATE).
bool closeWord(String a, String b) {
  if (a == b) return true;
  final lim = max(a.length, b.length) >= 7 ? 2 : 1;
  return (a.length - b.length).abs() <= lim && _lev(a, b) <= lim;
}

/// 0…1: how alike two phrases look.
double alike(String a, String b) => a.isEmpty || b.isEmpty ? 0 : 1 - _lev(a, b) / max(a.length, b.length);

/// Key of a spoken phrase. Same rule as pc_voice_learn() in the database.
String voiceKey(String s) {
  final k = s.toLowerCase().replaceAll(RegExp('[.,!?।"\'“”:;-]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return k.length > 120 ? k.substring(0, 120) : k;
}

/// Key of a search tag: Arabic marks removed, Arabic / Bangla digits → 0-9, punctuation → space.
String tagKey(String s) {
  final t = s.replaceAll(RegExp('[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]'), '').split('').map((c) {
    final u = c.codeUnitAt(0);
    if (u >= 0x660 && u <= 0x669) return '${u - 0x660}';
    if (u >= 0x9E6 && u <= 0x9EF) return '${u - 0x9E6}';
    if (u >= 0x6F0 && u <= 0x6F9) return '${u - 0x6F0}';
    if (u >= 0xFF10 && u <= 0xFF19) return '${u - 0xFF10}';
    return c;
  }).join();
  return t.replaceAll(RegExp('(?<=[0-9])\u066B(?=[0-9])'), '.').toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}.]+', unicode: true), ' ').trim();
}

String tagLang(String s) => RegExp('[\u0600-\u06FF]').hasMatch(s) ? 'ar' : (RegExp('[\u0980-\u09FF]').hasMatch(s) ? 'bn' : 'latin');

// ---------------- matching rules ----------------
class MatchRules {
  final Map<String, String> syn = {};
  final Set<String> ignore = {}, must = {};

  /// Rows of price_compare_match_rules: kind (same / ignore / must) + words.
  MatchRules([Iterable<Map> list = const []]) {
    for (final r in list) {
      final ws = [for (final w in (r['words'] as List? ?? const [])) '$w'.toUpperCase().replaceAll(RegExp('[^A-Z0-9\u0600-\u06FF]'), '')]..removeWhere((w) => w.isEmpty);
      if (ws.isEmpty) continue;
      switch (r['kind']) {
        case 'same':
          for (final w in ws) {
            syn[w] = ws.first;
          }
        case 'ignore':
          ignore.addAll(ws);
        default:
          must.addAll(ws);
      }
    }
  }
}

const _units = 'ML|LTR|LR|LT|L|KG|GM|GR|G|OZ|LB|PCS|PC|CM|MM';
final _sizeRe = RegExp('(\\d+(?:\\.\\d+)?)\\s*($_units)\\b');
final _packRe = RegExp(r'[*X×]\s*(\d+)|(\d+)\s*[X×*]');

/// Size and pack numbers (245ML, 1.5KG, *30): two names with different ones are different products.
List<String> _sizes(String name) {
  final u = name.toUpperCase().replaceAll(',', '.');
  final out = <String>{};
  for (final m in _sizeRe.allMatches(u)) {
    var n = double.parse(m[1]!);
    var unit = m[2]!;
    if (const {'LTR', 'LR', 'LT'}.contains(unit)) unit = 'L';
    if (const {'GM', 'GR'}.contains(unit)) unit = 'G';
    if (unit == 'L') {
      n *= 1000;
      unit = 'ML';
    }
    if (unit == 'KG') {
      n *= 1000;
      unit = 'G';
    }
    out.add('${n.toStringAsFixed(2)}$unit');
  }
  for (final m in _packRe.allMatches(u)) {
    out.add('#${m[1] ?? m[2]}');
  }
  return out.toList()..sort();
}

List<String> _nameWords(String name, MatchRules r) => [
      for (final w in name.toUpperCase().replaceAll(RegExp('\\d+(?:[.,]\\d+)?\\s*(?:$_units)\\b'), ' ').split(RegExp('[^A-Z\u0600-\u06FF]+')))
        if (w.length >= 2 && !r.ignore.contains(w)) r.syn[w] ?? w,
    ];

/// 0…1 similarity; 0 when sizes / packs differ or a "must match" word is on one side only.
double nameScore(String a, String b, MatchRules r) {
  if (_sizes(a).join('|') != _sizes(b).join('|')) return 0;
  final wa = _nameWords(a, r), wb = _nameWords(b, r);
  if (wa.isEmpty || wb.isEmpty) return 0;
  for (final m in r.must) {
    final k = r.syn[m] ?? m;
    if (wa.contains(k) != wb.contains(k)) return 0;
  }
  final left = [...wb];
  var hit = 0;
  for (final w in wa) {
    final j = left.indexWhere((x) => closeWord(w, x));
    if (j >= 0) {
      left.removeAt(j);
      hit++;
    }
  }
  return 2 * hit / (wa.length + wb.length);
}

/// The product that looks most like an invoice line. Only a suggestion: the user links it.
({Map<String, dynamic> product, double score})? bestLookalike(String name, Iterable<Map<String, dynamic>> list, MatchRules r, {double least = 0.7}) {
  ({Map<String, dynamic> product, double score})? best;
  for (final p in list) {
    final s = nameScore(name, '${p['name']}', r);
    if (s >= least && (best == null || s > best.score)) best = (product: p, score: s);
  }
  return best;
}

// ---------------- search ----------------
List<String> _toks(dynamic s, MatchRules r) => [
      for (final w in '${s ?? ''}'.toUpperCase().replaceAll(RegExp('[^A-Z0-9.\u0600-\u06FF\u0980-\u09FF]+'), ' ').split(' '))
        if (w.isNotEmpty) r.syn[w] ?? w,
    ];

class _Row {
  final Map<String, dynamic> p;
  final List<String> name, local, extra, company, codes, said;
  final Set<String> tags;
  _Row(this.p, this.name, this.local, this.extra, this.company, this.codes, this.said, this.tags);
}

/// How well one typed word matches a list of words.
double _wordHit(String q, List<String> list) {
  var best = 0.0;
  for (final t in list) {
    if (t == q) return 1;
    if (t.startsWith(q)) {
      best = max(best, .95);
    } else if (q.length >= 3 && t.contains(q)) {
      best = max(best, .85);
    } else if (q.length >= 4 && closeWord(q, t)) {
      best = max(best, .75);
    }
  }
  return best;
}

class SearchIndex {
  final MatchRules rules;
  final List<_Row> _rows;
  SearchIndex._(this.rules, this._rows);

  /// [aliases] invoice names and item codes, [companies] product → company names, [voice] taught phrases, [tags] enabled tags.
  factory SearchIndex(
    Iterable<Map<String, dynamic>> products, {
    MatchRules? rules,
    Iterable<Map> aliases = const [],
    Iterable<Map> records = const [],
    Iterable<Map> voice = const [],
    Iterable<Map> tags = const [],
    String Function(String name)? localName,
  }) {
    final r = rules ?? MatchRules();
    Map<String, Set<String>> group(Iterable<Map> l, String col) {
      final out = <String, Set<String>>{};
      for (final x in l) {
        final v = '${x[col] ?? ''}'.trim();
        if (v.isNotEmpty) out.putIfAbsent('${x['product_id']}', () => {}).add(v);
      }
      return out;
    }

    final names = group(aliases, 'invoice_name'), codes = group(aliases, 'item_code'), cos = group(records, 'supplier_name');
    final said = group(voice, 'heard'), tagged = group(tags, 'tag_key');
    return SearchIndex._(r, [
      for (final p in products)
        () {
          final id = '${p['id']}';
          final reading = '${p['ar_reading'] ?? ''}'.trim();
          return _Row(
            p,
            _toks(p['name'], r),
            _toks(reading.isNotEmpty ? reading : localName?.call('${p['name']}'), r),
            [for (final x in [...?names[id], ...?said[id], p['brand'], p['category'], p['notes'], ...?tagged[id]]) ..._toks(x, r)],
            [for (final x in cos[id] ?? const <String>{}) ..._toks(x, r)],
            [for (final c in [p['barcode'], ...?codes[id]]) if ('${c ?? ''}'.isNotEmpty) '$c'.toUpperCase()],
            [for (final x in said[id] ?? const <String>{}) voiceKey(x)],
            tagged[id] ?? const {},
          );
        }(),
    ]);
  }

  List<Map<String, dynamic>> get products => [for (final r in _rows) r.p];

  List<Map<String, dynamic>> search(String q, {int limit = 200}) {
    final raw = q.trim();
    if (raw.isEmpty) return products.take(limit).toList();
    final words = _toks(raw, rules).where((w) => !rules.ignore.contains(w)).toList();
    final code = raw.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final phrase = tagKey(raw), spoken = voiceKey(raw);
    final out = <(Map<String, dynamic>, double)>[];
    for (final r in _rows) {
      var s = 0.0;
      if (code.length >= 4 && r.codes.contains(code)) {
        s = 100;
      } else if (code.length >= 5 && r.codes.any((c) => c.contains(code))) {
        s = 50;
      }
      if (s == 0 && words.isNotEmpty) {
        var sum = 0.0, missed = 0;
        for (final w in words) {
          final h = [_wordHit(w, r.name), _wordHit(w, r.local), .9 * _wordHit(w, r.extra), .7 * _wordHit(w, r.company)].reduce(max);
          if (h < .5) missed++;
          sum += h;
        }
        if (missed <= words.length ~/ 3) s = sum / words.length;
      }
      // A phrase that was taught for this product is always on top.
      if (spoken.isNotEmpty && r.said.any((k) => k == spoken || alike(k, spoken) >= .85)) s = max(s, 10);
      if (phrase.isNotEmpty && r.tags.contains(phrase)) s = max(s, .98);
      if (s >= .5) out.add((r.p, s));
    }
    out.sort((a, b) {
      final c = b.$2.compareTo(a.$2);
      return c != 0 ? c : '${a.$1['name']}'.toLowerCase().compareTo('${b.$1['name']}'.toLowerCase());
    });
    return [for (final x in out.take(limit)) x.$1];
  }
}

/// Product id already learned for what was heard: exact, or close enough ("kudrot" ≈ "kudrat").
/// [memory] rows: heard_key, product_id, hits.
String? learnedProduct(Iterable<String> heard, Iterable<Map> memory) {
  String? id;
  var best = 0.0, hits = -1;
  for (final h in heard) {
    final k = voiceKey(h);
    if (k.isEmpty) continue;
    for (final m in memory) {
      final s = alike(k, '${m['heard_key']}'), n = (m['hits'] as num? ?? 0).toInt();
      if (s >= .8 && (s > best || (s == best && n > hits))) {
        best = s;
        hits = n;
        id = '${m['product_id']}';
      }
    }
  }
  return id;
}

// ---------------- Multi Scan ----------------
const scanCooldown = Duration(seconds: 3);

class ScanItem {
  final String code;
  final Map<String, dynamic>? product;
  int qty = 1;
  ScanItem(this.code, this.product);
}

/// Scanned barcodes of one Multi Scan. A barcode held in front of the camera counts once per [scanCooldown];
/// a barcode that is not in the list is kept as "Not found" (nothing is created).
class ScanSession {
  final List<ScanItem> items = [];
  final List<String> _history = [];
  final Map<String, DateTime> _seen = {};

  bool ready(String code, DateTime now) => _seen[code] == null || now.difference(_seen[code]!) >= scanCooldown;
  ScanItem? find(String code) => items.where((i) => i.code == code).firstOrNull;

  bool add(String code, Map<String, dynamic>? product, DateTime now) {
    if (!ready(code, now)) return false;
    _seen[code] = now;
    _history.add(code);
    final old = find(code);
    old == null ? items.add(ScanItem(code, product)) : old.qty++;
    return true;
  }

  void change(String code, int by) {
    final i = find(code);
    if (i != null) i.qty = max(1, i.qty + by);
  }

  void remove(String code) {
    items.removeWhere((i) => i.code == code);
    _history.removeWhere((c) => c == code);
  }

  void undo() {
    if (_history.isEmpty) return;
    final i = find(_history.removeLast());
    if (i == null) return;
    i.qty > 1 ? i.qty-- : items.remove(i);
  }

  void clear() {
    items.clear();
    _history.clear();
    _seen.clear();
  }

  int get scanned => items.fold(0, (a, i) => a + i.qty);
  int get matched => items.where((i) => i.product != null).length;
  int get notFound => items.length - matched;
}
