part of 'purchase_tax_screen.dart';

class _CompanyDocsState extends State<_CompanyDocs> {
  static const bucket = 'pt-company-documents';
  List<Map<String, dynamic>>? docs;
  String docType = 'vat_certificate';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool failed = false;

  Future<void> _load() async {
    try {
      final r = rows(await db.from('pt_company_documents').select().eq('company_id', widget.companyId).order('created_at', ascending: false));
      safeSet(() {
        docs = r;
        failed = false;
      });
    } catch (e, st) {
      logError('company documents', e, st);
      safeSet(() => failed = true);
    }
  }

  Future<void> _upload({Map<String, dynamic>? replace}) async {
    final f = await pickAttachment(context);
    if (f == null) return;
    if (f.bytes.length > 10 * 1024 * 1024) return toast('File is larger than 10 MB.', error: true);
    safeSet(() => busy = true);
    try {
      final path =
          '${widget.companyId}/${replace?['doc_type'] ?? docType}/${DateTime.now().microsecondsSinceEpoch}-${f.name.replaceAll(RegExp(r'[^\w.()-]'), '_')}';
      await db.storage.from(bucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
      final meta = {'file_path': path, 'file_name': f.name, 'file_size': f.bytes.length, 'mime_type': f.contentType};
      if (replace != null) {
        await mustChange(db.from('pt_company_documents').update(meta).eq('id', replace['id']));
        try {
          await db.storage.from(bucket).remove(['${replace['file_path']}']);
        } catch (e, st) {
          logError('purchase_tax_screen:1546', e, st);
        }
        toast('Document replaced');
      } else {
        await db.from('pt_company_documents').insert({'company_id': widget.companyId, 'doc_type': docType, ...meta});
        toast('Document uploaded');
      }
      await _load();
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _open(Map d) async {
    try {
      final u = await db.storage.from(bucket).createSignedUrl('${d['file_path']}', 600);
      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
    } catch (e) {
      toast('Could not open the document.', error: true);
    }
  }

  Future<void> _remove(Map d) async {
    if (!await confirm(context, 'Remove document?',
        message: '"${d['file_name']}" will be permanently removed from this company.', ok: 'Remove', danger: true)) {
      return;
    }
    try {
      await mustChange(db.from('pt_company_documents').delete().eq('id', d['id']));
      try {
        await db.storage.from(bucket).remove(['${d['file_path']}']);
      } catch (e, st) {
        logError('purchase_tax_screen:1574', e, st);
      }
      toast('Document removed');
      await _load();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (failed) return MissingParts(const ['Documents'], _load);
    if (docs == null) return const SizedBox(height: 40, child: Loading());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.canEdit)
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              isExpanded: true,
              initialValue: docType,
              items: [for (final e in _ptDocTypes.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value), overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => docType = v ?? docType),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(onPressed: busy ? null : _upload, icon: const Icon(Lucide.upload, size: 16), label: Text(tr('Upload'))),
        ]),
      if (docs!.isEmpty)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(tr('No documents attached yet.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
      for (final d in docs!)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon('${d['mime_type'] ?? ''}'.startsWith('image/') ? Lucide.image : Lucide.fileText),
          title: Text('${d['file_name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${tr(_ptDocTypes[d['doc_type']] ?? '')} · ${fmtDate(d['created_at'])}'),
          onTap: () => _open(d),
          trailing: widget.canEdit
              ? Wrap(children: [
                  IconButton(
                      tooltip: tr('Replace'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Lucide.upload, size: 18),
                      onPressed: busy ? null : () => _upload(replace: d)),
                  IconButton(
                      tooltip: tr('Delete'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Lucide.trash2, size: 18, color: AppColors.danger),
                      onPressed: () => _remove(d)),
                ])
              : null,
        ),
    ]);
  }
}
