// Port (first part) of src/components/price-compare/invoice-import-dialog.tsx: Import from Invoice, typed lines.
// Scan / AI reading and Invoice Rules come in later parts. Saves the same rows the web app saves:
// one price record per line (company, invoice date as memo date), new products created when no match,
// and one price_compare_imports row per invoice (used for the duplicate-invoice warning).
import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/log.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'price_compare_screen.dart' show pcCompanyNames;

/// Same matching as the web app: ignore spaces, symbols and case.
String pcMatchKey(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06ff]+'), '');

class _ImportLine {
  final name = TextEditingController();
  final price = TextEditingController();
  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class PriceCompareImportScreen extends StatefulWidget {
  const PriceCompareImportScreen({super.key});
  @override
  State<PriceCompareImportScreen> createState() => _PriceCompareImportScreenState();
}

class _PriceCompareImportScreenState extends State<PriceCompareImportScreen> {
  final company = TextEditingController();
  final invoiceNo = TextEditingController();
  String invoiceDate = riyadhToday();
  final lines = <_ImportLine>[_ImportLine()];
  List<String> companies = [];
  String? duplicateWarning;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    pcCompanyNames().then((v) => safeSet(() => companies = v), onError: (Object e, StackTrace st) => logError('pc names', e, st));
  }

  @override
  void dispose() {
    company.dispose();
    invoiceNo.dispose();
    for (final l in lines) {
      l.dispose();
    }
    super.dispose();
  }

  /// Web: the same company + invoice number already imported → warn before saving.
  Future<void> _checkDuplicate() async {
    final inv = invoiceNo.text.trim();
    final co = company.text.trim();
    if (inv.isEmpty || co.isEmpty) return safeSet(() => duplicateWarning = null);
    try {
      final rows = await db
          .from('price_compare_imports')
          .select('invoice_date,created_at')
          .eq('company_name', co)
          .eq('invoice_no', inv)
          .order('created_at', ascending: false)
          .limit(1);
      final list = rows as List;
      safeSet(() => duplicateWarning = list.isEmpty
          ? null
          : tr('Invoice already imported on ') + '${list.first['created_at'] ?? ''}'.split('T').first);
    } catch (e, st) {
      logError('pc import dup', e, st);
    }
  }

  Future<String> _productIdFor(String name, Map<String, String> known) async {
    final key = pcMatchKey(name);
    if (known.containsKey(key)) return known[key]!;
    final created = await db
        .from('price_compare_products')
        .insert({'name': name.trim(), 'user_id': AppSession.instance.user!.id})
        .select('id')
        .single();
    final id = '${created['id']}';
    known[key] = id;
    return id;
  }

