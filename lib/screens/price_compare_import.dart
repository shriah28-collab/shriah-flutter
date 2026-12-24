// Import from Invoice → Check prices (web components/price-compare/invoice-import-dialog.tsx), typed lines.
// AI reads the photo (edge function flutter-ai) and fills the lines; the person checks them. Every line is saved on its own, in one database transaction:
// saved lines leave the list, lines that failed stay for another try and are never saved twice.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart' show ImagePicker;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ui/lucide.dart';
import '../core/ai.dart';
import '../core/calc.dart' show fetchAllRows, rows;
import '../core/company_dir.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/pc_memos.dart';
import '../core/pc_search.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/price_compare.dart';
import '../logic/price_import.dart';
import '../logic/price_search.dart';
import '../ui/attachments.dart';
import '../ui/doc_scan.dart';
import '../ui/find_image.dart';
import '../ui/memo_view.dart';
import '../ui/scanner.dart';
import '../ui/widgets.dart';
import 'price_compare_screen.dart' show cleanProductPhoto, pcCompanyNames, uploadProductFile;
import 'price_compare_tools.dart' show pcThumb, pickPcProduct;
import 'purchase_tax_screen.dart' show ptEntryFromInvoice, supplierForm;

const _green = Color(0xFF047857), _amber = Color(0xFFB45309), _blue = Color(0xFF0369A1);

/// A line on the screen: its data and the text boxes that edit it.
class _Card {
  final ImportLine l;
  late final name = TextEditingController(text: l.name), price = TextEditingController(text: l.price), sale = TextEditingController(text: l.sale);
  late final barcode = TextEditingController(text: l.barcode), pack = TextEditingController(text: '${l.pack ?? ''}');
  Timer? wait;
  bool ticked = false; // the person chose the tick; it is not changed automatically any more
  bool photo = false;
  Map<String, dynamic>? barcodeOwner;
  _Card(this.l);
  void dispose() {
    wait?.cancel();
    for (final c in [name, price, sale, barcode, pack]) {
      c.dispose();
    }
  }
}

class PriceCompareImportScreen extends StatefulWidget {
  const PriceCompareImportScreen({super.key});
  @override
  State<PriceCompareImportScreen> createState() => _PriceCompareImportScreenState();
}

class _PriceCompareImportScreenState extends State<PriceCompareImportScreen> {
  String company = '', invoiceDate = riyadhToday(), view = 'all';
  final invoiceNo = TextEditingController(), total = TextEditingController();
  final cards = <_Card>[_Card(ImportLine(uuidV4()))];
  List<String> companies = [];
  List<Map<String, dynamic>> drafts = [];
  Map<String, String> aliases = const {};
  String? aliasesOf, duplicateWarning, attachment, draftId;
  PickedFile? file; // the invoice picture of this session, for Purchase Tax
  bool saving = false, uploading = false, savedSome = false, finished = false, reading = false, finding = false;
  List<Uint8List> pages = []; // the invoice photos AI reads
  bool? totalsMatch; // false: the lines AI read do not add up to the invoice total
  Map<String, dynamic> _webResult = {}; // what AI read, also kept when a draft is continued
  int _dupAsk = 0, _resumed = 0;
  Timer? _draftWait;
  Future<void> _draftChain = Future.value();

  @override
  void initState() {
    super.initState();
    CompanyDirectory.instance.load();
    pcCompanyNames().then((v) => safeSet(() => companies = v), onError: (Object e, StackTrace st) => logError('pc names', e, st));
    _loadDrafts();
  }

  @override
  void dispose() {
    _draftWait?.cancel();
    invoiceNo.dispose();
    total.dispose();
    for (final c in cards) {
      c.dispose();
    }
    super.dispose();
  }

  String? get companyId => CompanyDirectory.instance.find(company)?.id;
  String _coKey(String name) => CompanyDirectory.instance.find(name)?.id ?? name.trim().toLowerCase();
  bool _mine(String name) => company.trim().isNotEmpty && _coKey(name) == _coKey(company);
  List<ImportLine> get lines => [for (final c in cards) if (!c.l.isEmpty) c.l];

  // ---------------- drafts ----------------
  Future<void> _loadDrafts() async {
    try {
      final me = AppSession.instance.user!.id;
      await db.from('price_compare_import_drafts').delete().eq('created_by', me).lt('updated_at', DateTime.now().toUtc().subtract(const Duration(days: 7)).toIso8601String());
      final r = rows(await db.from('price_compare_import_drafts').select('id,company_id,company_name,invoice_no,line_count,state,updated_at').eq('created_by', me).order('updated_at', ascending: false).limit(10));
      safeSet(() => drafts = r);
    } catch (e, st) {
      logError('pc drafts', e, st);
    }
  }

  Map<String, dynamic> _draftRow() {
    final no = invoiceNo.text.trim();
    return {
      'company_id': companyId, 'company_name': company.trim().isEmpty ? null : company.trim(), 'invoice_no': no.isEmpty ? null : no, 'line_count': lines.length,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'state': {
        'v': 1,
        'result': {
          'items': const [], 'columns': const [], 'invoice_date': null, ..._webResult,
          'invoice_no': no.isEmpty ? null : no, 'company_key': companyId, 'total_after_tax': double.tryParse(total.text.trim()),
        },
        'companyName': company.trim(), 'masterDate': invoiceDate, 'attachment': attachment, 'pickedCo': companyId ?? 'auto', 'salePct': '15', 'needsCheck': true,
        'rows': [for (final l in lines) l.toDraft(invoiceDate)],
      },
    };
  }

