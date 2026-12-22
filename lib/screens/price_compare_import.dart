// Import from Invoice (web components/price-compare/invoice-import-dialog.tsx), typed lines.
// AI reading and Invoice Rules are not here yet. The invoice page can be scanned or attached and is kept as the memo.
// Every line is saved on its own: saved lines leave the list, lines that failed stay for another try.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/calc.dart' show fetchAllRows, rows;
import '../core/company_dir.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/pc_memos.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/money.dart';
import '../logic/price_compare.dart' show packFromName;
import '../logic/price_import.dart';
import '../ui/attachments.dart';
import '../ui/doc_scan.dart';
import '../ui/memo_view.dart';
import '../ui/widgets.dart';
import 'price_compare_screen.dart' show pcCompanyNames;
import 'purchase_tax_screen.dart' show supplierForm;

class _ImportLine {
  final name = TextEditingController();
  final price = TextEditingController();
  String unit = 'ctn';
  bool get isEmpty => name.text.trim().isEmpty && price.text.trim().isEmpty;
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
  String company = '';
  final invoiceNo = TextEditingController();
  String invoiceDate = riyadhToday();
  final lines = <_ImportLine>[_ImportLine()];
  List<String> companies = [];
  String? duplicateWarning, attachment;
  bool saving = false, uploading = false, savedSome = false;
  int _dupAsk = 0;

  @override
  void initState() {
    super.initState();
    pcCompanyNames().then((v) => safeSet(() => companies = v), onError: (Object e, StackTrace st) => logError('pc names', e, st));
  }

  @override
  void dispose() {
    invoiceNo.dispose();
    for (final l in lines) {
      l.dispose();
    }
    super.dispose();
  }

  String? get companyId => CompanyDirectory.instance.find(company)?.id;

  /// Web: the same company + invoice number already imported → warn before saving.
  Future<void> _checkDuplicate() async {
    final ask = ++_dupAsk, inv = invoiceNo.text.trim(), co = company.trim();
    if (inv.isEmpty || co.isEmpty) return safeSet(() => duplicateWarning = null);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (ask != _dupAsk) return;
    try {
      final hit = findEarlierImport(
        rows(await db.from('price_compare_imports').select('company_id,company_name,created_at').eq('invoice_no', inv).order('created_at', ascending: false).limit(50)),
        companyId: companyId,
        companyName: co,
      );
      if (ask != _dupAsk) return;
      safeSet(() => duplicateWarning = hit == null ? null : '${tr('Invoice already imported on')} ${fmtDateTime(hit['created_at'])}');
    } catch (e, st) {
      logError('pc import dup', e, st);
    }
  }

  Future<void> _attach(Future<PickedFile?> Function() pick) async {
    try {
      final f = await pick();
      if (f == null) return;
      safeSet(() => uploading = true);
      final u = await uploadMemo(f);
      safeSet(() => attachment = u);
    } on PlatformException catch (e) {
      toast(e.message ?? tr('Scanner not available'), error: true);
    } catch (e) {
      toastError(e);
    }
    safeSet(() => uploading = false);
  }

