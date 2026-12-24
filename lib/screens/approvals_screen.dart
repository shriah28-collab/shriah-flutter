// Port of src/routes/_app/approvals.tsx (Review).
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

const _action = {'create': 'add', 'edit': 'edit', 'delete': 'delete', 'reopen': 'reopen'};
const _field = {
  'name': 'Name',
  'code': 'Short name',
  'phone': 'Phone',
  'vat_number': 'VAT number',
  'cr_number': 'CR number',
  'legal_name': 'Legal name',
  'arabic_name': 'Arabic name',
  'supplier_type': 'Type',
  'vat_status': 'VAT status',
  'mobile_number': 'Mobile',
  'whatsapp_number': 'WhatsApp',
  'full_address': 'Address',
  'is_active': 'Status',
  'verification_status': 'Verification',
  'verification_notes': 'Verification notes',
  'contact_person': 'Contact person',
};
const _derived = {
  'net_halalas',
  'vat_halalas',
  'paid_halalas',
  'original_due_halalas',
  'outstanding_due_halalas',
  'payment_status',
  'entered_halalas',
  'status',
  'verified_by',
  'verified_at'
};
String _label(String k) => _field[k] ?? (k.replaceAll('_', ' ').isEmpty ? k : k.replaceAll('_', ' ')[0].toUpperCase() + k.replaceAll('_', ' ').substring(1));
String _show(String k, dynamic v) {
  if (k.endsWith('_halalas') && v != null) return 'SAR ${(toNum(v) / 100).toStringAsFixed(2)}';
  if (k == 'is_active') return v == true ? 'Active' : 'Inactive';
  if (v == null || v == '') return 'empty';
  return '$v';
}

