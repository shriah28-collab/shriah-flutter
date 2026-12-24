// A small PostgREST reader that works on rows kept on the phone.
// Used by offline entry to (1) answer list queries from the downloaded copy and
// (2) put entries that still wait to be sent into the lists the app shows.
// Anything it does not understand throws [UnsupportedQuery]; the caller then falls back to the saved
// answer or the normal "no internet" error, so a wrong answer is never invented.

import 'dart:convert';

class UnsupportedQuery implements Exception {
  final String why;
  UnsupportedQuery(this.why);
  @override
  String toString() => 'UnsupportedQuery: $why';
}

/// Key put on a row that is only on this phone (not yet on the server).
const offlineRowKey = '_offline_pending';

bool isOfflinePending(Map? row) => row?[offlineRowKey] == true;

/* ------------------------------------------------------------------ filters */

abstract class _Cond {
  bool test(Map row);
}

class _Leaf implements _Cond {
  final String col, op, value;
  final bool negate;
  _Leaf(this.col, this.op, this.value, this.negate);
  @override
  bool test(Map row) => _eval(row[col], op, value) != negate;
}

class _Group implements _Cond {
  final bool isOr, negate;
  final List<_Cond> parts;
  _Group(this.isOr, this.parts, {this.negate = false});
  @override
  bool test(Map row) => (isOr ? parts.any((p) => p.test(row)) : parts.every((p) => p.test(row))) != negate;
}

/// Splits on commas that are not inside brackets or double quotes.
List<String> _splitTop(String s) {
  final out = <String>[];
  var depth = 0, quoted = false, start = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == '"' && (i == 0 || s[i - 1] != r'\')) quoted = !quoted;
    if (quoted) continue;
    if (c == '(' || c == '{') depth++;
    if (c == ')' || c == '}') depth--;
    if (c == ',' && depth == 0) {
      out.add(s.substring(start, i));
      start = i + 1;
    }
  }
  out.add(s.substring(start));
  return out.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}

String _unquote(String v) => v.length >= 2 && v.startsWith('"') && v.endsWith('"') ? v.substring(1, v.length - 1).replaceAll(r'\"', '"') : v;

const _ops = {'eq', 'neq', 'gt', 'gte', 'lt', 'lte', 'in', 'is', 'like', 'ilike', 'match', 'imatch', 'cs', 'ov'};

/// `op.value` or `not.op.value` for column [col].
_Cond _leaf(String col, String opValue) {
  if (col.contains('.') || col.contains('->')) throw UnsupportedQuery('filter on $col');
  var negate = false;
  var rest = opValue;
  if (rest.startsWith('not.')) {
    negate = true;
    rest = rest.substring(4);
  }
  final dot = rest.indexOf('.');
  if (dot < 0) throw UnsupportedQuery('filter $opValue');
  final op = rest.substring(0, dot);
  if (!_ops.contains(op)) throw UnsupportedQuery('operator $op');
  return _Leaf(col, op, rest.substring(dot + 1), negate);
}

/// Inside of an or=(...) / and=(...) list.
_Group _group(bool isOr, String inner, {bool negate = false}) {
  final parts = <_Cond>[];
  for (final p in _splitTop(inner)) {
    final m = RegExp(r'^(not\.)?(and|or)\((.*)\)$').firstMatch(p);
    if (m != null) {
      parts.add(_group(m.group(2) == 'or', m.group(3)!, negate: m.group(1) != null));
      continue;
    }
    final dot = p.indexOf('.');
    if (dot < 0) throw UnsupportedQuery('condition $p');
    parts.add(_leaf(p.substring(0, dot), p.substring(dot + 1)));
  }
  return _Group(isOr, parts, negate: negate);
}

Object? _num(Object? v) {
  if (v is num) return v;
  if (v is String && RegExp(r'^-?\d+(\.\d+)?$').hasMatch(v.trim())) return num.parse(v.trim());
  return null;
}

