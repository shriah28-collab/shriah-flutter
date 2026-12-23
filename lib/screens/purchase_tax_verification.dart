part of 'purchase_tax_screen.dart';

class _FinalVerification extends StatefulWidget {
  final Map v;
  final Map? f;
  final String shopId, date;
  final bool locked;
  final VoidCallback onDone;
  const _FinalVerification({required this.v, required this.f, required this.shopId, required this.date, required this.locked, required this.onDone});
  @override
  State<_FinalVerification> createState() => _FinalVerificationState();
}

class _FinalVerificationState extends State<_FinalVerification> {
  String? path;
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.v, f = widget.f;
    final total = toNum(v['total']), pending = toNum(v['pending']), rejected = toNum(v['rejected']);
    final ready = total > 0 && pending == 0 && rejected == 0;
    final blocker = widget.locked
        ? 'This day is closed and locked.'
        : total == 0
            ? 'No entries for this shop and date.'
            : pending > 0
                ? '${pending.toInt()} entries still pending.'
                : rejected > 0
                    ? '${rejected.toInt()} entries are rejected.'
                    : path == null
                        ? 'Attach the verification image.'
                        : null;
    return SectionCard(
      title: 'Final Verification',
      trailing: Pill('${v['verified']}/${v['total']} ${tr('verified')}', color: AppColors.muted),
      child: FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (f != null) ...[
            Text(v['status'] == 'review_required' ? tr('Review Required — entries changed after Final Verification') : tr('Final Verified'),
                style: TextStyle(fontWeight: FontWeight.w700, color: v['status'] == 'review_required' ? AppColors.danger : AppColors.success)),
            Text('${tr('By')} ${names.data?['${f['final_by']}'] ?? ''} · ${fmtDateTime(f['final_at'])} · ${f['total_entries']} ${tr('entries')} · ${tr('revision')} ${f['revision']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Wrap(spacing: 8, children: [
              if (v['can_view_image'] == true)
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final u = await db.storage.from(ptVerifyBucket).createSignedUrl('${f['image_path']}', 600);
                      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
                    } catch (e) {
                      toastError(e);
                    }
                  },
                  icon: const Icon(Lucide.image),
                  label: Text(tr('View Image')),
                ),
              if (v['can_reopen'] == true)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final r = await promptText(context, 'Reason for reopening this Final Verification?');
                          if (r == null || r.trim().isEmpty) return;
                          try {
                            await db.rpc('pt_reopen_day_verification', params: {'_shop': widget.shopId, '_date': widget.date, '_reason': r.trim()});
                            toast('Final Verification reopened. History is kept.');
                            widget.onDone();
                          } catch (e) {
                            ptError(e);
                          }
                        },
                  icon: const Icon(Lucide.lockOpen),
                  label: Text(tr('Reopen')),
                ),
            ]),
          ] else if (v['can_final'] == true) ...[
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final file = await pickAttachment(context, allowPdf: false);
                      if (file == null) return;
                      setState(() => busy = true);
                      try {
                        final p = '${AppSession.instance.user!.id}/${widget.shopId}/${widget.date}/${DateTime.now().microsecondsSinceEpoch}.${file.ext}';
                        await db.storage.from(ptVerifyBucket).uploadBinary(p, file.bytes, fileOptions: FileOptions(contentType: file.contentType));
                        setState(() => path = p);
                        toast('Image uploaded');
                      } catch (e) {
                        toast('Upload failed: $e', error: true);
                      }
                      if (mounted) setState(() => busy = false);
                    },
              icon: Icon(path == null ? Lucide.camera : Lucide.circleCheck),
              label: Text(tr(path == null ? 'Attach verification image' : 'Image attached')),
            ),
            if (blocker != null) Text(tr(blocker), style: const TextStyle(fontSize: 12, color: AppColors.warning)),
            FilledButton(
              onPressed: busy || !ready || path == null || widget.locked
                  ? null
                  : () async {
                      if (!await confirm(context, 'Complete Final Verification?')) return;
                      setState(() => busy = true);
                      try {
                        await db.rpc('pt_final_verify_day', params: {'_shop': widget.shopId, '_date': widget.date, '_image': path});
                        toast('Daily verification completed successfully.');
                        widget.onDone();
                      } catch (e) {
                        ptError(e);
                      }
                      if (mounted) setState(() => busy = false);
                    },
              child: Text(tr('Final Verify Day')),
            ),
          ] else
            Text(tr('Final Verification is not available for your account.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
    );
  }
}

