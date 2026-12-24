// Port of the rules in web lib/price-compare/queries.ts: carton / piece, latest and all-time low per company.
// A price keeps the unit it was entered in ('ctn' or 'pc'); lists and comparisons are always per carton.
import '../core/format.dart';

typedef PriceRow = Map<String, dynamic>;

String unitOf(dynamic v) => v == 'pc' ? 'pc' : 'ctn';
String companyOf(Map r) =>
    '${r['supplier_name'] ?? ''}'.isNotEmpty ? '${r['supplier_name']}' : ('${r['market_name'] ?? ''}'.isNotEmpty ? '${r['market_name']}' : '—');
int? pcsOf(Map p) => toNum(p['pcs_per_ctn']) > 0 ? toNum(p['pcs_per_ctn']).toInt() : null;

/// Price of the [from] unit expressed in the [to] unit; null when pieces per carton are unknown.
double? convPrice(num price, String from, int? pcs, String to) {
  if (from == to) return price.toDouble();
  if (pcs == null || pcs <= 0) return null;
  return to == 'pc' ? price / pcs : price.toDouble() * pcs;
}

/// Prices per carton. A piece price of a product without pieces per carton stays as entered, marked unit_off.
List<PriceRow> perCarton(Iterable<Map> rows, int? pcs) => [
      for (final r in rows)
        () {
          final unit = unitOf(r['price_unit']), entered = toNum(r['purchase_price']).toDouble();
          final v = convPrice(entered, unit, pcs, 'ctn');
          double? c(dynamic x) => x == null ? null : convPrice(toNum(x), unit, pcs, 'ctn');
          return <String, dynamic>{
            ...r,
            'price_unit': unit,
            'entered_price': entered,
            'unit_off': v == null,
            'purchase_price': v ?? entered,
            if (v != null) 'selling_price': c(r['selling_price']),
            if (v != null) 'offer_price': c(r['offer_price']),
          };
        }(),
    ];

int newestFirst(Map a, Map b) {
  for (final k in const ['record_date', 'created_at', 'id']) {
    final c = '${b[k] ?? ''}'.compareTo('${a[k] ?? ''}');
    if (c != 0) return c;
  }
  return 0;
}

int cheapestFirst(Map a, Map b) {
  final c = toNum(a['purchase_price']).compareTo(toNum(b['purchase_price']));
  return c != 0 ? c : newestFirst(a, b);
}

/// One row per company, cheapest first: its newest price, or (historical) its lowest price ever.
List<PriceRow> companyView(Iterable<PriceRow> rows, {required bool historical}) {
  final pick = <String, PriceRow>{};
  for (final r in rows) {
    final k = companyOf(r), cur = pick[k];
    if (cur == null || (historical ? cheapestFirst(r, cur) : newestFirst(r, cur)) < 0) pick[k] = r;
  }
  return pick.values.toList()..sort(cheapestFirst);
}

/// Lowest price of one product for its list card.
({double lowest, String unit, String company, String date})? lowestOf(Iterable<Map> raw, int? pcs) {
  final all = perCarton(raw, pcs), ok = all.where((r) => r['unit_off'] != true).toList();
  final list = (ok.isEmpty ? all : ok).where((r) => toNum(r['purchase_price']) > 0).toList()..sort(cheapestFirst);
  if (list.isEmpty) return null;
  final b = list.first;
  return (
    lowest: toNum(b['purchase_price']).toDouble(),
    unit: ok.isEmpty ? '${b['price_unit']}' : 'ctn',
    company: companyOf(b),
    date: '${b['record_date'] ?? ''}'
  );
}

final _packAfter = RegExp(r'[*x×]\s*(\d{1,3})(?![\d.])(?!\s*(?:ml|l|ltr|lr|g|gm|gr|kg|oz|lb|cm|mm)\b)', caseSensitive: false);
final _packBefore = RegExp(r'(?<![\d.])(\d{1,3})(?=\s*[*x×])', caseSensitive: false);
final _packThenSize = RegExp(r'(?<![\d.])(\d{1,3})\s*[*x×]\s*\d+(?:\.\d+)?\s*(?:ml|l|ltr|lr|g|gm|gr|kg|oz|lb)\b', caseSensitive: false);
Iterable<int> _nums(RegExp re, String s) => re.allMatches(s).map((m) => int.parse(m[1]!));

/// Pack numbers written in a name: *30, X30, 30*250 …
Set<int> packNumbers(String name) => {..._nums(_packAfter, name), ..._nums(_packBefore, name)}..removeWhere((n) => n < 2);

/// Pieces per carton guessed from a name: "18*500ML" → 18, "500*18" → 18, "185*30" → 30.
int? packFromName(String name) {
  bool ok(int n) => n >= 2 && n <= 100;
  for (final re in [_packThenSize, _packAfter, _packBefore]) {
    final n = _nums(re, name).where(ok).firstOrNull;
    if (n != null) return n;
  }
  return null;
}

/// "Almarai Milk 1L ×12 pcs"; unchanged when the name already says it.
String packName(String name, int? pcs) => pcs == null || pcs < 2 || packNumbers(name).contains(pcs) ? name : '$name ×$pcs pcs';

/// The name says another pack size than "pieces in 1 carton".
bool packMismatch(String name, int? pcs) {
  final n = packNumbers(name);
  return pcs != null && n.isNotEmpty && !n.contains(pcs);
}