/// -1 / 0 / 1, comparing as numbers, then as moments in time, then as text.
int _cmp(Object? a, Object? b) {
  final na = _num(a), nb = _num(b);
  if (na is num && nb is num) return na.compareTo(nb);
  final sa = '$a', sb = '$b';
  if (sa.length > 10 && sb.length > 10 && sa.contains('T') == sb.contains('T')) {
    final da = DateTime.tryParse(sa), db = DateTime.tryParse(sb);
    if (da != null && db != null) return da.compareTo(db);
  }
  return sa.compareTo(sb);
}

bool _same(Object? rowVal, String v) {
  if (rowVal == null) return false;
  if (rowVal is bool) return '$rowVal' == v.toLowerCase();
  if (rowVal is List || rowVal is Map) return jsonEncode(rowVal) == v;
  return _cmp(rowVal, v) == 0;
}

List<String> _listValue(String v, String open, String close) {
  if (!v.startsWith(open) || !v.endsWith(close)) throw UnsupportedQuery('list $v');
  return _splitTop(v.substring(1, v.length - 1)).map(_unquote).toList();
}

RegExp _likeRe(String pattern, bool ci) =>
    RegExp('^${RegExp.escape(pattern).replaceAll(r'\*', '.*').replaceAll('%', '.*').replaceAll('_', '.')}\$', caseSensitive: !ci, dotAll: true);

bool _eval(Object? rv, String op, String raw) {
  final v = _unquote(raw);
  switch (op) {
    case 'eq':
      return _same(rv, v);
    case 'neq':
      return rv != null && !_same(rv, v);
    case 'gt':
      return rv != null && _cmp(rv, v) > 0;
    case 'gte':
      return rv != null && _cmp(rv, v) >= 0;
    case 'lt':
      return rv != null && _cmp(rv, v) < 0;
    case 'lte':
      return rv != null && _cmp(rv, v) <= 0;
    case 'in':
      return rv != null && _listValue(raw, '(', ')').any((x) => _same(rv, x));
    case 'is':
      return switch (v.toLowerCase()) {
        'null' => rv == null,
        'true' => rv == true,
        'false' => rv == false,
        'unknown' => rv == null,
        _ => throw UnsupportedQuery('is.$v'),
      };
    case 'like':
    case 'ilike':
      return rv != null && _likeRe(v, op == 'ilike').hasMatch('$rv');
    case 'match':
    case 'imatch':
      return rv != null && RegExp(v, caseSensitive: op == 'match').hasMatch('$rv');
    case 'cs':
    case 'ov':
      if (rv is! List) return false;
      final want = _listValue(raw, '{', '}');
      final have = rv.map((e) => '$e').toSet();
      return op == 'cs' ? want.every(have.contains) : want.any(have.contains);
  }
  throw UnsupportedQuery('operator $op');
}

/* ------------------------------------------------------------------ select */

class _Sel {
  final String key; // name in the answer
  final String? col; // plain column (null for embeds and *)
  final List<String> path; // json path after col (-> / ->>)
  final bool star;
  final String? table, hint; // embed
  final List<_Sel>? children;
  _Sel({required this.key, this.col, this.path = const [], this.star = false, this.table, this.hint, this.children});
}

List<_Sel> _parseSelect(String s) {
  final items = <_Sel>[];
  for (var p in _splitTop(s.replaceAll(RegExp(r'\s+'), ''))) {
    if (p == '*') {
      items.add(_Sel(key: '*', star: true));
      continue;
    }
    String? alias;
    final aliasM = RegExp(r'^([A-Za-z0-9_]+):(?!:)').firstMatch(p);
    if (aliasM != null) {
      alias = aliasM.group(1);
      p = p.substring(aliasM.end);
    }
    final paren = p.indexOf('(');
    if (paren > 0 && p.endsWith(')')) {
      final head = p.substring(0, paren);
      final bang = head.split('!');
      items.add(_Sel(
        key: alias ?? bang.first,
        table: bang.first,
        hint: bang.length > 1 ? bang.sublist(1).join('!') : null,
        children: _parseSelect(p.substring(paren + 1, p.length - 1)),
      ));
      continue;
    }
    p = p.split('::').first; // casts change nothing for us
    final parts = p.split(RegExp(r'->>?'));
    if (parts.any((x) => x.isEmpty || !RegExp(r'^[A-Za-z0-9_]+$').hasMatch(x))) throw UnsupportedQuery('select $p');
    items.add(_Sel(key: alias ?? parts.last, col: parts.first, path: parts.sublist(1)));
  }
  return items;
}

