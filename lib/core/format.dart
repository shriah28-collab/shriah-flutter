import 'dart:math';

import 'package:intl/intl.dart';

import 'i18n.dart';

final _money = NumberFormat('#,##0.00', 'en_US');
final _whole = NumberFormat('#,##0', 'en_US');

num toNum(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v;
  return num.tryParse(v.toString()) ?? 0;
}

/// SAR 1,234.00 — same as the web app.
String sar(dynamic v, {bool decimals = true}) {
  var n = toNum(v);
  if (n.abs() < (decimals ? .005 : .5)) n = 0; // never "-0"
  return 'SAR ${decimals ? _money.format(n) : _whole.format(n)}';
}

String num2(dynamic v) => _money.format(toNum(v));

/// Saudi time (UTC+3, no DST).
DateTime riyadhNow() => DateTime.now().toUtc().add(const Duration(hours: 3));

/// Business date in Riyadh as yyyy-MM-dd (matches riyadh_today() in the database).
String riyadhToday() => DateFormat('yyyy-MM-dd').format(riyadhNow());

DateTime? parseTs(dynamic v) {
  if (v == null) return null;
  final d = DateTime.tryParse(v.toString());
  if (d == null) return null;
  return d.toUtc().add(const Duration(hours: 3));
}

/// "25 Dec 2026" in an Arabic line would read "Dec 2026 25": the marks keep it together. [plain] takes them out again.
String keepOrder(String s) => I18n.instance.isRtl ? '\u2066$s\u2069' : s;

/// For paper and files, where the marks would be printed as boxes.
String plain(String s) => s.replaceAll(RegExp('[\u2066\u2069]'), '');

String fmtDate(dynamic v) {
  if (v == null) return '';
  final s = v.toString(), d = s.length == 10 ? DateTime.tryParse(s) : parseTs(s);
  return d == null ? s : keepOrder(DateFormat('dd MMM yyyy').format(d));
}

/// "01 Dec 2026 → 31 Dec 2026"
String fmtRange(dynamic from, dynamic to) => keepOrder('${plain(fmtDate(from))} → ${plain(fmtDate(to))}');

String fmtDateTime(dynamic v) {
  final d = parseTs(v);
  return d == null ? '' : keepOrder(DateFormat('dd MMM yyyy, hh:mm a').format(d));
}

String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// JS-style `v || fallback`: null, empty string, 0 and false fall back.
String or(dynamic v, String fallback) {
  if (v == null || v == false) return fallback;
  final s = v.toString();
  return s.isEmpty ? fallback : s;
}

/// Random id for a save request (UUID version 4).
String uuidV4() {
  final r = Random.secure(), b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Only the fields a form really changed. A field another person changed meanwhile is then left alone.
Map<String, dynamic> changedOnly(Map<String, dynamic> before, Map<String, dynamic> after) {
  bool same(dynamic a, dynamic b) {
    if (a == b || (a ?? '') == (b ?? '')) return true;
    if (a is List && b is List) return a.length == b.length && [for (var i = 0; i < a.length; i++) same(a[i], b[i])].every((x) => x);
    if (a is Map && b is Map) return a.length == b.length && a.keys.every((k) => b.containsKey(k) && same(a[k], b[k]));
    if (a is num || b is num) return num.tryParse('$a') != null && num.tryParse('$a') == num.tryParse('$b');
    return false;
  }

  return {
    for (final e in after.entries)
      if (!before.containsKey(e.key) || !same(before[e.key], e.value)) e.key: e.value
  };
}

/// A typed search text made safe for a server filter: signs with a meaning there become a space.
String searchTerm(String s) => s.replaceAll(RegExp(r'[%,()"\\*:]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
