// One list of companies (Purchase Tax Management → Companies) for every company picker in the app.
// Port of web lib/company-directory.ts + components/company/company-combo.tsx + lib/local-names.tsx (cached part).
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import 'i18n.dart';
import 'log.dart';
import 'session.dart';
import 'theme.dart';

class DirCompany {
  final String id, name;
  final String? code, arabicName;
  final bool active;
  DirCompany(this.id, this.name, this.code, this.arabicName, this.active);
}

class CompanyDirectory extends ChangeNotifier {
  CompanyDirectory._();
  static final instance = CompanyDirectory._();
  List<DirCompany> list = [];
  DateTime? _at;
  Future<void>? _loading;

  Future<void> load({bool force = false}) {
    if (!force && _at != null && DateTime.now().difference(_at!).inSeconds < 60) return Future.value();
    return _loading ??= () async {
      try {
        final r = await db.rpc('company_directory', params: {'_q': null, '_field': null});
        list = [
          for (final c in (r as List? ?? []))
            DirCompany('${c['id']}', '${c['name'] ?? ''}', c['code']?.toString(), c['arabic_name']?.toString(), c['is_active'] != false),
        ];
        _at = DateTime.now();
        notifyListeners();
      } catch (e, st) {
        logError('company directory', e, st);
      } finally {
        _loading = null;
      }
    }();
  }

  static String _n(String? s) => (s ?? '').trim().toLowerCase();

  /// Finds the company a free-text name belongs to (matches English name, short name or Arabic name).
  DirCompany? find(String? name) {
    final n = _n(name);
    if (n.isEmpty) return null;
    for (final c in list) {
      if (_n(c.name) == n || _n(c.code) == n || _n(c.arabicName) == n) return c;
    }
    return null;
  }

  /// Short Name on top, English full name below. Falls back to the text itself.
  ({String top, String sub}) lines(DirCompany? c, [String? fallback]) {
    if (c == null) return (top: (fallback ?? '').trim().isEmpty ? '—' : fallback!.trim(), sub: '');
    final top = (c.code ?? '').trim().isNotEmpty ? c.code!.trim() : c.name;
    return (top: top, sub: top == c.name ? '' : c.name);
  }

  /// Short company label (Short Name, else the name) in the user's language.
  String label(String? name) => localName(lines(find(name), name).top);
}

// ---------------- names in Bangla (cached spellings from name_translations, filled by the web app) ----------------
final Map<String, String> _bn = {};
final Set<String> _asked = {};
final ValueNotifier<int> localNamesVersion = ValueNotifier(0);
bool _queued = false;

/// Product / company name in the app language (Bangla when the app is in Bangla), else the original.
String localName(String? name) {
  final n = (name ?? '').trim();
  if (n.isEmpty || I18n.instance.lang != 'bn') return name ?? '';
  final hit = _bn[n];
  if (hit != null) return hit;
  if (_asked.add(n) && !_queued) {
    _queued = true;
    Future.delayed(const Duration(milliseconds: 200), _flush);
  }
  return n;
}

/// Bangla name already known on this phone, whatever the app language (for search), or ''.
String cachedLocalName(String name) => _bn[name.trim()] ?? '';

Future<void> _flush() async {
  _queued = false;
  final batch = _asked.where((n) => !_bn.containsKey(n)).take(80).toList();
  if (batch.isEmpty) return;
  try {
    final r = await db.from('name_translations').select('src,out').eq('lang', 'bn').inFilter('src', batch);
    for (final x in r) {
      _bn['${x['src']}'] = '${x['out']}';
    }
    for (final n in batch) {
      _bn.putIfAbsent(n, () => n);
    }
    localNamesVersion.value++;
  } catch (e, st) {
    logError('bangla names', e, st);
  }
}

/// Company short name on top, full name below (web CompanyLine / CompanyName).
class CompanyName extends StatelessWidget {
  final String? name;
  final Widget? trailing;
  const CompanyName(this.name, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([CompanyDirectory.instance, localNamesVersion]),
        builder: (context, _) {
          final d = CompanyDirectory.instance;
          final l = d.lines(d.find(name), name);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Flexible(
                  child:
                      Text(localName(l.top), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              if (trailing != null) ...[const SizedBox(width: 8), Flexible(child: trailing!)],
            ]),
            if (l.sub.isNotEmpty) Text(localName(l.sub), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted)),
          ]);
        },
      );
}

