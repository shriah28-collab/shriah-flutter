// Import from Invoice rules that need no screen (tested in test/price_import_test.dart).
import 'price_compare.dart';
import '../core/num_input.dart';

/// Same matching as the web app: ignore spaces, symbols and case. Bangla and Arabic letters count.
String pcMatchKey(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06ff\u0980-\u09ff]+'), '');

/// Matching key → product id. When two products share a key, the first one (oldest list order) is used.
Map<String, String> productsByKey(Iterable<Map> products) {
  final out = <String, String>{};
  for (final p in products) {
    final k = pcMatchKey('${p['name'] ?? ''}');
    if (k.isNotEmpty) out.putIfAbsent(k, () => '${p['id']}');
  }
  return out;
}

/// The latest earlier import of this invoice: same number and the same company (by id, or by name on older rows).
Map? findEarlierImport(Iterable<Map> imports, {String? companyId, required String companyName}) {
  final name = companyName.trim().toLowerCase();
  for (final r in imports) {
    if (companyId != null && r['company_id'] == companyId) return r;
    if ('${r['company_name'] ?? ''}'.trim().toLowerCase() == name) return r;
  }
  return null;
}

// ---------------- Check prices: one invoice line ----------------
/// An earlier price of the matched product: company, price, unit.
typedef LinePrice = ({String s, double p, String u});

enum LineTone { fresh, same, update, odd }

class ImportLine {
  String requestId, name, invoiceName, price = '', sale = '', barcode = '', unit = 'ctn';
  String? code, img, note;
  num? qty;
  int? pack;
  bool include = true, linked = false;
  Map<String, dynamic>? match, suggest;
  double suggestScore = 0;
  List<LinePrice> recs = const []; // newest first
  String aiName = '', aiPrice = '';
  ImportLine(this.requestId, {this.name = '', this.invoiceName = ''});

  double get amount => parseNum(price.trim()) ?? 0;
  bool get isEmpty => name.trim().isEmpty && price.trim().isEmpty && barcode.trim().isEmpty;

  /// Pieces per carton: what the invoice says first, else the product's own number.
  int? get pcs => pack ?? (match == null ? null : pcsOf(match!));

  double _in(LinePrice r) => convPrice(r.p, r.u, pcs, unit) ?? 0;

  /// Latest price this company charged, in the line's unit; 0 = none.
  double lastFrom(bool Function(String company) mine) {
    final r = recs.where((r) => mine(r.s)).firstOrNull;
    return r == null ? 0 : _in(r);
  }

  /// The price to compare with: this company's latest, else the latest of any company.
  double reference(bool Function(String company) mine) {
    final last = lastFrom(mine);
    return last > 0 || recs.isEmpty ? last : _in(recs.first);
  }

  LineTone tone(bool Function(String company) mine) {
    if (match == null) return LineTone.fresh;
    final last = lastFrom(mine), ref = reference(mine);
    if (last > 0 && (amount - last).abs() < .005) return LineTone.same;
    return ref > 0 && amount > 0 && (amount - ref).abs() / ref > .3 ? LineTone.odd : LineTone.update;
  }

  /// Cheapest latest price of another company, when it beats this line.
  LinePrice? cheaper(bool Function(String company) mine, String Function(String company) key) {
    if (match == null || amount <= 0) return null;
    final seen = <String>{};
    LinePrice? best;
    for (final r in recs) {
      if (r.s.isEmpty || !seen.add(key(r.s)) || mine(r.s)) continue;
      final p = _in(r);
      if (p > 0 && p < amount - .004 && (best == null || p < best.p)) best = (s: r.s, p: p, u: unit);
    }
    return best;
  }

  /// Same shape as the web app's draft rows, so a draft can be continued in the web app and the other way round.
  Map<String, dynamic> toDraft(String date) => {
        'requestId': requestId,
        'key': requestId,
        'invoiceName': invoiceName.isEmpty ? name : invoiceName,
        'name': name,
        'price': price,
        'sale': sale,
        'date': date,
        'include': include,
        'img': img,
        'imgState': 'idle',
        'match': match,
        'linked': linked,
        'note': note,
        'recs': [
          for (final r in recs) {'s': r.s, 'p': r.p, 'u': r.u}
        ],
        'aiName': aiName.isEmpty ? name : aiName,
        'aiPrice': aiPrice,
        'code': code,
        'qty': qty,
        'barcode': barcode,
        'unit': unit,
        'pack': pack,
        'suggest': null,
      };

  static ImportLine fromDraft(Map d, String newId) {
    String t(dynamic v) => '${v ?? ''}';
    final l = ImportLine(t(d['requestId']).isEmpty ? newId : t(d['requestId']), name: t(d['name']), invoiceName: t(d['invoiceName']))
      ..price = t(d['price'])
      ..sale = t(d['sale'])
      ..barcode = t(d['barcode'])
      ..unit = unitOf(d['unit'])
      ..code = d['code']?.toString()
      ..img = d['img']?.toString()
      ..note = d['note']?.toString()
      ..qty = d['qty'] is num ? d['qty'] as num : null
      ..pack = d['pack'] is num ? (d['pack'] as num).toInt() : null
      ..include = d['include'] != false
      ..linked = d['linked'] == true
      ..match = d['match'] is Map ? Map<String, dynamic>.from(d['match'] as Map) : null
      ..aiName = t(d['aiName'])
      ..aiPrice = t(d['aiPrice']);
    l.recs = [for (final r in (d['recs'] as List? ?? const []).cast<Map>()) (s: t(r['s']), p: (r['p'] as num? ?? 0).toDouble(), u: unitOf(r['u']))];
    return l;
  }
}

/// Name memory keys (price_compare_name_aliases): the printed name, and the printed item code.
String aliasKey(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
String codeKey(String c) => '#code:${c.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '')}';