  /// Document scanner: one page is kept as a picture, several pages become one PDF.
  Future<PickedFile?> _scan() async {
    final pages = await nativeDocScan();
    if (pages.isEmpty) return null;
    if (pages.length == 1) return PickedFile('invoice.jpg', pages.first);
    final doc = pw.Document();
    for (final p in pages) {
      final img = pw.MemoryImage(p);
      doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: pw.EdgeInsets.zero, build: (_) => pw.Center(child: pw.Image(img, fit: pw.BoxFit.contain))));
    }
    return PickedFile('invoice.pdf', await doc.save());
  }

  Future<void> _saveLine(_ImportLine l, String co, Map<String, String> known) async {
    final uid = AppSession.instance.user!.id;
    final name = l.name.text.trim(), key = pcMatchKey(name);
    var pid = known[key];
    if (pid == null) {
      final p = await db.from('price_compare_products').insert({'name': name, 'pcs_per_ctn': packFromName(name), 'user_id': uid}).select('id').single();
      pid = known[key] = '${p['id']}';
    }
    await db.from('price_compare_records').insert({
      'product_id': pid, 'record_date': invoiceDate, 'supplier_name': co, 'purchase_price': double.parse(l.price.text.trim()), 'price_unit': l.unit,
      'invoice_no': invoiceNo.text.trim().isEmpty ? null : invoiceNo.text.trim(), 'image_url': attachment, 'user_id': uid,
    });
  }

  Future<void> _save() async {
    final co = company.trim(), inv = invoiceNo.text.trim();
    if (co.isEmpty) return toast('Company name is required', error: true);
    final todo = lines.where((l) => !l.isEmpty).toList();
    if (todo.isEmpty) return toast('Add at least one line with a name and price', error: true);
    for (final l in todo) {
      if (pcMatchKey(l.name.text).isEmpty || (double.tryParse(l.price.text.trim()) ?? 0) <= 0) {
        return toast('${tr('Every line needs a product name and a price')}${l.name.text.trim().isEmpty ? '' : ': ${l.name.text.trim()}'}', error: true);
      }
    }
    if (duplicateWarning != null && !await confirm(context, 'Save this invoice again?', message: duplicateWarning)) return;
    if (!mounted) return;
    setState(() => saving = true);
    final done = <_ImportLine>[];
    try {
      // All products, page by page: the server returns at most 1000 rows at a time.
      final known = productsByKey(await fetchAllRows(() => db.from('price_compare_products').select('id,name').order('created_at').order('id')));
      for (final l in todo) {
        try {
          await _saveLine(l, co, known);
          done.add(l);
        } catch (e, st) {
          if (!handleEntryRuleError(e)) logError('pc import line', e, st);
        }
      }
    } catch (e) {
      toastError(e);
      return safeSet(() => saving = false);
    }
    if (done.isNotEmpty) {
      savedSome = true;
      try {
        await db.from('price_compare_imports').insert({
          'company_id': companyId, 'company_name': co, 'invoice_no': inv.isEmpty ? null : inv, 'invoice_date': invoiceDate,
          'total': sumSar(done.map((l) => l.price.text.trim())), 'lines_saved': done.length, 'lines_skipped': 0, 'lines_total': done.length, 'lines_corrected': 0,
          'attachment_url': attachment, 'created_by': AppSession.instance.user!.id,
        });
      } catch (e, st) {
        logError('pc import log', e, st); // the prices are saved; only the history line is missing
      }
    }
    if (!mounted) return;
    if (done.length == todo.length) {
      toast('${tr('Saved')}: ${done.length}');
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      lines.removeWhere(done.contains);
      saving = false;
    });
    for (final l in done) {
      l.dispose();
    }
    toast('${done.length} ${tr('saved')}, ${todo.length - done.length} ${tr('not saved. Check the lines left and save again.')}', error: true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !savedSome && !saving,
        // Some lines may already be saved: tell the list to reload.
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !saving) Navigator.pop(context, true);
        },
        child: Scaffold(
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
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(key: const Key('pci-save'), onPressed: saving || uploading ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save'))),
            ),
          ),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            FieldLabel('Company Name *'),
            CompanyField(
              fieldKey: const Key('pci-company'),
              value: company,
              extra: companies,
              onChanged: (v) {
                company = v;
                _checkDuplicate();
              },
              onAddNew: () async {
                if (await supplierForm(context, needsReason: false)) await CompanyDirectory.instance.load(force: true);
              },
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(key: const Key('pci-invoice-no'), controller: invoiceNo, maxLength: 60, decoration: InputDecoration(labelText: tr('Invoice No'), counterText: ''), onChanged: (_) => _checkDuplicate()),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('pci-date'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(fmtDate(invoiceDate)),
                  onPressed: () async {
                    final d = await pickDate(context, DateTime.tryParse(invoiceDate) ?? riyadhNow());
                    if (d != null) safeSet(() => invoiceDate = ymd(d));
                  },
                ),
              ),
            ]),
            if (duplicateWarning != null)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
                child: Text(duplicateWarning!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 12),
            if (attachment == null)
              Row(children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const Key('pci-scan'),
                    onPressed: uploading || saving ? null : () => _attach(_scan),
                    icon: const Icon(Icons.document_scanner_outlined, size: 18),
                    label: Text(tr(uploading ? 'Uploading…' : 'Scan invoice')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('pci-attach'),
                    onPressed: uploading || saving ? null : () => _attach(() => pickAttachment(context)),
                    icon: const Icon(Icons.attach_file, size: 18),
                    label: Text(tr('Attach')),
                  ),
                ),
              ])
            else
              Row(children: [
                Icon(Icons.receipt_long_outlined, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('Invoice attached'), style: const TextStyle(fontWeight: FontWeight.w600))),
                TextButton(onPressed: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(attachment!))), child: Text(tr('View'))),
                IconButton(tooltip: tr('Remove'), icon: const Icon(Icons.close), onPressed: saving ? null : () => setState(() => attachment = null)),
              ]),
            const SizedBox(height: 16),
            for (final (i, l) in lines.indexed)
              Padding(
                key: ObjectKey(l),
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(children: [
                  TextField(key: Key('pci-name-$i'), controller: l.name, decoration: InputDecoration(labelText: '${tr('Product')} ${i + 1}')),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        key: Key('pci-price-$i'),
                        controller: l.price,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        decoration: InputDecoration(labelText: '${tr('Price')} / ${tr(l.unit == 'pc' ? 'piece' : 'carton')}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SegmentedButton<String>(
                      key: Key('pci-unit-$i'),
                      showSelectedIcon: false,
                      segments: [ButtonSegment(value: 'ctn', label: Text(tr('Carton'))), ButtonSegment(value: 'pc', label: Text(tr('Piece')))],
                      selected: {l.unit},
                      onSelectionChanged: saving ? null : (v) => setState(() => l.unit = v.first),
                    ),
                    IconButton(tooltip: tr('Remove'), icon: const Icon(Icons.close), onPressed: lines.length == 1 || saving ? null : () => setState(() => lines.removeAt(i).dispose())),
                  ]),
                ]),
              ),
            TextButton.icon(key: const Key('pci-add-line'), onPressed: saving ? null : () => setState(() => lines.add(_ImportLine())), icon: const Icon(Icons.add), label: Text(tr('Add Line'))),
          ]),
        ),
      );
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
