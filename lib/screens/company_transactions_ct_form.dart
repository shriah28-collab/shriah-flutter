part of 'company_transactions_screen.dart';

class _CtForm extends StatefulWidget {
  final Map<String, dynamic>? editing;
  const _CtForm(this.editing);
  @override
  State<_CtForm> createState() => _CtFormState();
}

class _CtFormState extends State<_CtForm> {
  late String date = widget.editing?['txn_date']?.toString() ?? WorkingDate.instance.date;
  late String type = widget.editing?['txn_type']?.toString() ?? 'expense';
  late String category = widget.editing?['category']?.toString() ?? 'Other';
  late final amount = TextEditingController(text: widget.editing == null ? '' : '${widget.editing!['amount']}');
  late final notes = TextEditingController(text: '${widget.editing?['notes'] ?? ''}');
  late String? url = widget.editing?['attachment_url']?.toString();
  PickedFile? file;
  bool saving = false;

  Future<void> _save() async {
    final amt = parseNum(amount.text) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    if (category.trim().isEmpty) return toast('Pick a category', error: true);
    setState(() => saving = true);
    try {
      if (file != null) url = await uploadAttachment(file!, 'company');
      final payload = {
        'txn_date': date,
        'txn_type': type,
        'category': category,
        'amount': amt,
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'attachment_url': (url ?? '').isEmpty ? null : url
      };
      if (widget.editing != null) {
        await Books.companyTransactions.change(widget.editing!['id'], payload);
        toast('Updated');
      } else {
        await Books.companyTransactions.add({...payload, 'created_by': AppSession.instance.user!.id});
        toast('Saved');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  void dispose() {
    for (final c in [amount, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = type == 'income' ? incomeCategories : expenseCategories;
    if (!cats.contains(category)) category = 'Other';
    return Scaffold(
      appBar: SheetBar(title: Text(tr(widget.editing != null ? 'Edit Company Transaction' : 'Add Company Transaction'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Labeled('Date', child: DateField(label: '', value: date, onChanged: (v) => setState(() => date = v)))),
          const SizedBox(width: 10),
          Expanded(
            child: Labeled('Type',
                child: SelectBox(
                    value: type,
                    options: const [('income', 'Income'), ('expense', 'Expense')],
                    onChanged: (v) => setState(() {
                          type = v;
                          category = 'Other';
                        }))),
          ),
        ]),
        Labeled('Category', child: SelectBox(value: category, options: [for (final c in cats) (c, c)], onChanged: (v) => setState(() => category = v))),
        const SizedBox(height: 14),
        SarField('Amount (SAR)', amount, fieldKey: const Key('ct-amount')),
        Labeled('Notes', child: TextField(controller: notes, minLines: 2, maxLines: 4)),
        Labeled('Attachment',
            child: PickFileRow(
                file: file, hasOld: (url ?? '').isNotEmpty, onPick: (f) => setState(() => file = f), onRemoveOld: () => setState(() => url = null))),
      ]),
      bottomNavigationBar: FormFooter(FilledButton(key: const Key('ct-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save')))),
    );
  }
}