  /// Every change is kept as a draft that can be continued on any device, also in the web app.
  void _touch() {
    safeSet(() {});
    _draftWait?.cancel();
    _draftWait = Timer(const Duration(milliseconds: 1500), _saveDraft);
  }

  void _saveDraft() {
    if (!mounted || saving || finished || (lines.isEmpty && attachment == null)) return;
    final row = _draftRow();
    _draftChain = _draftChain.then((_) async {
      if (finished) return;
      try {
        final id = draftId;
        if (id == null) {
          draftId = '${(await db.from('price_compare_import_drafts').insert(row).select('id').single())['id']}';
        } else {
          await db.from('price_compare_import_drafts').update(row).eq('id', id);
        }
      } catch (e, st) {
        logError('pc draft save', e, st);
      }
    });
  }

  Future<void> _dropDraft() async {
    finished = true;
    _draftWait?.cancel();
    await _draftChain;
    final id = draftId;
    draftId = null;
    if (id == null) return;
    try {
      await db.from('price_compare_import_drafts').delete().eq('id', id);
    } catch (e, st) {
      logError('pc draft delete', e, st);
    }
  }

  void _resume(Map<String, dynamic> d) {
    final st = d['state'] is Map ? Map<String, dynamic>.from(d['state'] as Map) : <String, dynamic>{};
    final res = st['result'] is Map ? Map<String, dynamic>.from(st['result'] as Map) : <String, dynamic>{};
    for (final c in cards) {
      c.dispose();
    }
    setState(() {
      _resumed++;
      draftId = '${d['id']}';
      _webResult = res;
      company = '${st['companyName'] ?? d['company_name'] ?? ''}';
      invoiceNo.text = '${res['invoice_no'] ?? d['invoice_no'] ?? ''}';
      total.text = res['total_after_tax'] == null ? '' : '${res['total_after_tax']}';
      if ('${st['masterDate'] ?? ''}'.isNotEmpty) invoiceDate = '${st['masterDate']}';
      attachment = st['attachment']?.toString();
      file = null;
      pages = [];
      totalsMatch = res['totals_match'] is bool ? res['totals_match'] as bool : null;
      cards
        ..clear()
        ..addAll([for (final r in (st['rows'] as List? ?? const []).whereType<Map>()) _Card(ImportLine.fromDraft(r, uuidV4()))..ticked = true]);
      if (cards.isEmpty) cards.add(_Card(ImportLine(uuidV4())));
    });
    _checkDuplicate();
    _matchAll();
    if (lines.isEmpty && attachment != null && !attachment!.toLowerCase().endsWith('.pdf')) _readWithAi(); // a photo kept for later: read it now
  }

  Future<void> _discard(Map<String, dynamic> d) async {
    if (!await confirm(context, 'Discard this draft?', message: 'This action cannot be undone.', ok: 'Discard', danger: true)) return;
    try {
      await db.from('price_compare_import_drafts').delete().eq('id', d['id']);
      safeSet(() => drafts.remove(d));
    } catch (e) {
      toastError(e);
    }
  }

  /// Photos of several separate invoices: each one waits under "Unfinished".
  Future<void> _severalInvoices() async {
    final picked = await ImagePicker().pickMultiImage(maxWidth: 1800, maxHeight: 1800, imageQuality: 82);
    if (picked.isEmpty) return;
    safeSet(() => uploading = true);
    var ok = 0;
    for (final x in picked) {
      try {
        final url = await uploadMemo(PickedFile('invoice.jpg', await x.readAsBytes()));
        await db.from('price_compare_import_drafts').insert({
          'line_count': 0,
          'state': {'v': 1, 'result': {'items': const [], 'columns': const []}, 'companyName': '', 'masterDate': riyadhToday(), 'attachment': url, 'pickedCo': 'auto', 'salePct': '15', 'rows': const []},
        });
        ok++;
      } catch (e, st) {
        logError('pc several invoices', e, st);
      }
    }
    safeSet(() => uploading = false);
    await _loadDrafts();
    toast('$ok ${tr('invoice(s) kept under “Unfinished”')}${ok < picked.length ? ' · ${picked.length - ok} ${tr('failed')}' : ''}', error: ok < picked.length);
  }

  // ---------------- checks ----------------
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

  Future<void> _loadAliases() async {
    final id = companyId;
    if (id == aliasesOf) return;
    if (id == null) {
      aliases = const {};
    } else {
      final r = await fetchAllRows(() => db.from('price_compare_name_aliases').select('invoice_name,product_id,item_code').eq('company_id', id).order('id'));
      aliases = {
        for (final x in r) ...{
          '${x['invoice_name']}': '${x['product_id']}',
          if ('${x['item_code'] ?? ''}'.isNotEmpty) codeKey('${x['item_code']}'): '${x['product_id']}',
        },
      };
    }
    aliasesOf = id;
  }

  Future<void> _matchAll() async {
    for (final c in [...cards]) {
      await _match(c, keep: c.l.linked);
    }
  }

