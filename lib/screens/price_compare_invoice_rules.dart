// Invoice Rules (web invoice-rules-dialog.tsx): how each company's invoice must be read, a sample, and its name links.
// AI writes a first version from a sample photo and reads the sample with the rules, so the prices can be checked before saving.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../ui/lucide.dart';
import '../core/ai.dart';
import '../core/calc.dart' show rows;
import '../core/company_dir.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/pc_memos.dart';
import '../core/pc_search.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/memo_view.dart';
import '../ui/widgets.dart';

String _coName(String id) {
  final d = CompanyDirectory.instance;
  return d.lines(d.list.where((c) => c.id == id).firstOrNull, '—').top;
}

class InvoiceRulesScreen extends StatefulWidget {
  const InvoiceRulesScreen({super.key});
  @override
  State<InvoiceRulesScreen> createState() => _InvoiceRulesScreenState();
}

class _InvoiceRulesScreenState extends State<InvoiceRulesScreen> {
  int reload = 0;
  String q = '';

  Future<(List<Map<String, dynamic>>, Map<String, (int, int)>)> _load() async {
    await CompanyDirectory.instance.load();
    final list = rows(await db.from('price_compare_invoice_rules').select());
    final acc = <String, (int, int)>{};
    final since = DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String();
    for (final r in rows(await db.from('price_compare_imports').select('company_id,lines_total,lines_corrected').gte('created_at', since).limit(1000))) {
      if (r['company_id'] == null) continue;
      final o = acc['${r['company_id']}'] ?? (0, 0);
      acc['${r['company_id']}'] = (o.$1 + toNum(r['lines_total']).toInt(), o.$2 + toNum(r['lines_corrected']).toInt());
    }
    return (list, acc);
  }

  Future<void> _edit([Map<String, dynamic>? rule]) async {
    final ok = await pushSheet<bool>(context, (_) => _RuleForm(rule));
    if (ok == true) safeSet(() => reload++);
  }

  Future<void> _remove(Map<String, dynamic> r) async {
    if (!await confirm(context, 'Remove these rules?', message: _coName('${r['company_id']}'), ok: 'Remove', danger: true)) return;
    try {
      await db.from('price_compare_invoice_rules').delete().eq('id', r['id']);
      safeSet(() => reload++);
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr('Invoice Rules'))),
        bottomNavigationBar: FormFooter(FilledButton.icon(key: const Key('ir-add'), onPressed: _edit, icon: const Icon(Lucide.plus), label: Text(tr('Teach a company')))),
        body: AsyncBody<(List<Map<String, dynamic>>, Map<String, (int, int)>)>(
          key: ValueKey(reload),
          load: _load,
          builder: (context, d, _) {
            final shown = d.$1.where((r) => _coName('${r['company_id']}').toLowerCase().contains(q.toLowerCase())).toList();
            return ListView(padding: const EdgeInsets.all(14), children: [
              TextField(decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 20), hintText: tr('Search company')), onChanged: (v) => setState(() => q = v.trim())),
              const SizedBox(height: 8),
              if (d.$1.isEmpty) EmptyState(tr('No rules yet'), icon: Lucide.bookOpen),
              for (final r in shown)
                () {
                  final a = d.$2['${r['company_id']}'];
                  final pct = a == null || a.$1 == 0 ? null : ((a.$1 - a.$2) / a.$1 * 100).round();
                  final weak = pct != null && a!.$1 >= 10 && pct < 85;
                  return Panel(
                    borderColor: weak ? AppColors.danger.withValues(alpha: .4) : null,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: Stack(alignment: Alignment.center, children: [
                            CircularProgressIndicator(value: (pct ?? 0) / 100, color: weak ? AppColors.danger : AppColors.primary, backgroundColor: AppColors.soft),
                            Text(pct == null ? '—' : '$pct%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                          ]),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_coName('${r['company_id']}'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(a == null || a.$1 == 0 ? tr('No imports yet') : '${a.$1} ${tr('lines')} · ${a.$2} ${tr('fixed')} (30 d)', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                          ]),
                        ),
                        TextButton(onPressed: () => _edit(r), child: Text(tr('Edit'))),
                        IconButton(tooltip: tr('Remove'), icon: const Icon(Lucide.trash2, color: AppColors.danger), onPressed: () => _remove(r)),
                      ]),
                      if (weak) Text(tr('Rule needs fixing'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger)),
                      _NameLinks('${r['company_id']}'),
                    ]),
                  );
                }(),
            ]);
          },
        ),
      );
}

