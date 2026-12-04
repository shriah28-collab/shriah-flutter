import 'package:intl/intl.dart';

final _money = NumberFormat('#,##0.00', 'en_US');
final _whole = NumberFormat('#,##0', 'en_US');

num toNum(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v;
  return num.tryParse(v.toString()) ?? 0;
}

/// SAR 1,234.00 — same as the web app.
String sar(dynamic v, {bool decimals = true}) {
  final n = toNum(v);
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

String fmtDate(dynamic v) {
  if (v == null) return '';
  final s = v.toString();
  if (s.length == 10) {
    final d = DateTime.tryParse(s);
    return d == null ? s : DateFormat('dd MMM yyyy').format(d);
  }
  final d = parseTs(s);
  return d == null ? s : DateFormat('dd MMM yyyy').format(d);
}

String fmtDateTime(dynamic v) {
  final d = parseTs(v);
  return d == null ? '' : DateFormat('dd MMM yyyy, hh:mm a').format(d);
}

String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// JS-style `v || fallback`: null, empty string, 0 and false fall back.
String or(dynamic v, String fallback) {
  if (v == null || v == false) return fallback;
  final s = v.toString();
  return s.isEmpty ? fallback : s;
}