  /// Which product is this line? Name memory of the company first, then the same name, else only a suggestion.
  Future<void> _match(_Card c, {bool keep = false}) async {
    final l = c.l, name = l.name;
    if (name.trim().isEmpty) return safeSet(() {
      l.match = l.suggest = null;
      l.recs = const [];
    });
    try {
      final index = await PcSearch.instance.index();
      await _loadAliases();
      if (l.name != name || !cards.contains(c)) return;
      final all = index.products;
      Map<String, dynamic>? byId(String? id) => id == null ? null : all.where((p) => '${p['id']}' == id).firstOrNull;
      final known = byId((l.code == null ? null : aliases[codeKey(l.code!)]) ?? aliases[aliasKey(l.invoiceName)] ?? aliases[aliasKey(name)]);
      final hit = keep ? byId('${l.match?['id']}') : known ?? byId(productsByKey(all)[pcMatchKey(name)]);
      if (hit != null) return await _link(c, hit, byHand: keep || known != null);
      final like = bestLookalike(name, all, index.rules);
      safeSet(() {
        l.match = null;
        l.linked = false;
        l.recs = const [];
        l.suggest = like?.product;
        l.suggestScore = like?.score ?? 0;
        if (!c.ticked) l.include = true;
      });
    } catch (e, st) {
      logError('pc import match', e, st);
    }
  }

  Future<void> _link(_Card c, Map<String, dynamic> p, {bool byHand = true}) async {
    final l = c.l, name = l.name;
    try {
      final r = rows(await db.from('price_compare_records').select('id,supplier_name,purchase_price,price_unit,record_date,created_at').eq('product_id', p['id']).order('record_date', ascending: false).limit(500))..sort(newestFirst);
      if (l.name != name) return;
      safeSet(() {
        l.match = p;
        l.linked = byHand;
        l.suggest = null;
        l.recs = [for (final x in r) (s: '${x['supplier_name'] ?? ''}', p: toNum(x['purchase_price']).toDouble(), u: unitOf(x['price_unit']))];
        l.img ??= '${p['image_url'] ?? ''}'.isEmpty ? null : '${p['image_url']}';
        if (l.barcode.isEmpty && '${p['barcode'] ?? ''}'.isNotEmpty) c.barcode.text = l.barcode = '${p['barcode']}';
        _tick(c);
      });
      _touch();
    } catch (e) {
      toastError(e);
    }
  }

  /// Same price as last time, or a price that jumped more than 30 %: not ticked until the person ticks it.
  void _tick(_Card c) {
    if (c.ticked) return;
    final t = c.l.tone(_mine);
    c.l.include = t != LineTone.same && t != LineTone.odd;
  }

  Future<void> _checkBarcode(_Card c) async {
    final code = c.l.barcode.trim();
    if (code.isEmpty) return safeSet(() => c.barcodeOwner = null);
    try {
      final hit = (await PcSearch.instance.index()).products.where((p) => '${p['barcode'] ?? ''}' == code && p['id'] != c.l.match?['id']).firstOrNull;
      if (c.l.barcode.trim() == code) safeSet(() => c.barcodeOwner = hit);
    } catch (e, st) {
      logError('pc import barcode', e, st);
    }
  }