// ---------------- Entry form ----------------
typedef PtPrefill = ({String? companyId, String invoiceNo, String invoiceDate, String total, PickedFile? file});

/// Price Compare → "Save + Tax": a new purchase filled in from the imported invoice. The person checks and saves it.
Future<bool> ptEntryFromInvoice(BuildContext context, {String? companyId, required String invoiceNo, required String invoiceDate, required String total, PickedFile? file}) async {
  try {
    final r = await Future.wait<dynamic>([db.rpc('pt_list_shops'), myEntryRules()]);
    final shops = rows(r[0]);
    if (!context.mounted) return false;
    if (shops.isEmpty) {
      toast('No Shop Access', error: true);
      return false;
    }
    final shop = shops.length == 1
        ? '${shops.first['id']}'
        : await showDialog<String>(
            context: context,
            builder: (c) => SimpleDialog(title: Text(tr('Which shop?')), children: [for (final s in shops) SimpleDialogOption(onPressed: () => Navigator.pop(c, '${s['id']}'), child: Text('${s['name']}'))]),
          );
    if (shop == null || !context.mounted) return false;
    return await ptEntryForm(
      context,
      shopId: shop,
      date: riyadhToday(),
      rules: (r[1] as EntryRules).module('purchase_tax'),
      prefill: (companyId: companyId, invoiceNo: invoiceNo, invoiceDate: invoiceDate, total: total, file: file),
    );
  } catch (e) {
    toastError(e);
    return false;
  }
}