/// Link column names for a table: pos_customers → pos_customer_id, customer_id.
List<String> _idNames(String table) {
  final parts = _singular(table).split('_');
  return [for (var i = 0; i < parts.length; i++) '${parts.sublist(i).join('_')}_id'];
}

String _singular(String t) => t.endsWith('ies') ? '${t.substring(0, t.length - 3)}y' : (t.endsWith('s') ? t.substring(0, t.length - 1) : t);

/* ------------------------------------------------------------------ query */

typedef TableRows = List<Map<String, dynamic>>? Function(String table);

class LocalQuery {
  final String table;
  final List<_Sel>? select;
  final List<_Cond> filters;
  final List<(String, bool, bool?)> order; // column, descending, nulls first
  final int? limit, offset;
  final Map<String, ({String op, String value})> simple; // col → plain filter (for date-window checks)

  LocalQuery._(this.table, this.select, this.filters, this.order, this.limit, this.offset, this.simple);

  /// Throws [UnsupportedQuery] for anything this reader cannot answer exactly.
  factory LocalQuery.parse(String table, Uri url) {
    List<_Sel>? select;
    final filters = <_Cond>[];
    final order = <(String, bool, bool?)>[];
    final simple = <String, ({String op, String value})>{};
    int? limit, offset;
    url.queryParametersAll.forEach((key, values) {
      for (final v in values) {
        switch (key) {
          case 'select':
            select = _parseSelect(v);
          case 'order':
            for (final o in _splitTop(v)) {
              final bits = o.split('.');
              if (o.contains('(') || bits.first.contains('->')) throw UnsupportedQuery('order $o');
              order.add((bits.first, bits.contains('desc'), bits.contains('nullsfirst') ? true : (bits.contains('nullslast') ? false : null)));
            }
          case 'limit':
            limit = int.parse(v);
          case 'offset':
            offset = int.parse(v);
          case 'columns' || 'on_conflict':
            break;
          case 'or' || 'and':
            if (!v.startsWith('(') || !v.endsWith(')')) throw UnsupportedQuery('$key=$v');
            filters.add(_group(key == 'or', v.substring(1, v.length - 1)));
          case 'not.or' || 'not.and':
            filters.add(_group(key == 'not.or', v.substring(1, v.length - 1), negate: true));
          default:
            final c = _leaf(key, v) as _Leaf;
            filters.add(c);
            if (!c.negate) simple['${c.col}|${c.op}'] = (op: c.op, value: _unquote(c.value));
        }
      }
    });
    return LocalQuery._(table, select, filters, order, limit, offset, simple);
  }

  bool matches(Map row) => filters.every((f) => f.test(row));

  /// True when a plain filter on one of [cols] rejects [row] (used for edits made offline).
  bool failsOn(Map row, Iterable<String> cols) {
    final set = cols.toSet();
    return filters.any((f) => f is _Leaf && set.contains(f.col) && !f.test(row));
  }

  /// Lowest value this query asks for on [col] (from gte / gt / eq), if any.
  String? lowerBound(String col) => simple['$col|gte']?.value ?? simple['$col|gt']?.value ?? simple['$col|eq']?.value;