class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});
  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  bool pending = true;
  String? busy;
  final _k = GlobalKey<AsyncBodyState>();

  Future<List<Map<String, dynamic>>> _load() async {
    final r = await Future.wait<dynamic>([
      pending
          ? db.from('review_requests').select().eq('status', 'pending').order('created_at', ascending: false)
          : db.from('review_requests').select().neq('status', 'pending').order('decided_at', ascending: false).limit(30),
      pending
          ? db.from('entry_approvals').select().eq('status', 'pending').order('created_at', ascending: false)
          : db.from('entry_approvals').select().neq('status', 'pending').order('decided_at', ascending: false).limit(30),
      profileNames(),
    ]);
    final names = r[2] as Map<String, String>;
    final reviews = rows(r[0]), approvals = rows(r[1]);
    final refs = reviews.where((x) => x['kind'] == 'supplier').map((x) => x['ref_id']).toList();
    final sup = <String, Map<String, dynamic>>{};
    if (refs.isNotEmpty) {
      for (final c in rows(await db.from('purchaser_companies').select('id,name,vat_number,phone,mobile_number,city,supplier_type').inFilter('id', refs))) {
        sup['${c['id']}'] = c;
      }
    }
    List ids(String t) => approvals.where((x) => x['entry_id'] != null && x['entry_type'] == t).map((x) => x['entry_id']).toList();
    final label = <String, String>{};
    Future<List<Map<String, dynamic>>> q(String t, String table, String cols) async =>
        ids(t).isEmpty ? [] : rows(await db.from(table).select(cols).inFilter('id', ids(t)));
    final l = await Future.wait([
      q('price_compare', 'price_compare_products', 'id,name'),
      q('price_compare', 'price_compare_records', 'id,supplier_name,market_name,record_date,price_compare_products(name)'),
      q('purchase_tax', 'pt_entries', 'id,invoice_no,entry_date,gross_halalas'),
      q('company_vault', 'vault_documents', 'id,name'),
      q('purchase_tax_day', 'pt_daily_ledgers', 'id,business_date,shops(name)'),
    ]);
    for (final x in l[0]) {
      label['${x['id']}'] = 'Product ${x['name']}';
    }
    for (final x in l[1]) {
      label['${x['id']}'] = 'Price record ${(x['price_compare_products'] as Map?)?['name'] ?? ''} ${[
        x['supplier_name'],
        x['market_name']
      ].where((e) => e != null && '$e'.isNotEmpty).join(' / ')} ${x['record_date'] ?? ''}'
          .trim();
    }
    for (final x in l[2]) {
      label['${x['id']}'] =
          'Invoice ${x['invoice_no'] ?? '—'} · ${x['entry_date']}${x['gross_halalas'] != null ? ' · SAR ${(toNum(x['gross_halalas']) / 100).toStringAsFixed(2)}' : ''}';
    }
    for (final x in l[3]) {
      label['${x['id']}'] = 'Document ${x['name']}';
    }
    for (final x in l[4]) {
      label['${x['id']}'] = '${(x['shops'] as Map?)?['name'] ?? 'Shop'} · ${x['business_date']}';
    }
    final out = <Map<String, dynamic>>[];
    for (final x in reviews) {
      final c = sup['${x['ref_id']}'];
      out.add({
        'key': 's${x['id']}',
        'source': 'supplier',
        'id': x['id'],
        'title': x['title'],
        'detail': x['detail'] ?? '',
        'who': names['${x['requested_by']}'] ?? '—',
        'at': pending ? x['created_at'] : (x['decided_at'] ?? x['created_at']),
        'status': x['status'],
        'reason': x['reason'],
        'action': x['action'],
        'changes': x['changes'],
        'extra': c == null
            ? <String>[]
            : [if (c['vat_number'] != null) 'VAT ${c['vat_number']}', c['mobile_number'] ?? c['phone'], c['city'], c['supplier_type']]
                .where((e) => e != null && '$e'.isNotEmpty)
                .map((e) => '$e')
                .toList(),
      });
    }
    for (final x in approvals) {
      var st = x['status'];
      if (!pending && st == 'used') st = 'approved';
      out.add({
        'key': 'p${x['id']}',
        'source': 'permission',
        'id': x['id'],
        'title': x['action'] == 'reopen'
            ? 'Request to reopen a closed day · Purchase Tax'
            : 'Permission to ${_action[x['action']] ?? x['action']}${x['entry_type'] != null ? ' · ${'${x['entry_type']}'.replaceAll('_', ' ')}' : ''}',
        'detail': [label['${x['entry_id']}'], x['reason'], x['amount'] != null ? 'Amount ${x['amount']}' : null]
            .where((e) => e != null && '$e'.isNotEmpty)
            .join(' · '),
        'who': names['${x['requested_by']}'] ?? '—',
        'at': pending ? x['created_at'] : (x['decided_at'] ?? x['created_at']),
        'status': st,
        'reason': x['reason'],
        'changes': x['changes'],
        'action': x['action'],
      });
    }
    out.sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    return out;
  }

  Future<void> _decide(Map<String, dynamic> it, bool ok) async {
    setState(() => busy = '${it['key']}');
    try {
      if (it['source'] == 'supplier') {
        await db.rpc('review_decide_supplier', params: {'_req': it['id'], '_approve': ok, '_note': null});
      } else {
        await db.rpc('er_decide_approval', params: {'_id': it['id'], '_approve': ok, '_hours': 24});
      }
      toast(ok ? 'Approved' : 'Rejected');
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = null);
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Only admin can open Review.');
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!UiPrefs.instance.aurora)
            Row(children: [
              Icon(Lucide.clipboardCheck, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(tr('Review'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 18, fontWeight: FontWeight.w800)),
            ]),
          const SizedBox(height: 10),
          SegmentTabs(items: const [
            ['1', 'Waiting'],
            ['0', 'History']
          ], value: pending ? '1' : '0', onChanged: (v) => setState(() => pending = v == '1')),
        ]),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          key: ValueKey(pending),
          load: _load,
          builder: (context, data, reload) {
            if (data.isEmpty) return EmptyState(pending ? 'Nothing is waiting for review.' : 'No history yet.');
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [for (final it in data) _card(it, reload)]),
            );
          },
        ),
      ),
    ]);
  }

  Widget _card(Map<String, dynamic> it, Future<void> Function() reload) {
    final changes = (it['changes'] as Map?)?.entries.where((e) => !_derived.contains(e.key)).toList() ?? [];
    final b = busy == it['key'];
    return Panel(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                child: Icon(it['source'] == 'supplier' ? Lucide.building2 : Lucide.shieldCheck, size: 20, color: AppColors.primary)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${it['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                Text('${it['who']} · ${fmtDateTime(it['at'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                if ('${it['detail']}'.isNotEmpty) Text('${it['detail']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                if (it['reason'] != null)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8)),
                    child: Text('${tr('Reason')}: ${it['reason']}', style: const TextStyle(fontSize: 12)),
                  ),
                for (final c in changes)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12), children: [
                      TextSpan(text: '${tr(_label(c.key))}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(
                          text: _show(c.key, (c.value as Map?)?['old']),
                          style: const TextStyle(color: AppColors.danger, decoration: TextDecoration.lineThrough)),
                      const TextSpan(text: '  →  '),
                      TextSpan(text: _show(c.key, (c.value as Map?)?['new']), style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600)),
                    ])),
                  ),
                if (changes.isEmpty && (it['extra'] as List?)?.isNotEmpty == true)
                  Text((it['extra'] as List).join(' · '), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            if (!pending)
              TonePill(tr(it['status'] == 'approved' ? 'Approved' : 'Rejected'), it['status'] == 'approved' ? AppColors.success : AppColors.danger,
                  filled: true),
          ]),
          if (pending) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                  child: GradientButton(it['action'] == 'reopen' ? 'Approve & reopen' : 'Approve',
                      icon: Lucide.check, height: 44, onPressed: b ? null : () => _decide(it, true))),
              const SizedBox(width: 8),
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: b ? null : () => _decide(it, false),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(40, 44)),
                      icon: const Icon(Lucide.x, size: 16),
                      label: Text(tr(it['action'] == 'edit' || it['action'] == 'delete' ? 'Reject & undo' : 'Reject')))),
            ]),
          ],
        ]),
      ),
    );
  }
}