/// Remembered "invoice name → product" links of one company; wrong ones can be removed.
class _NameLinks extends StatefulWidget {
  final String companyId;
  const _NameLinks(this.companyId);
  @override
  State<_NameLinks> createState() => _NameLinksState();
}

class _NameLinksState extends State<_NameLinks> {
  List<Map<String, dynamic>>? list;

  Future<void> _load() async {
    try {
      final r = rows(await db.from('price_compare_name_aliases').select('id,invoice_name,price_compare_products(name)').eq('company_id', widget.companyId).order('invoice_name').limit(1000));
      safeSet(() => list = r);
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextButton(onPressed: list == null ? _load : () => setState(() => list = null), child: Text(tr(list == null ? 'Name links (invoice name → product)' : 'Hide name links'), style: const TextStyle(fontSize: 12))),
        if (list != null && list!.isEmpty) Text(tr('No links yet. They are made when you link a line during an import.'), style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
        for (final x in list ?? const <Map<String, dynamic>>[])
          Row(children: [
            Expanded(child: Text('${'${x['invoice_name']}'.toUpperCase()} → ${(x['price_compare_products'] as Map?)?['name'] ?? '?'}', style: const TextStyle(fontSize: 11.5))),
            IconButton(
              tooltip: tr('Remove'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Lucide.x, size: 16),
              onPressed: () async {
                try {
                  await db.from('price_compare_name_aliases').delete().eq('id', x['id']);
                  PcSearch.instance.reset();
                  safeSet(() => list!.remove(x));
                } catch (e) {
                  toastError(e);
                }
              },
            ),
          ]),
      ]);
}

class _RuleForm extends StatefulWidget {
  final Map<String, dynamic>? rule;
  const _RuleForm(this.rule);
  @override
  State<_RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends State<_RuleForm> {
  late String company = widget.rule == null ? '' : _coName('${widget.rule!['company_id']}');
  late final text = TextEditingController(text: '${widget.rule?['instructions'] ?? ''}');
  late String? sample = widget.rule?['sample_url']?.toString();
  bool busy = false, working = false;
  Uint8List? photo;
  Map<String, dynamic>? fingerprint, tested;
  String testedText = '';

  String? get _companyId => widget.rule?['company_id']?.toString() ?? CompanyDirectory.instance.find(company)?.id;

  Future<String> _samplePhoto() async {
    if (photo == null) {
      final url = await resolveMemo(sample);
      if (url == null) throw Exception(tr('Add a photo of a sample invoice first.'));
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception(tr('The invoice picture could not be loaded.'));
      photo = r.bodyBytes;
    }
    return aiPhoto(photo!);
  }

  Future<void> _ai(Future<void> Function(String image, String companyId) job) async {
    final id = _companyId;
    if (id == null) return toast('Pick the company first.', error: true);
    FocusScope.of(context).unfocus();
    setState(() => working = true);
    try {
      await job(await _samplePhoto(), id);
    } catch (e, st) {
      logError('invoice rule ai', e, st);
      toastError(e);
    }
    safeSet(() => working = false);
  }

  Future<void> _draft() async {
    if (text.text.trim().isNotEmpty && !await confirm(context, 'Write the rules again with AI?', message: 'The text below is replaced.', ok: 'Write again')) return;
    if (!mounted) return;
    await _ai((image, id) async {
      final r = await callAi('ai_draft_rules', {'image': image, 'company': _coName(id)});
      safeSet(() {
        text.text = '${r['text'] ?? ''}';
        fingerprint = r['fingerprint'] is Map ? Map<String, dynamic>.from(r['fingerprint'] as Map) : null;
        tested = null;
      });
      toast("Draft ready — read it, fix what's wrong, then test it.");
    });
  }

  Future<void> _test() async {
    final rule = text.text.trim();
    if (rule.isEmpty) return toast('The rules text is empty.', error: true);
    await _ai((image, id) async {
      final r = await callAi('ai_scan_items', {'image': image, 'companyId': id, 'rule': rule});
      safeSet(() {
        tested = r;
        testedText = rule;
      });
    });
  }

  Widget _result(Map<String, dynamic> r) {
    final ok = r['totals_match'] != false;
    String m(dynamic v) => v is num ? v.toStringAsFixed(2) : '—';
    return Panel(
      borderColor: (ok ? AppColors.success : AppColors.danger).withValues(alpha: .5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr(ok ? 'Lines add up to the invoice total' : "Lines don't add up to the total — check prices."), style: TextStyle(fontWeight: FontWeight.w700, color: ok ? AppColors.success : AppColors.danger)),
        Text('${tr('Invoice No')} ${r['invoice_no'] ?? '—'} · ${r['invoice_date'] ?? '—'} · ${tr('Total')} ${m(r['total_after_tax'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 6),
        for (final x in (r['items'] as List? ?? const []).whereType<Map>())
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(child: Text('${x['name']}', style: const TextStyle(fontSize: 12.5))),
              const SizedBox(width: 8),
              Text('${x['qty'] ?? 1} × ${m(x['unit_price'])}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            ]),
          ),
      ]),
    );
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final f = await pickAttachment(context, allowPdf: false);
      if (f == null) return;
      safeSet(() => busy = true);
      final u = await uploadMemo(f);
      safeSet(() {
        sample = u;
        photo = f.bytes;
        tested = null;
      });
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _save() async {
    final id = _companyId;
    if (id == null) return toast('Pick the company first.', error: true);
    if (text.text.trim().isEmpty) return toast('The rules text is empty.', error: true);
    if (testedText != text.text.trim() && !await confirm(context, 'Save without a test?', message: 'These rules were not tested on the sample. Wrong rules give wrong prices.', ok: 'Save anyway')) return;
    if (!mounted) return;
    setState(() => busy = true);
    try {
      if (widget.rule == null) {
        final old = rows(await db.from('price_compare_invoice_rules').select('id').eq('company_id', id).limit(1));
        if (old.isNotEmpty) {
          toast('This company already has rules. Open them with Edit.', error: true);
          return safeSet(() => busy = false);
        }
      }
      await db.from('price_compare_invoice_rules').upsert({'company_id': id, 'instructions': text.text.trim(), 'sample_url': sample, if (fingerprint != null) 'fingerprint': fingerprint, 'updated_by': AppSession.instance.user!.id}, onConflict: 'company_id');
      toast('Saved');
      if (mounted) Navigator.pop(context, true);
      return;
    } catch (e, st) {
      logError('invoice rule', e, st);
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr(widget.rule == null ? 'Teach a company' : 'Invoice Rules'))),
        bottomNavigationBar: FormFooter(FilledButton(key: const Key('ir-save'), onPressed: busy || working ? null : _save, child: Text(tr('Save rules')))),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          FieldLabel('Company'),
          widget.rule == null ? CompanyField(fieldKey: const Key('ir-company'), value: company, extra: const [], onChanged: (v) => company = v) : Text(company, style: const TextStyle(fontWeight: FontWeight.w700)),
          FieldLabel('Sample invoice'),
          Row(children: [
            if (sample != null) TextButton(onPressed: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(sample!))), child: Text(tr('View'))),
            OutlinedButton.icon(onPressed: busy ? null : _pick, icon: const Icon(Lucide.camera, size: 18), label: Text(tr(sample == null ? 'Add photo' : 'Change'))),
          ]),
          FieldLabel('Rules'),
          TextField(key: const Key('ir-text'), controller: text, minLines: 8, maxLines: 16, decoration: InputDecoration(hintText: tr('Write how to read this invoice (Bangla is fine).'))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton.icon(key: const Key('ir-draft'), onPressed: busy || working || sample == null ? null : _draft, icon: Icon(Lucide.sparkles, size: 17, color: AppColors.primary), label: Text(tr('Write with AI'), maxLines: 1))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(key: const Key('ir-test'), onPressed: busy || working || sample == null ? null : _test, icon: const Icon(Lucide.scanText, size: 17), label: Text(tr('Test on sample'), maxLines: 1))),
          ]),
          if (working) const Padding(padding: EdgeInsets.all(16), child: Loading()),
          if (!working && tested != null) _result(tested!),
        ]),
      );
}