  /// Highest value this query asks for on [col] (from lt / lte / eq), if any.
  String? upperBound(String col) => simple['$col|lt']?.value ?? simple['$col|lte']?.value ?? simple['$col|eq']?.value;

  int _sortCmp(Map a, Map b) {
    for (final (col, desc, nullsFirst) in order) {
      final x = a[col], y = b[col];
      if (x == null && y == null) continue;
      final nf = nullsFirst ?? desc; // PostgreSQL: nulls are "largest"
      if (x == null) return nf ? -1 : 1;
      if (y == null) return nf ? 1 : -1;
      final c = _cmp(x, y);
      if (c != 0) return desc ? -c : c;
    }
    return 0;
  }

  void sort(List<Map<String, dynamic>> list) {
    if (order.isNotEmpty) mergeSort(list, _sortCmp);
  }

  /// Filter, sort, page and shape [all] like the server would.
  ({List<Map<String, dynamic>> rows, int total}) run(List<Map<String, dynamic>> all, TableRows others) {
    final hits = all.where(matches).toList();
    sort(hits);
    final total = hits.length;
    final from = (offset ?? 0).clamp(0, total);
    final to = limit == null ? total : (from + limit!).clamp(0, total);
    return (rows: [for (final r in hits.sublist(from, to)) project(r, others)], total: total);
  }

  Map<String, dynamic> project(Map<String, dynamic> row, TableRows others) => _project(table, row, select, others);
}

/// Stable sort (keeps server order for equal keys).
void mergeSort<T>(List<T> list, int Function(T, T) cmp) {
  if (list.length < 2) return;
  final mid = list.length ~/ 2;
  final a = list.sublist(0, mid), b = list.sublist(mid);
  mergeSort(a, cmp);
  mergeSort(b, cmp);
  var i = 0, j = 0, k = 0;
  while (i < a.length && j < b.length) {
    list[k++] = cmp(b[j], a[i]) < 0 ? b[j++] : a[i++];
  }
  while (i < a.length) {
    list[k++] = a[i++];
  }
  while (j < b.length) {
    list[k++] = b[j++];
  }
}

Map<String, dynamic> _project(String table, Map<String, dynamic> row, List<_Sel>? sel, TableRows others) {
  if (sel == null) return {...row};
  final out = <String, dynamic>{};
  for (final s in sel) {
    if (s.star) {
      out.addAll(row);
    } else if (s.col != null) {
      Object? v = row[s.col];
      for (final k in s.path) {
        v = v is Map ? v[k] : null;
      }
      out[s.key] = v;
    } else {
      out[s.key] = _embed(table, row, s, others);
    }
  }
  if (isOfflinePending(row)) out[offlineRowKey] = true;
  return out;
}

/// Related rows for `alias:table!hint(cols)`, from the rows kept on the phone.
Object? _embed(String parent, Map<String, dynamic> row, _Sel s, TableRows others) {
  final target = others(s.table!);
  final fkFromHint = s.hint == null ? null : RegExp('^${RegExp.escape(parent)}_(.+)_fkey\$').firstMatch(s.hint!)?.group(1);
  final fk = [fkFromHint, '${s.key}_id', ..._idNames(s.table!)].firstWhere((c) => c != null && row.containsKey(c), orElse: () => null);
  if (fk != null) {
    // many-to-one: one object (or null when the link is empty)
    final id = row[fk];
    if (id == null) return null;
    if (target == null) return <String, dynamic>{};
    final hit = target.where((t) => '${t['id']}' == '$id').firstOrNull;
    return hit == null ? null : _project(s.table!, hit, s.children, others);
  }
  // one-to-many: a list
  if (target == null) return <Map<String, dynamic>>[];
  final back = _idNames(parent).firstWhere((c) => target.any((t) => t.containsKey(c)), orElse: () => '');
  if (back.isEmpty) return <Map<String, dynamic>>[];
  return [
    for (final t in target)
      if ('${t[back]}' == '${row['id']}') _project(s.table!, t, s.children, others)
  ];
}
