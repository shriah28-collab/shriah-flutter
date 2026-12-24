// Invoice Rules (web invoice-rules-dialog.tsx): how each company's invoice must be read, a sample, and its name links.
// Drafting and testing the rules with AI is not here yet, so a rule written here is marked "not tested".
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart' show mustChange, rows;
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
      await mustChange(db.from('price_compare_invoice_rules').delete().eq('id', r['id']));
      safeSet(() => reload++);
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr('Invoice Rules'))),
        bottomNavigationBar:
            FormFooter(FilledButton.icon(key: const Key('ir-add'), onPressed: _edit, icon: const Icon(Lucide.plus), label: Text(tr('Teach a company')))),
        body: AsyncBody<(List<Map<String, dynamic>>, Map<String, (int, int)>)>(
          key: ValueKey(reload),
          load: _load,
          builder: (context, d, _) {
            final shown = d.$1.where((r) => _coName('${r['company_id']}').toLowerCase().contains(q.toLowerCase())).toList();
            return ListView(padding: const EdgeInsets.all(14), children: [
              TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 20), hintText: tr('Search company')),
                  onChanged: (v) => setState(() => q = v.trim())),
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
                            CircularProgressIndicator(
                                value: (pct ?? 0) / 100, color: weak ? AppColors.danger : AppColors.primary, backgroundColor: AppColors.soft),
                            Text(pct == null ? '—' : '$pct%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                          ]),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_coName('${r['company_id']}'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(a == null || a.$1 == 0 ? tr('No imports yet') : '${a.$1} ${tr('lines')} · ${a.$2} ${tr('fixed')} (30 d)',
                                style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ),
                        TextButton(onPressed: () => _edit(r), child: Text(tr('Edit'))),
                        IconButton(tooltip: tr('Remove'), icon: const Icon(Lucide.trash2, color: AppColors.danger), onPressed: () => _remove(r)),
                      ]),
                      if (weak) Text(tr('Rule needs fixing'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.danger)),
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
      final r = rows(await db
          .from('price_compare_name_aliases')
          .select('id,invoice_name,price_compare_products(name)')
          .eq('company_id', widget.companyId)
          .order('invoice_name')
          .limit(1000));
      safeSet(() => list = r);
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextButton(
            onPressed: list == null ? _load : () => setState(() => list = null),
            child: Text(tr(list == null ? 'Name links (invoice name → product)' : 'Hide name links'), style: const TextStyle(fontSize: 12))),
        if (list != null && list!.isEmpty)
          Text(tr('No links yet. They are made when you link a line during an import.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        for (final x in list ?? const <Map<String, dynamic>>[])
          Row(children: [
            Expanded(
                child: Text('${'${x['invoice_name']}'.toUpperCase()} → ${(x['price_compare_products'] as Map?)?['name'] ?? '?'}',
                    style: const TextStyle(fontSize: 12))),
            IconButton(
              tooltip: tr('Remove'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(Lucide.x, size: 16),
              onPressed: () async {
                try {
                  await mustChange(db.from('price_compare_name_aliases').delete().eq('id', x['id']));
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
  bool busy = false;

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
      safeSet(() => sample = u);
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _save() async {
    final id = widget.rule?['company_id']?.toString() ?? CompanyDirectory.instance.find(company)?.id;
    if (id == null) return toast('Pick the company first.', error: true);
    if (text.text.trim().isEmpty) return toast('The rules text is empty.', error: true);
    setState(() => busy = true);
    try {
      if (widget.rule == null) {
        final old = rows(await db.from('price_compare_invoice_rules').select('id').eq('company_id', id).limit(1));
        if (old.isNotEmpty) {
          toast('This company already has rules. Open them with Edit.', error: true);
          return safeSet(() => busy = false);
        }
      }
      await db.from('price_compare_invoice_rules').upsert(
          {'company_id': id, 'instructions': text.text.trim(), 'sample_url': sample, 'updated_by': AppSession.instance.user!.id},
          onConflict: 'company_id');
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
        bottomNavigationBar: FormFooter(FilledButton(key: const Key('ir-save'), onPressed: busy ? null : _save, child: Text(tr('Save rules')))),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          FieldLabel('Company'),
          widget.rule == null
              ? CompanyField(fieldKey: const Key('ir-company'), value: company, extra: const [], onChanged: (v) => company = v)
              : Text(company, style: const TextStyle(fontWeight: FontWeight.w700)),
          FieldLabel('Sample invoice'),
          Row(children: [
            if (sample != null)
              TextButton(
                  onPressed: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(sample!))), child: Text(tr('View'))),
            OutlinedButton.icon(
                onPressed: busy ? null : _pick, icon: const Icon(Lucide.camera, size: 18), label: Text(tr(sample == null ? 'Add photo' : 'Change'))),
          ]),
          FieldLabel('Rules'),
          TextField(
              key: const Key('ir-text'),
              controller: text,
              minLines: 8,
              maxLines: 16,
              decoration: InputDecoration(hintText: tr('Write how to read this invoice (Bangla is fine).'))),
          const SizedBox(height: 8),
          Text(tr('Not tested with AI here. Test it in the web app before you rely on it.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      );
}