/// Company picker: search as you type; each row shows the Short Name on top and the English full name below.
class CompanyField extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final List<String> extra;
  final String placeholder;
  final VoidCallback? onAddNew;
  final bool allowClear;
  final Key? fieldKey;
  const CompanyField(
      {super.key,
      required this.value,
      required this.onChanged,
      this.extra = const [],
      this.placeholder = 'Search or type company',
      this.onAddNew,
      this.allowClear = false,
      this.fieldKey});
  @override
  State<CompanyField> createState() => _CompanyFieldState();
}

class _CompanyFieldState extends State<CompanyField> {
  late final ctl = TextEditingController(text: widget.value);
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    CompanyDirectory.instance.load();
    focus.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(covariant CompanyField old) {
    super.didUpdateWidget(old);
    if (widget.value != ctl.text) ctl.text = widget.value;
  }

  @override
  void dispose() {
    ctl.dispose();
    focus.dispose();
    super.dispose();
  }

  void _pick(String v) {
    ctl.text = v;
    widget.onChanged(v);
    focus.unfocus();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([CompanyDirectory.instance, localNamesVersion]),
        builder: (context, _) {
          final d = CompanyDirectory.instance;
          final q = ctl.text.trim().toLowerCase();
          bool hit(String? s) => q.isEmpty || (s ?? '').toLowerCase().contains(q);
          final active = d.list.where((c) => c.active).toList();
          final companies = active.where((c) => hit(c.code) || hit(c.name) || hit(c.arabicName)).take(40).toList();
          final known = {
            for (final c in active) ...[c.name, c.code, c.arabicName].whereType<String>().where((s) => s.isNotEmpty).map((s) => s.toLowerCase())
          };
          final others = widget.extra.toSet().where((s) => s.isNotEmpty && !known.contains(s.toLowerCase()) && hit(s)).take(10).toList();
          final cur = d.find(ctl.text);
          final curL = cur == null ? null : d.lines(cur);
          final open = focus.hasFocus && (companies.isNotEmpty || others.isNotEmpty || widget.onAddNew != null);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            TextField(
              key: widget.fieldKey,
              controller: ctl,
              focusNode: focus,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: tr(widget.placeholder),
                suffixIcon: widget.allowClear && ctl.text.isNotEmpty
                    ? IconButton(tooltip: tr('Close'), icon: const Icon(Lucide.x, size: 18), onPressed: () => _pick(''))
                    : null,
              ),
              onChanged: (v) {
                widget.onChanged(v);
                setState(() {});
              },
            ),
            if (curL != null && !focus.hasFocus)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                child: Text('${localName(curL.top)}${curL.sub.isNotEmpty ? ' · ${localName(curL.sub)}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ),
            if (open)
              Container(
                margin: const EdgeInsets.only(top: 4),
                constraints: const BoxConstraints(maxHeight: 256),
                decoration: BoxDecoration(
                    color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border), boxShadow: softShadow()),
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(4), children: [
                  for (final c in companies)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _pick(c.name),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Row(children: [
                          Icon(Lucide.building2, size: 16, color: AppColors.muted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(localName(d.lines(c).top),
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              if (d.lines(c).sub.isNotEmpty)
                                Text(localName(d.lines(c).sub),
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted)),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  for (final s in others)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _pick(s),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Row(children: [
                          Icon(Lucide.building2, size: 16, color: AppColors.muted.withValues(alpha: .5)),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text(localName(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: AppColors.muted))),
                        ]),
                      ),
                    ),
                  if (widget.onAddNew != null)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        focus.unfocus();
                        widget.onAddNew!();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: Row(children: [
                          Icon(Lucide.plus, size: 16, color: AppColors.primary),
                          const SizedBox(width: 8),
                          Text(tr('Add new company'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
                        ]),
                      ),
                    ),
                ]),
              ),
          ]);
        },
      );
}