  Future<void> _save() async {
    final co = company.text.trim();
    final inv = invoiceNo.text.trim();
    if (co.isEmpty) return toast(tr('Company name is required'), error: true);
    if (invoiceDate.isEmpty) return toast(tr('Invoice date is required'), error: true);
    final valid = lines.where((l) => l.name.text.trim().isNotEmpty && (double.tryParse(l.price.text.trim()) ?? 0) > 0).toList();
    if (valid.isEmpty) return toast(tr('Add at least one line with a name and price'), error: true);
    setState(() => saving = true);
    var saved = 0;
    var skipped = 0;
    var total = 0.0;
    try {
      // Existing products, keyed by the matching rule (no duplicate products).
      final known = <String, String>{};
      for (final p in (await db.from('price_compare_products').select('id,name').limit(5000)) as List) {
        known.putIfAbsent(pcMatchKey('${p['name'] ?? ''}'), () => '${p['id']}');
      }
      for (final l in valid) {
        final price = double.parse(l.price.text.trim());
        try {
          final pid = await _productIdFor(l.name.text, known);
          await db.from('price_compare_records').insert({
            'product_id': pid,
            'record_date': invoiceDate,
            'supplier_name': co,
            'purchase_price': price,
            'user_id': AppSession.instance.user!.id,
          });
          saved++;
          total += price;
        } catch (e) {
          if (handleEntryRuleError(e)) {
            if (mounted) {
              setState(() => saving = false);
              Navigator.pop(context, false);
            }
            return;
          }
          skipped++;
          logError('pc import line', e, StackTrace.current);
        }
      }
      await db.from('price_compare_imports').insert({
        'company_id': null,
        'company_name': co,
        'invoice_no': inv.isEmpty ? null : inv,
        'invoice_date': invoiceDate,
        'total': total,
        'lines_saved': saved,
        'lines_skipped': skipped,
        'lines_total': valid.length,
        'lines_corrected': 0,
        'attachment_url': null,
        'created_by': AppSession.instance.user!.id,
      });
      toast(tr('Saved') + ': $saved');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (handleEntryRuleError(e)) {
        if (mounted) Navigator.pop(context, false);
      } else {
        toastError(e);
      }
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Import from Invoice')),
        actions: [
          IconButton(
            key: const Key('pci-history'),
            tooltip: tr('Import history'),
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PriceCompareImportHistory())),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Autocomplete<String>(
            initialValue: TextEditingValue(text: company.text),
            optionsBuilder: (v) => companies.where((c) => c.toLowerCase().contains(v.text.trim().toLowerCase())).take(20),
            onSelected: (v) {
              company.text = v;
              _checkDuplicate();
            },
            fieldViewBuilder: (ctx, ctrl, node, onSubmit) => TextField(
              controller: ctrl,
              focusNode: node,
              key: const Key('pci-company'),
              decoration: InputDecoration(labelText: tr('Company')),
              onChanged: (v) {
                company.text = v;
                _checkDuplicate();
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: invoiceNo,
                key: const Key('pci-invoice-no'),
                decoration: InputDecoration(labelText: tr('Invoice No')),
                onChanged: (_) => _checkDuplicate(),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('pci-date'),
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(invoiceDate),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.tryParse(invoiceDate) ?? DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setState(() => invoiceDate = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
                },
              ),
            ),
          ]),
          if (duplicateWarning != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
              child: Text(duplicateWarning!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
            ),
          ],
          const SizedBox(height: 16),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(controller: lines[i].name, decoration: InputDecoration(labelText: '${tr('Product')} ${i + 1}')),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: lines[i].price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('Purchase Price')),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: lines.length == 1
                      ? null
                      : () => setState(() {
                            lines.removeAt(i).dispose();
                          }),
                ),
              ]),
            ),
          TextButton.icon(
            onPressed: () => setState(() => lines.add(_ImportLine())),
            icon: const Icon(Icons.add),
            label: Text(tr('Add Line')),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('pci-save'),
            onPressed: saving ? null : _save,
            child: Text(saving ? tr('Saving…') : tr('Save')),
          ),
        ],
      ),
    );
  }
}

/// Import history (web: listImports, newest first).
class PriceCompareImportHistory extends StatelessWidget {
  const PriceCompareImportHistory({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Import history'))),
      body: AsyncBody<List<dynamic>>(
        load: () async => (await db.from('price_compare_imports').select().order('created_at', ascending: false).limit(20)) as List,
        builder: (context, list, reload) {
          if (list.isEmpty) return EmptyState(tr('No imports yet'), icon: Icons.receipt_long_outlined);
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = list[i] as Map;
              return ListTile(
                title: Text('${r['company_name'] ?? '—'} · ${tr('Invoice No')} ${r['invoice_no'] ?? '—'}'),
                subtitle: Text('${r['invoice_date'] ?? ''} · ${tr('Saved')}: ${r['lines_saved'] ?? 0} / ${r['lines_total'] ?? 0}'),
                trailing: Text(toNum(r['total']).toStringAsFixed(2)),
              );
            },
          );
        },
      ),
    );
  }
}