Future<bool> ptEntryForm(BuildContext context, {required String shopId, required String date, required Map<String, dynamic> rules, Map<String, dynamic>? edit, PtPrefill? prefill}) async {
  final companies = rows(await db.from('purchaser_companies').select().order('name'));
  if (!context.mounted) return false;
  var kind = '${edit?['entry_type'] ?? 'purchase'}';
  final canCashIn = rules['can_cash_in'] != false;
  final p0 = edit == null ? null : paymentsForEntry(edit);
  final known = companies.where((c) => c['id'] == prefill?.companyId && c['is_active'] != false).firstOrNull;
  String? companyId = edit?['company_id']?.toString() ?? known?['id']?.toString();
  final amount = TextEditingController(text: edit == null ? (prefill?.total ?? '') : (toNum(edit['entered_halalas']) / 100).toStringAsFixed(2));
  var mode = '${edit?['amount_mode'] ?? 'inclusive'}', treatment = '${edit?['vat_treatment'] ?? 'standard'}', klass = '${edit?['classification'] ?? 'domestic'}';
  var recoverable = edit?['recoverable'] ?? true;
  var vatNo = '${edit?['supplier_vat_no'] ?? known?['vat_number'] ?? ''}';
  final invoice = TextEditingController(text: '${edit?['invoice_no'] ?? prefill?.invoiceNo ?? ''}');
  var invDate = '${edit?['invoice_date'] ?? (edit == null ? prefill?.invoiceDate ?? riyadhToday() : date)}';
  final notes = TextEditingController(text: '${edit?['notes'] ?? ''}');
  final rate = TextEditingController(text: '${toNum(edit?['vat_rate_bp'] ?? 1500) / 100}'.replaceAll(RegExp(r'\.0$'), ''));
  final cashC = TextEditingController(text: p0 == null ? '' : (p0.cash / 100).toStringAsFixed(2)), bankC = TextEditingController(text: p0 == null ? '' : (p0.bank / 100).toStringAsFixed(2));
  final bankMethod = TextEditingController(text: '${edit?['bank_payment_method'] ?? ''}'), bankAcc = TextEditingController(text: '${edit?['bank_account'] ?? ''}'), bankRef = TextEditingController(text: '${edit?['bank_reference'] ?? ''}');
  var payMode = p0 == null
      ? 'cash'
      : (p0.cash > 0 && p0.bank == 0 && p0.due == 0)
          ? 'cash'
          : (p0.bank > 0 && p0.cash == 0 && p0.due == 0)
              ? 'bank'
              : (p0.cash == 0 && p0.bank == 0)
                  ? 'due'
                  : 'split';
  final atts = <PickedFile>[if (prefill?.file != null) prefill!.file!];
  var saving = false;
  // Same company + same invoice number already saved? Warn while typing (the database also blocks it).
  String? dupDate;
  Timer? dupTimer;
  final r = await pushSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, set) {
      final rateBp = treatment == 'standard' ? ((double.tryParse(rate.text) ?? 0) * 100).round() : 0;
      final calc = computeVat(parseSAR(amount.text) ?? 0, mode, rateBp);
      final cashH = payMode == 'cash' ? calc.gross : payMode == 'split' ? parsePayment(cashC.text) : 0;
      final bankH = payMode == 'bank' ? calc.gross : payMode == 'split' ? parsePayment(bankC.text) : 0;
      final pay = paymentBreakdown(calc.gross, cashH ?? 0, bankH ?? 0);
      final payErr = cashH == null
          ? 'Cash Amount must be zero or a positive amount with up to 2 decimals.'
          : bankH == null
              ? 'Bank Amount must be zero or a positive amount with up to 2 decimals.'
              : !pay.valid
                  ? 'Cash + Bank cannot exceed Purchase After Tax.'
                  : null;
      final purchase = kind == 'purchase';
      Future<void> save() async {
        if (saving) return;
        try {
          if (purchase && companyId == null) throw Exception('Choose a company');
          if (purchase && invoice.text.trim().isEmpty) throw Exception('Tax Invoice Number is required.');
          final amt = parseSAR(amount.text);
          if (amt == null) throw Exception('Enter a valid amount (up to 2 decimals)');
          final entryDay = purchase && invDate.isNotEmpty ? invDate : date;
          if (entryDay.compareTo(riyadhToday()) > 0) throw Exception('Tax Invoice Date cannot be in the future');
          final row = <String, dynamic>{'shop_id': shopId, 'entry_date': entryDay, 'entry_type': kind, 'entered_halalas': amt, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim()};
          if (purchase) {
            if (treatment == 'standard' && (!(rateBp > 0) || rateBp > 10000)) throw Exception('VAT rate must be above 0 and at most 100%');
            if (payErr != null) throw Exception(payErr);
            String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
            row.addAll({
              'vat_rate_bp': rateBp, 'cash_paid_halalas': cashH, 'bank_paid_halalas': bankH,
              'bank_payment_method': (bankH ?? 0) > 0 ? t(bankMethod) : null, 'bank_account': (bankH ?? 0) > 0 ? t(bankAcc) : null, 'bank_reference': (bankH ?? 0) > 0 ? t(bankRef) : null,
              'company_id': companyId, 'amount_mode': mode, 'vat_treatment': treatment, 'classification': klass, 'recoverable': recoverable, 'payment_type': pay.type,
              'supplier_vat_no': vatNo.trim().isEmpty ? null : vatNo.trim(), 'invoice_no': invoice.text.trim(), 'invoice_date': invDate.isEmpty ? null : invDate,
            });
          }
          set(() => saving = true);
          final saved = edit != null
              ? await db.from('pt_entries').update(row).eq('id', edit['id']).select('id').single()
              : await db.from('pt_entries').insert(row).select('id').single();
          for (final f in atts) {
            final path = '${saved['id']}/${DateTime.now().microsecondsSinceEpoch}.${f.ext}';
            await db.storage.from(ptAttBucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
            await db.from('pt_entry_attachments').insert({'entry_id': saved['id'], 'path': path, 'file_name': f.name, 'content_type': f.contentType, 'size_bytes': f.bytes.length});
          }
          final moved = entryDay != date;
          toast(edit != null ? 'Entry updated' : (moved ? 'Saved to $entryDay' : 'Saved'));
          dupTimer?.cancel();
          if (ctx.mounted) Navigator.pop(ctx, true);
        } catch (e) {
          set(() => saving = false);
          if ('$e'.contains('23505')) return toast('This company already has a purchase with this Tax Invoice Number', error: true);
          if (edit != null && handleEntryRuleError(e)) return;
          ptError(e);
        }
      }

      return Scaffold(
        appBar: SheetBar(title: Text(tr(edit != null ? 'Edit Entry' : 'New Entry'))),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          if (edit == null && canCashIn)
            SegmentedButton<String>(
              segments: [ButtonSegment(value: 'purchase', label: Text(tr('Purchase'))), ButtonSegment(value: 'cash_in', label: Text(tr('Cash Received')))],
              selected: {kind},
              onSelectionChanged: (s) => set(() => kind = s.first),
            ),
          if (purchase) ...[
            Labeled(tr('Company'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
              key: const Key('pt-company'),
              initialValue: companyId,
              isExpanded: true,
              decoration: InputDecoration(),
              items: [for (final c in companies.where((c) => c['is_active'] != false || c['id'] == companyId)) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => set(() {
                companyId = v;
                vatNo = '${companies.firstWhere((c) => c['id'] == v)['vat_number'] ?? ''}';
              }),
            )),
            KV('Company VAT Number', vatNo.isEmpty ? (companyId == null ? tr('Select a company') : tr('VAT Number not available')) : vatNo),
            OutlinedButton.icon(
              key: const Key('pt-qr'),
              icon: const Icon(Lucide.scanLine),
              label: Text(tr('QR Reader')),
              onPressed: () async {
                final raw = await scanBarcode(ctx, title: 'QR Reader');
                if (raw == null) return;
                final q = decodeZatcaQr(raw);
                if (q == null) return toast('This is not an invoice QR code', error: true);
                final vatQ = (q[2] ?? '').replaceAll(RegExp(r'\D'), '');
                final co = vatQ.isEmpty ? null : companies.where((c) => '${c['vat_number'] ?? ''}'.replaceAll(RegExp(r'\D'), '') == vatQ).firstOrNull;
                final day = RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(q[3] ?? '')?.group(0);
                final tot = double.tryParse(q[4] ?? '');
                set(() {
                  if (co != null) {
                    companyId = '${co['id']}';
                    vatNo = '${co['vat_number'] ?? ''}';
                  }
                  if (day != null) invDate = day;
                  if (tot != null && tot > 0) {
                    amount.text = tot.toStringAsFixed(2);
                    mode = 'inclusive';
                  }
                });
                toast(co == null ? 'QR read — company not found, pick it' : 'QR read: company, date and amount filled');
              },
            ),
            Labeled(tr('Tax Invoice Number *'), child: TextField(
              key: const Key('pt-invoice'),
              controller: invoice,
              decoration: InputDecoration(errorText: dupDate == null ? null : '${tr('Already entered on')} $dupDate'),
              onChanged: (v) {
                dupTimer?.cancel();
                dupTimer = Timer(const Duration(milliseconds: 400), () async {
                  final q = v.trim();
                  String? found;
                  if (q.length >= 2 && companyId != null) {
                    try {
                      var qy = db.from('pt_entries').select('entry_date').eq('company_id', companyId!).eq('entry_type', 'purchase').eq('is_deleted', false).ilike('invoice_no', q.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}'));
                      if (edit != null) qy = qy.neq('id', edit['id']);
                      final hit = rows(await qy.limit(1));
                      if (hit.isNotEmpty) found = '${hit.first['entry_date']}';
                    } catch (_) {}
                  }
                  if (ctx.mounted) set(() => dupDate = found);
                });
              },
            )),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final x = await pickDate(ctx, DateTime.parse(invDate.isEmpty ? riyadhToday() : invDate));
                    if (x != null) set(() => invDate = ymd(x));
                  },
                  child: Text('${tr('Tax Invoice Date')}: $invDate'),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: mode,
                items: [DropdownMenuItem(value: 'inclusive', child: Text(tr('Inclusive'))), DropdownMenuItem(value: 'exclusive', child: Text(tr('Exclusive')))],
                onChanged: (v) => set(() => mode = v ?? mode),
              ),
            ]),
          ],
          Labeled(tr(purchase ? (mode == 'inclusive' ? 'Purchase After Tax (SAR)' : 'Purchase Before Tax (SAR)') : 'Amount (SAR)'), child: TextField(
            key: const Key('pt-amount'),
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(),
            onChanged: (_) => set(() {}),
          )),
          if (purchase) ...[
            ExpansionTile(
              title: Text(tr('VAT Settings'), style: const TextStyle(fontSize: 14)),
              subtitle: Text('${_treat[treatment]} · ${_class[klass]} · ${treatment == 'standard' ? '${rate.text}%' : '0%'}', style: const TextStyle(fontSize: 12)),
              children: [
                Labeled(tr('VAT Treatment'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, initialValue: treatment, decoration: InputDecoration(), items: [for (final e in _treat.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))], onChanged: (v) => set(() => treatment = v ?? treatment))),
                Labeled(tr('Classification'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, initialValue: klass, decoration: InputDecoration(), items: [for (final e in _class.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))], onChanged: (v) => set(() => klass = v ?? klass))),
                Labeled(tr('VAT Rate (%)'), child: TextField(controller: rate, enabled: treatment == 'standard', keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(), onChanged: (_) => set(() {}))),
              ],
            ),
            FieldLabel('Payment Type'),
            Wrap(spacing: 6, children: [
              for (final m in const ['cash', 'bank', 'due', 'split'])
                ChoicePill(
                  label: Text(tr(m[0].toUpperCase() + m.substring(1))),
                  selected: payMode == m,
                  onSelected: (_) => set(() {
                    payMode = m;
                    if (m == 'split') {
                      cashC.clear();
                      bankC.clear();
                    }
                  }),
                ),
            ]),
            if (payMode == 'split')
              Row(children: [
                Expanded(child: Labeled(tr('Cash Amount (SAR)'), child: TextField(controller: cashC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(), onChanged: (_) => set(() {})))),
                const SizedBox(width: 8),
                Expanded(child: Labeled(tr('Bank Amount (SAR)'), child: TextField(controller: bankC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(), onChanged: (_) => set(() {})))),
              ]),
            Row(children: [
              Expanded(child: KV('Cash Paid', payErr != null ? '—' : fsar(pay.cash))),
              const SizedBox(width: 6),
              Expanded(child: KV('Bank Paid', payErr != null ? '—' : fsar(pay.bank))),
            ]),
            KV('Remaining Due', payErr != null ? '—' : fsar(pay.due), color: payErr != null ? AppColors.danger : null),
            if (payErr != null) Text(tr(payErr), style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            if ((bankH ?? 0) > 0)
              ExpansionTile(title: Text(tr('Bank details (optional)'), style: const TextStyle(fontSize: 13)), children: [
                Labeled(tr('Bank Payment Method'), child: TextField(controller: bankMethod, decoration: InputDecoration())),
                Labeled(tr('Bank Account'), child: TextField(controller: bankAcc, decoration: InputDecoration())),
                Labeled(tr('Transaction Reference'), child: TextField(controller: bankRef, decoration: InputDecoration())),
              ]),
            Card(
              color: AppColors.border.withValues(alpha: .4),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(child: Column(children: [Text(tr('Before Tax'), style: const TextStyle(fontSize: 11)), Text(fsar(calc.net), style: const TextStyle(fontWeight: FontWeight.w700))])),
                  Expanded(child: Column(children: [Text(tr('VAT Amount'), style: const TextStyle(fontSize: 11)), Text(fsar(calc.vat), style: const TextStyle(fontWeight: FontWeight.w700))])),
                  Expanded(child: Column(children: [Text(tr('After Tax'), style: const TextStyle(fontSize: 11)), Text(fsar(calc.gross), style: const TextStyle(fontWeight: FontWeight.w700))])),
                ]),
              ),
            ),
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: recoverable == true, title: Text(tr('Input VAT is recoverable')), onChanged: (v) => set(() => recoverable = v ?? true)),
            Wrap(spacing: 6, children: [
              for (final f in atts) InputChip(label: Text(f.name, overflow: TextOverflow.ellipsis), onDeleted: () => set(() => atts.remove(f))),
              ActionChip(
                avatar: const Icon(Lucide.camera, size: 16),
                label: Text(tr('Invoice photo')),
                onPressed: () async {
                  final f = await pickAttachment(ctx);
                  if (f != null) set(() => atts.add(f));
                },
              ),
            ]),
          ],
          Labeled(tr('Notes'), child: TextField(controller: notes, decoration: InputDecoration())),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('pt-save'),
            onPressed: saving || (purchase && payErr != null) ? null : save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(saving ? tr('Saving…') : tr(edit != null ? 'Save Changes' : (purchase ? 'Save Purchase' : 'Save'))),
          ),
        ]),
      );
    }));
  return r == true;
}

// ---------------- Companies ----------------
String _initials(Map c) {
  final s = '${c['code'] ?? c['name'] ?? '?'}'.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  return s.isEmpty ? '?' : s.substring(0, s.length < 3 ? s.length : 3).toUpperCase();
}

const supplierTypes = {'saudi_company': 'Saudi Company', 'saudi_individual': 'Saudi Individual Establishment', 'foreign_supplier': 'Foreign Company', 'government_entity': 'Government Entity', 'other': 'Other'};
const vatStatuses = {'registered': 'VAT Registered', 'not_registered': 'Not VAT Registered', 'unknown': 'Unknown / Not Provided', 'pending_verification': 'Pending Verification'};
const verificationStatuses = {'not_checked': 'Not Checked', 'format_validated': 'Format Validated', 'verification_pending': 'Verification Pending', 'manually_verified': 'Manually Verified', 'verification_failed': 'Verification Failed'};

class CompaniesTab extends StatefulWidget {
  final Map<String, dynamic> rules;
  const CompaniesTab({super.key, required this.rules});
  @override
  State<CompaniesTab> createState() => _CompaniesTabState();
}
