// Essentials of src/routes/_app/invoice-settings.tsx: seller profile (ZATCA) and invoice footer/bank options.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/i18n.dart';
import '../../ui/widgets.dart';

const _sellerFields = [
  ['legal_name', 'Legal name (EN)'], ['legal_name_ar', 'Legal name (AR)'], ['vat_number', 'VAT number'], ['cr_number', 'CR number'],
  ['building_no', 'Building no.'], ['street', 'Street'], ['district', 'District'], ['city', 'City'], ['postal_code', 'Postal code'],
  ['additional_address', 'Additional address'], ['phone', 'Phone'], ['email', 'Email'], ['website', 'Website'],
];
const _textFields = [
  ['footer_text', 'Footer text'], ['payment_instructions', 'Payment instructions'], ['default_terms', 'Default terms'],
  ['bank_name', 'Bank name'], ['bank_account_name', 'Bank account name'], ['iban', 'IBAN'], ['old_balance_label', 'Old balance label'], ['outstanding_label', 'Outstanding label'],
];
const _flags = [
  ['show_footer', 'Show footer'], ['footer_show_phone', 'Footer: phone'], ['footer_show_email', 'Footer: email'], ['footer_show_website', 'Footer: website'],
  ['footer_show_bank', 'Footer: bank'], ['footer_show_terms', 'Footer: terms'], ['footer_show_instructions', 'Footer: instructions'],
  ['footer_show_signature', 'Footer: signature'], ['footer_show_stamp', 'Footer: stamp'], ['show_old_balance', 'Show old balance'], ['show_total_outstanding', 'Show total outstanding'],
];

class InvoiceSettingsScreen extends StatefulWidget {
  const InvoiceSettingsScreen({super.key});
  @override
  State<InvoiceSettingsScreen> createState() => _InvoiceSettingsScreenState();
}

class _InvoiceSettingsScreenState extends State<InvoiceSettingsScreen> {
  Map<String, dynamic>? st, seller;
  final ctl = <String, TextEditingController>{};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        db.from('invoice_settings').select().eq('id', 1).maybeSingle(),
        db.from('zatca_seller_profile').select().eq('id', 1).maybeSingle(),
      ]);
      setState(() {
        st = Map<String, dynamic>.from((r[0] as Map?) ?? {});
        seller = Map<String, dynamic>.from((r[1] as Map?) ?? {});
        for (final f in _sellerFields) {
          ctl['s.${f[0]}'] = TextEditingController(text: '${seller![f[0]] ?? ''}');
        }
        for (final f in _textFields) {
          ctl['i.${f[0]}'] = TextEditingController(text: '${st![f[0]] ?? ''}');
        }
      });
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _save() async {
    setState(() => busy = true);
    String? v(String k) => ctl[k]!.text.trim().isEmpty ? null : ctl[k]!.text.trim();
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      await db.from('invoice_settings').update({
        for (final f in _textFields) f[0]: v('i.${f[0]}'),
        for (final f in _flags) f[0]: st![f[0]] == true,
        'default_format': st!['default_format'] ?? 'am80',
        'updated_at': now,
      }).eq('id', 1);
      await db.from('zatca_seller_profile').update({for (final f in _sellerFields) f[0]: v('s.${f[0]}'), 'updated_at': now}).eq('id', 1);
      toast('Saved');
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Only admin can change invoice settings.');
    if (st == null) return const Loading();
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
        child: ListTile(
          leading: const Icon(Icons.verified_outlined, color: AppColors.primary),
          title: Text(tr('ZATCA e-invoicing (FATOORA)')),
          subtitle: Text(tr('Device setup, signed invoices and credit / debit notes run on the server — open the web app.')),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => launchUrl(Uri.parse('https://shriah.shop/invoice-settings'), mode: LaunchMode.externalApplication),
        ),
      ),
      SectionCard(
        title: 'Default invoice format',
        child: Wrap(spacing: 6, children: [
          for (final f in const [['am80', '80mm receipt'], ['a4', 'A4']])
            ChoiceChip(label: Text(tr(f[1])), selected: (st!['default_format'] ?? 'am80') == f[0], onSelected: (_) => setState(() => st!['default_format'] = f[0])),
        ]),
      ),
      SectionCard(title: 'Seller (ZATCA)', child: Column(children: [for (final f in _sellerFields) TextField(controller: ctl['s.${f[0]}'], decoration: InputDecoration(labelText: tr(f[1])))])),
      SectionCard(title: 'Footer & bank', child: Column(children: [for (final f in _textFields) TextField(controller: ctl['i.${f[0]}'], maxLines: f[0].contains('terms') || f[0].contains('instructions') ? 3 : 1, decoration: InputDecoration(labelText: tr(f[1])))])),
      SectionCard(title: 'Show on invoice', child: Column(children: [for (final f in _flags) SwitchListTile(dense: true, title: Text(tr(f[1])), value: st![f[0]] == true, onChanged: (v) => setState(() => st![f[0]] = v))])),
      FilledButton(onPressed: busy ? null : _save, child: Text(tr('Save'))),
    ]);
  }
}
