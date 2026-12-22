// Import from Invoice rules that need no screen (tested in test/price_import_test.dart).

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