  // ---------------- invoice picture ----------------
  Future<void> _attach(Future<PickedFile?> Function() pick) async {
    try {
      final f = await pick();
      if (f == null) return;
      safeSet(() => uploading = true);
      final u = await uploadMemo(f);
      safeSet(() {
        attachment = u;
        file = f;
        if (photoType(f.bytes) != null) pages = [f.bytes];
      });
      _touch();
      safeSet(() => uploading = false);
      if (pages.isNotEmpty && lines.isEmpty) await _readWithAi();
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
    this.pages = pages;
    if (pages.length == 1) return PickedFile('invoice.jpg', pages.first);
    final doc = pw.Document();
    for (final p in pages) {
      final img = pw.MemoryImage(p);
      doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: pw.EdgeInsets.zero, build: (_) => pw.Center(child: pw.Image(img, fit: pw.BoxFit.contain))));
    }
    return PickedFile('invoice.pdf', await doc.save());
  }

  Future<List<Uint8List>> _photos() async {
    if (pages.isNotEmpty) return pages;
    final url = await resolveMemo(attachment);
    if (url == null) return const [];
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw Exception('The invoice picture could not be loaded.');
    return pages = [r.bodyBytes];
  }

  /// AI reads the invoice page by page and fills company, number, date, total and every line. Nothing is saved.
  Future<void> _readWithAi() async {
    if (reading || saving) return;
    if (lines.isNotEmpty && !await confirm(context, 'Read the invoice again?', message: 'The lines below are replaced.', ok: 'Read again')) return;
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() => reading = true);
    try {
      final photos = [for (final p in await _photos()) aiPhoto(p)];
      if (photos.isEmpty) return;
      await CompanyDirectory.instance.load();
      var id = companyId;
      final read = <Map<String, dynamic>>[];
      for (final image in photos) {
        final r = await callAi('ai_scan_items', {'image': image, if (id != null) 'companyId': id});
        id ??= r['company_key']?.toString();
        read.add(r);
      }
      if (!mounted) return;
      T? first<T>(Iterable<Map<String, dynamic>> l, String k) => l.map((r) => r[k]).whereType<T>().firstOrNull;
      final no = first<String>(read, 'invoice_no'), day = first<String>(read, 'invoice_date'), sum = first<num>(read.reversed, 'total_after_tax');
      final found = [for (final r in read) for (final it in (r['items'] as List? ?? const []).whereType<Map>()) ImportLine.fromAi(it, uuidV4())];
      final co = CompanyDirectory.instance.list.where((c) => c.id == id).firstOrNull;
      final old = [...cards];
      setState(() {
        _resumed++;
        if (company.trim().isEmpty) company = co?.name ?? first<String>(read, 'company_text') ?? '';
        if (no != null) invoiceNo.text = no;
        if (day != null) invoiceDate = day;
        if (sum != null) total.text = sum.toStringAsFixed(2);
        final added = found.fold<double>(0, (s, l) => s + l.amount * (l.qty ?? 1));
        totalsMatch = sum == null || sum <= 0 ? null : (added - sum).abs() / sum <= .05;
        _webResult = {...read.first, 'items': const [], 'totals_match': totalsMatch};
        view = 'all';
        cards
          ..clear()
          ..addAll([for (final l in found) _Card(l)]);
        if (cards.isEmpty) cards.add(_Card(ImportLine(uuidV4())));
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in old) {
          c.dispose();
        }
      });
      toast('${tr('AI read the invoice. Check every price before saving.')} (${found.length})');
      _checkDuplicate();
      _touch();
      await _matchAll();
    } catch (e, st) {
      logError('pc import ai', e, st);
      toastError(e);
    } finally {
      safeSet(() => reading = false);
    }
  }

  List<_Card> get _noPhoto => [for (final c in cards) if (c.l.match == null && c.l.include && c.l.name.trim().isNotEmpty && '${c.l.img ?? ''}'.isEmpty) c];

  /// Pictures from the web for the new products of this invoice, one after the other.
  Future<void> _findPhotos() async {
    setState(() => finding = true);
    var ok = 0;
    for (final c in _noPhoto) {
      if (!mounted || saving) break;
      safeSet(() => c.photo = true);
      try {
        final name = c.l.name.trim(), url = await autoFindImage(name);
        if (url != null && c.l.name.trim() == name && '${c.l.img ?? ''}'.isEmpty) {
          c.l.img = url;
          ok++;
        }
      } catch (e, st) {
        logError('pc import find photo', e, st);
      }
      safeSet(() => c.photo = false);
    }
    safeSet(() => finding = false);
    if (mounted) _touch();
    toast('$ok ${tr('pictures found')}');
  }

  Future<void> _findPhoto(_Card c) async {
    if (c.l.name.trim().isEmpty) return toast('Type the product name first', error: true);
    final url = await pickWebImage(context, c.l.name.trim());
    if (url == null || !mounted) return;
    c.l.img = url;
    _touch();
  }

  Future<void> _productPhoto(_Card c) async {
    try {
      final f = await pickAttachmentFrom('camera');
      if (f == null) return;
      safeSet(() => c.photo = true);
      final url = await cleanProductPhoto(await uploadProductFile(f));
      safeSet(() => c.l.img = url);
      _touch();
    } catch (e) {
      toastError(e);
    }
    safeSet(() => c.photo = false);
  }

  // ---------------- save ----------------
  Future<Map<String, dynamic>> _saveLine(ImportLine l, String co, Map<String, String> made) async {
    final sale = double.tryParse(l.sale.trim()), old = l.match, inv = invoiceNo.text.trim();
    final now = <String, dynamic>{
      if (sale != null) ...{'sale_price': sale, 'sale_price_unit': l.unit},
      if (l.pack != null && (old == null || pcsOf(old) == null)) 'pcs_per_ctn': l.pack,
      if ('${l.img ?? ''}'.isNotEmpty && l.img != old?['image_url']) 'image_url': l.img,
      if (l.barcode.trim().isNotEmpty && l.barcode.trim() != '${old?['barcode'] ?? ''}') 'barcode': l.barcode.trim(),
    };
    final id = old?['id']?.toString() ?? made[pcMatchKey(l.name)];
    final r = await db.rpc('pc_save_product', params: {
      '_request': l.requestId, '_id': id, '_product': id == null ? {'sale_price_unit': l.unit, ...now, 'name': l.name.trim()} : now,
      '_changes': [
        {'record_date': invoiceDate, 'supplier_name': co, 'purchase_price': l.amount, 'price_unit': l.unit, 'image_url': attachment, 'invoice_no': inv.isEmpty ? null : inv},
      ],
    });
    final p = Map<String, dynamic>.from((r is List ? r.first : r) as Map);
    made[pcMatchKey(l.name)] = '${p['id']}';
    return p;
  }

  /// Remember "this invoice name (and item code) = this product" for the company.
  Future<void> _remember(ImportLine l, Map product) async {
    final co = companyId, printed = aliasKey(l.invoiceName.isEmpty ? l.name : l.invoiceName);
    if (co == null || printed.isEmpty || (l.code == null && pcMatchKey(printed) == pcMatchKey('${product['name']}'))) return;
    final code = l.code == null ? null : codeKey(l.code!).substring(6);
    try {
      if (code != null && code.isNotEmpty) await db.from('price_compare_name_aliases').delete().eq('company_id', co).eq('item_code', code).neq('invoice_name', printed);
      await db.from('price_compare_name_aliases').upsert({'company_id': co, 'invoice_name': printed, 'product_id': product['id'], 'item_code': (code ?? '').isEmpty ? null : code}, onConflict: 'company_id,invoice_name');
    } catch (e, st) {
      logError('pc name memory', e, st);
    }
  }

  Future<void> _toPurchaseTax() async {
    var f = file;
    final url = f == null ? await resolveMemo(attachment) : null;
    if (url != null) {
      try {
        final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
        if (r.statusCode == 200) f = PickedFile(attachment!.toLowerCase().contains('.pdf') ? 'invoice.pdf' : 'invoice.jpg', r.bodyBytes);
      } catch (e, st) {
        logError('pc tax attachment', e, st);
      }
    }
    if (!mounted) return;
    await ptEntryFromInvoice(context, companyId: companyId, invoiceNo: invoiceNo.text.trim(), invoiceDate: invoiceDate, total: total.text.trim(), file: f);
  }

  Future<void> _save({bool tax = false}) async {
    if (saving) return;
    final co = company.trim(), inv = invoiceNo.text.trim(), typed = lines;
    if (co.isEmpty) return toast('Company name is required', error: true);
    if (typed.isEmpty) return toast('Add at least one line with a name and price', error: true);
    final todo = typed.where((l) => l.include).toList();
    if (todo.isEmpty && !tax) return toast('Nothing to save — tick the lines you want to import.', error: true);
    for (final l in todo) {
      final s = l.sale.trim();
      if (pcMatchKey(l.name).isEmpty || l.amount <= 0) return toast('${tr('Every line needs a product name and a price')}${l.name.trim().isEmpty ? '' : ': ${l.name.trim()}'}', error: true);
      if (s.isNotEmpty && double.tryParse(s) == null) return toast('${tr('Invalid sale price')}: ${l.name.trim()}', error: true);
    }
    if (todo.isNotEmpty && duplicateWarning != null && !await confirm(context, 'Save this invoice again?', message: duplicateWarning)) return;
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() => saving = true);
    final done = <ImportLine>[], made = <String, String>{}, rose = <({String name, double old, double now, num? sale})>[];
    // Lines that are linked but not ticked still teach the name memory.
    for (final l in typed.where((l) => !l.include && l.linked && l.match != null)) {
      await _remember(l, l.match!);
    }
    for (final l in todo) {
      try {
        final ref = l.reference(_mine), p = await _saveLine(l, co, made);
        done.add(l);
        if (ref > 0 && l.amount > ref + .004) rose.add((name: '${p['name']}', old: ref, now: l.amount, sale: p['sale_price'] == null ? null : convPrice(toNum(p['sale_price']), unitOf(p['sale_price_unit']), l.pcs, l.unit)));
        await _remember(l, p);
      } catch (e, st) {
        if (!handleEntryRuleError(e)) logError('pc import line', e, st);
      }
    }
    if (done.isNotEmpty) {
      savedSome = true;
      PcSearch.instance.reset();
      aliasesOf = null;
      final fixed = done.where((l) => (l.aiPrice.isNotEmpty && ((double.tryParse(l.aiPrice) ?? 0) - l.amount).abs() > .004) || (!l.linked && l.aiName.isNotEmpty && pcMatchKey(l.aiName) != pcMatchKey(l.name))).length;
      try {
        await db.from('price_compare_imports').insert({
          'company_id': companyId, 'company_name': co, 'invoice_no': inv.isEmpty ? null : inv, 'invoice_date': invoiceDate, 'total': double.tryParse(total.text.trim()),
          'lines_saved': done.length, 'lines_skipped': typed.length - todo.length, 'lines_total': typed.length - (todo.length - done.length), 'lines_corrected': fixed,
          'attachment_url': attachment, 'created_by': AppSession.instance.user!.id,
        });
      } catch (e, st) {
        logError('pc import log', e, st); // the prices are saved; only the history line is missing
      }
      final learned = [for (final l in done) for (final x in l.corrections()) {...x, 'company_id': companyId}];
      if (companyId != null && learned.isNotEmpty) {
        try {
          await db.from('price_compare_import_corrections').insert(learned);
        } catch (e, st) {
          logError('pc import corrections', e, st);
        }
      }
    }
    if (!mounted) return;
    if (done.length < todo.length) {
      final gone = cards.where((c) => done.contains(c.l) || !c.l.include || c.l.isEmpty).toList();
      setState(() {
        cards.removeWhere(gone.contains);
        saving = false;
      });
      for (final c in gone) {
        c.dispose();
      }
      _touch();
      return toast('${done.length} ${tr('saved')}, ${todo.length - done.length} ${tr('not saved. Check the lines left and save again.')}', error: true);
    }
    await _dropDraft();
    if (!mounted) return;
    if (done.isNotEmpty) toast('${tr('Saved')}: ${done.length}');
    if (rose.isNotEmpty) await _showRose(rose);
    if (tax && mounted) await _toPurchaseTax();
    if (mounted) Navigator.pop(context, savedSome);
  }

  Future<void> _showRose(List<({String name, double old, double now, num? sale})> list) => showSheet<void>(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text(tr('These got more expensive — check their sale price'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final x in list)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(x.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${tr('Sale')} ${x.sale?.toStringAsFixed(2) ?? '—'}', style: TextStyle(color: x.sale != null && x.sale! <= x.now ? AppColors.danger : AppColors.muted, fontWeight: FontWeight.w600)),
              trailing: Text('${x.old.toStringAsFixed(2)} → ${x.now.toStringAsFixed(2)}', style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700)),
            ),
          const SizedBox(height: 8),
          FilledButton(key: const Key('pci-rose-ok'), onPressed: () => Navigator.pop(c), child: Text(tr('Done'))),
        ]),
      );

  // ---------------- screen ----------------
  Widget _note(String text, Color c) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: c)),
      );

  Widget _status(ImportLine l) {
    final last = l.lastFrom(_mine), ref = l.reference(_mine), u = '/${tr(l.unit)}';
    final unknown = l.match != null && last == 0 && l.pcs == null && l.recs.any((r) => _mine(r.s) && r.u != l.unit);
    return switch (l.tone(_mine)) {
      LineTone.fresh => _note(tr('New product'), _blue),
      LineTone.same => _note(tr('Already added, same price — skip'), AppColors.muted),
      LineTone.odd => _note('⚠ ${tr('Check price! Was')} ${ref.toStringAsFixed(2)}$u — ${tr('tick to save')}', AppColors.danger),
      LineTone.update => _note(
          unknown
              ? tr('Last price was in another unit — set Packing to compare')
              : last > 0 && l.amount > 0
                  ? '${l.amount > last ? '↑' : '↓'} ${tr('was')} ${last.toStringAsFixed(2)}$u'
                  : tr(last > 0 ? 'Existing product' : 'Exists — first price from this company'),
          _amber),
    };
  }

  static final _number = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
  Widget _field(String key, String label, TextEditingController c, void Function(String) set, {bool number = true, Widget? suffix}) => Labeled(tr(label), child: TextField(
        key: Key(key),
        controller: c,
        enabled: !saving,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        inputFormatters: number ? _number : null,
        decoration: InputDecoration(isDense: true, suffixIcon: suffix),
        onChanged: (v) {
          set(v);
          _touch();
        },
      ));

  Widget _line(int i, _Card c) {
    final l = c.l, dup = l.barcode.isNotEmpty && cards.any((x) => x != c && x.l.barcode.trim() == l.barcode.trim());
    final other = l.cheaper(_mine, _coKey), v = l.amount > 0 ? convPrice(l.amount, l.unit, l.pcs, l.unit == 'ctn' ? 'pc' : 'ctn') : null;
    final own = l.match == null ? null : pcsOf(l.match!);
    return Opacity(
      // Keyed on the outside: rows that appear above must not take the text boxes (and what is being typed) away.
      key: ObjectKey(c),
      opacity: l.include ? 1 : .65,
      child: Panel(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(
              key: Key('pci-tick-$i'),
              value: l.include,
              onChanged: saving
                  ? null
                  : (x) {
                      c.ticked = true;
                      l.include = x ?? true;
                      _touch();
                    },
            ),
            Expanded(
              child: Labeled('${tr('Product')} ${i + 1}', child: TextField(
                key: Key('pci-name-$i'),
                controller: c.name,
                enabled: !saving,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(isDense: true),
                onChanged: (t) {
                  l.name = t;
                  if (l.aiName.isEmpty) l.invoiceName = t;
                  l.match = l.suggest = null;
                  l.linked = false;
                  c.wait?.cancel();
                  c.wait = Timer(const Duration(milliseconds: 500), () {
                    if (l.pack == null) {
                      final n = packFromName(t);
                      if (n != null) c.pack.text = '${l.pack = n}';
                    }
                    _match(c);
                  });
                  _touch();
                },
              )),
            ),
            IconButton(
              tooltip: tr('Remove'),
              icon: const Icon(Lucide.x, size: 19),
              onPressed: saving
                  ? null
                  : () {
                      cards.remove(c);
                      if (cards.isEmpty) cards.add(_Card(ImportLine(uuidV4())));
                      WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
                      _touch();
                    },
            ),
          ]),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Column(children: [
              c.photo ? const SizedBox(width: 56, height: 56, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))) : pcThumb(l.img, 56),
              Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: tr('Photo'), visualDensity: VisualDensity.compact, icon: const Icon(Lucide.camera, size: 17), onPressed: saving || c.photo ? null : () => _productPhoto(c)),
                IconButton(key: Key('pci-find-$i'), tooltip: tr('Find image'), visualDensity: VisualDensity.compact, icon: Icon(Lucide.sparkles, size: 17, color: AppColors.primary), onPressed: saving || c.photo ? null : () => _findPhoto(c)),
              ]),
            ]),
            const SizedBox(width: 8),
            Expanded(
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: _field('pci-price-$i', 'Buy', c.price, (t) {
                      l.price = t;
                      _tick(c);
                    }),
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: _field('pci-sale-$i', 'Sale', c.sale, (t) => l.sale = t)),
                  const SizedBox(width: 6),
                  Expanded(child: _field('pci-pack-$i', 'Packing', c.pack, (t) => l.pack = (int.tryParse(t) ?? 0) > 0 ? int.parse(t) : null)),
                ]),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    key: Key('pci-unit-$i'),
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: [ButtonSegment(value: 'ctn', label: Text(tr('Carton'))), ButtonSegment(value: 'pc', label: Text(tr('Piece')))],
                    selected: {l.unit},
                    onSelectionChanged: saving
                        ? null
                        : (x) {
                            l.unit = x.first;
                            _tick(c);
                            _touch();
                          },
                  ),
                ),
              ]),
            ),
          ]),
          if (v != null) Text('= ${v.toStringAsFixed(2)} ${tr(l.unit == 'ctn' ? 'per piece' : 'per carton')}', style: TextStyle(fontSize: 11, color: AppColors.primary)),
          if (own != null && l.pack != null && l.pack != own) Text('⚠ ${tr('Product says')} $own ${tr('pcs/ctn')}, ${tr('invoice says')} ${l.pack}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _amber)),
          _field('pci-barcode-$i', 'Barcode', c.barcode, (t) {
            l.barcode = t.trim();
            _checkBarcode(c);
          },
              number: false,
              suffix: IconButton(
                tooltip: tr('Scan Barcode'),
                icon: const Icon(Lucide.scanLine, size: 20),
                onPressed: saving
                    ? null
                    : () async {
                        final code = await scanBarcode(context);
                        if (code == null || !mounted) return;
                        c.barcode.text = l.barcode = code;
                        _checkBarcode(c);
                        _touch();
                      },
              )),
          if (c.barcodeOwner != null)
            Row(children: [
              Expanded(child: _note('⚠ ${tr('This barcode is already on')} “${c.barcodeOwner!['name']}”', _amber)),
              TextButton(
                onPressed: () {
                  final p = c.barcodeOwner!;
                  c.barcodeOwner = null;
                  _link(c, p);
                },
                child: Text(tr('Link')),
              ),
            ]),
          if (dup) _note('⚠ ${tr('Same barcode is on another line of this invoice.')}', _amber),
          if (l.name.trim().isNotEmpty)
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: _status(l)),
              TextButton(
                key: Key('pci-link-$i'),
                onPressed: saving
                    ? null
                    : () async {
                        final p = await pickPcProduct(context);
                        if (p != null) await _link(c, p);
                      },
                child: Text(tr(l.match == null ? 'Link existing' : 'Change')),
              ),
            ]),
          if (l.match != null && l.linked) Text('→ ${l.match!['name']}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
          if (l.suggest != null)
            Row(children: [
              Expanded(child: _note('💡 ${tr('Looks like')}: ${l.suggest!['name']} (${(l.suggestScore * 100).round()}%)', _blue)),
              TextButton(key: Key('pci-suggest-$i'), onPressed: () => _link(c, l.suggest!), child: Text(tr('Link'))),
              IconButton(tooltip: tr('Not this product'), visualDensity: VisualDensity.compact, icon: const Icon(Lucide.x, size: 16), onPressed: () => setState(() => l.suggest = null)),
            ]),
          if (l.note != null) _note('⚠ ${tr('Price')} ${l.note}', _amber),
          if (other != null) _note('💡 ${tr('Cheaper at')} ${CompanyDirectory.instance.label(other.s)}: ${other.p.toStringAsFixed(2)}', _green),
        ]),
      ),
    );
  }

  Widget _kpi(String label, int n) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(14)),
          child: Column(children: [Text('$n', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)), Text(tr(label), style: TextStyle(fontSize: 10.5, color: AppColors.muted))]),
        ),
      );

  Widget _unfinished() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FieldLabel('Unfinished'),
        for (final (i, d) in drafts.indexed)
          Panel(
            borderColor: _amber.withValues(alpha: .4),
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${or(d['company_name'], '—')}${'${d['invoice_no'] ?? ''}'.isEmpty ? '' : ' · ${d['invoice_no']}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${d['line_count']} ${tr('lines')} · ${fmtDateTime(d['updated_at'])}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                ]),
              ),
              IconButton(tooltip: tr('Discard'), icon: const Icon(Lucide.trash2, size: 19), onPressed: () => _discard(d)),
              TextButton(key: Key('pci-continue-$i'), onPressed: () => _resume(d), child: Text(tr('Continue'))),
            ]),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final typed = lines, tones = [for (final l in typed) l.tone(_mine)];
    final ready = typed.where((l) => l.include).length;
    final fresh = draftId == null && typed.isEmpty && attachment == null;
    bool shown(_Card c) => switch (view) {
          'save' => c.l.include,
          'skip' => !c.l.include,
          'warn' => c.l.tone(_mine) == LineTone.odd || c.l.note != null,
          _ => true,
        };
    return PopScope(
      canPop: false,
      // Some lines may already be saved: tell the list to reload. What is typed waits under "Unfinished".
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || saving) return;
        _draftWait?.cancel();
        _saveDraft();
        Navigator.pop(context, savedSome);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Import from Invoice')),
          actions: [
            IconButton(
              key: const Key('pci-history'),
              tooltip: tr('Import history'),
              icon: const Icon(Lucide.history),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PriceCompareImportHistory())),
            ),
          ],
        ),
        bottomNavigationBar: FooterBar([
          if (AppSession.instance.access!.has('purchase_tax.entry.create')) OutlinedButton(key: const Key('pci-save-tax'), onPressed: saving || uploading || reading ? null : () => _save(tax: true), child: Text(tr('Save + Tax'))),
          FilledButton(key: const Key('pci-save'), onPressed: saving || uploading || reading ? null : _save, child: Text(saving ? tr('Saving…') : '${tr('Save')}${ready > 0 ? ' ($ready)' : ''}')),
        ]),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          FieldLabel('Company Name *'),
          CompanyField(
            key: ValueKey('co-$_resumed'),
            fieldKey: const Key('pci-company'),
            value: company,
            extra: companies,
            onChanged: (v) {
              company = v;
              _checkDuplicate();
              _touch();
              _matchAll();
            },
            onAddNew: () async {
              if (await supplierForm(context, needsReason: false)) await CompanyDirectory.instance.load(force: true);
            },
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Labeled(tr('Invoice No'), child: TextField(
                key: const Key('pci-invoice-no'),
                controller: invoiceNo,
                maxLength: 60,
                decoration: InputDecoration(counterText: ''),
                onChanged: (_) {
                  _checkDuplicate();
                  _touch();
                },
              )),
            ),
            const SizedBox(width: 10),
            Expanded(child: _field('pci-total', 'Total after tax', total, (_) {})),
          ]),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('pci-date'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            icon: const Icon(Lucide.calendar, size: 16),
            label: Text('${tr('Invoice date · applies to all')}: ${fmtDate(invoiceDate)}'),
            onPressed: () async {
              final d = await pickDate(context, DateTime.tryParse(invoiceDate) ?? riyadhNow());
              if (d == null) return;
              invoiceDate = ymd(d);
              _touch();
            },
          ),
          Padding(padding: const EdgeInsets.only(bottom: 10), child: duplicateWarning == null ? null : _note('⛔ $duplicateWarning', AppColors.danger)),
          if (attachment == null)
            Row(children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const Key('pci-scan'),
                  onPressed: uploading || saving ? null : () => _attach(_scan),
                  icon: const Icon(Lucide.scanText, size: 18),
                  label: Text(tr(uploading ? 'Uploading…' : 'Scan invoice')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('pci-attach'),
                  onPressed: uploading || saving ? null : () => _attach(() => pickAttachment(context)),
                  icon: const Icon(Lucide.paperclip, size: 18),
                  label: Text(tr('Attach')),
                ),
              ),
            ])
          else
            Row(children: [
              Icon(Lucide.receipt, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('Invoice attached'), style: const TextStyle(fontWeight: FontWeight.w600))),
              TextButton(onPressed: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(attachment!))), child: Text(tr('View'))),
              IconButton(
                tooltip: tr('Remove'),
                icon: const Icon(Lucide.x),
                onPressed: saving
                    ? null
                    : () {
                        attachment = file = null;
                        pages = [];
                        _touch();
                      },
              ),
            ]),
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (attachment != null && !attachment!.toLowerCase().endsWith('.pdf') || pages.isNotEmpty)
              FilledButton.icon(
                key: const Key('pci-ai'),
                onPressed: reading || uploading || saving ? null : _readWithAi,
                icon: reading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Lucide.sparkles, size: 18),
                label: Text(tr(reading ? 'AI is reading the invoice…' : typed.isEmpty ? 'Read with AI' : 'Read again with AI')),
              ),
            if (totalsMatch == false) _note('⚠ ${tr("Lines don't add up to the total — check prices.")}', _amber),
            if (_noPhoto.length > 1 || finding)
              TextButton.icon(
                key: const Key('pci-find-all'),
                onPressed: finding || saving || reading ? null : _findPhotos,
                icon: const Icon(Lucide.images, size: 18),
                label: Text(finding ? tr('Finding pictures…') : '${tr('Find pictures for new products')} (${_noPhoto.length})'),
              ),
            if (fresh) ...[
              TextButton.icon(key: const Key('pci-several'), onPressed: uploading ? null : _severalInvoices, icon: const Icon(Lucide.images, size: 18), label: Text(tr('Photos of several invoices'))),
              if (drafts.isNotEmpty) _unfinished(),
            ],
            const SizedBox(height: 10),
            if (typed.isNotEmpty) ...[
              Row(children: [
                _kpi('lines', typed.length),
                _kpi('new', tones.where((t) => t == LineTone.fresh).length),
                _kpi('changed', tones.where((t) => t == LineTone.update || t == LineTone.odd).length),
                _kpi('same', tones.where((t) => t == LineTone.same).length),
              ]),
              const SizedBox(height: 6),
              Wrap(spacing: 6, children: [
                for (final (k, t) in [('all', tr('All')), ('save', '${tr('To save')} $ready'), ('skip', tr('Skipped')), ('warn', '⚠ ${tones.where((t) => t == LineTone.odd).length}')])
                  ChoicePill(key: Key('pci-view-$k'), label: Text(t), selected: view == k, onSelected: (_) => setState(() => view = k)),
              ]),
            ],
          ]),
          for (final (i, c) in cards.indexed)
            if (shown(c)) _line(i, c),
          TextButton.icon(
            key: const Key('pci-add-line'),
            onPressed: saving
                ? null
                : () => setState(() {
                      view = 'all';
                      cards.add(_Card(ImportLine(uuidV4())));
                    }),
            icon: const Icon(Lucide.plus),
            label: Text(tr('Add Line')),
          ),
        ]),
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
      appBar: SheetBar(title: Text(tr('Import history'))),
      body: AsyncBody<List<dynamic>>(
        load: () async => (await db.from('price_compare_imports').select().order('created_at', ascending: false).limit(20)) as List,
        builder: (context, list, reload) {
          if (list.isEmpty) return EmptyState(tr('No imports yet'), icon: Lucide.receipt);
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = list[i] as Map, memo = '${r['attachment_url'] ?? ''}';
              return ListTile(
                title: Text('${r['company_name'] ?? '—'} · ${tr('Invoice No')} ${r['invoice_no'] ?? '—'}'),
                subtitle: Text('${r['invoice_date'] ?? ''} · ${tr('Saved')}: ${r['lines_saved'] ?? 0} / ${r['lines_total'] ?? 0}${memo.isEmpty ? '' : ' · ${tr('View')}'}'),
                trailing: Text(r['total'] == null ? '—' : toNum(r['total']).toStringAsFixed(2)),
                onTap: memo.isEmpty ? null : () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(memo))),
              );
            },
          );
        },
      ),
    );
  }
}
