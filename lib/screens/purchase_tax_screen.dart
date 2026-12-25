// Port of src/routes/_app/purchase-tax.tsx + components/purchase-tax/* (daily entries, verification, companies, tax ledger).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:url_launcher/url_launcher.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/tutorial.dart';
import '../ui/widgets.dart';
import '../ui/share_card.dart';
import '../logic/purchase_tax_math.dart';
import '../core/log.dart';
import '../core/zatca_qr.dart';
import '../ui/scanner.dart';
import 'pages.dart';
import '../core/num_input.dart';
import '../ui/load_state.dart';
import '../data/books.dart';
export '../logic/purchase_tax_math.dart';

part 'purchase_tax_day.dart';
part 'purchase_tax_verification.dart';
part 'purchase_tax_companies.dart';
part 'purchase_tax_company_docs.dart';
part 'purchase_tax_companies_tax_ledger_tab.dart';
part 'purchase_tax_verification_companies_tab.dart';

const _treat = {'standard': 'Standard', 'zero': 'Zero-rated', 'exempt': 'Exempt', 'out_of_scope': 'Out of scope'};
const _class = {'domestic': 'Domestic', 'import': 'Import', 'reverse_charge': 'Reverse charge'};
const ptAttBucket = 'pt-invoice-attachments';
const ptVerifyBucket = 'purchase-tax-verification';

String paymentSummary(Map e) {
  final p = paymentsForEntry(e);
  return 'Cash ${(p.cash / 100).toStringAsFixed(2)} · Bank ${(p.bank / 100).toStringAsFixed(2)} · Due ${(p.outstanding / 100).toStringAsFixed(2)}';
}

void ptError(Object e) {
  if (handleEntryRuleError(e)) return;
  toast('$e'.replaceFirst(RegExp(r'^.*?:\s*(?=[A-Z])'), ''), error: true);
}

class PurchaseTaxScreen extends StatefulWidget {
  const PurchaseTaxScreen({super.key});
  @override
  State<PurchaseTaxScreen> createState() => _PurchaseTaxScreenState();
}

class _PurchaseTaxScreenState extends State<PurchaseTaxScreen> {
  List<Map<String, dynamic>>? shops;
  Map<String, dynamic>? rules;
  String? shopId;
  String date = riyadhToday();
  String tab = 'daily';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final r = await Future.wait<dynamic>([db.rpc('pt_list_shops'), myEntryRules()]);
      safeSet(() {
        shops = rows(r[0]);
        rules = (r[1] as EntryRules).module('purchase_tax');
        shopId = shops!.isNotEmpty ? '${shops!.first['id']}' : null;
      });
    } catch (e) {
      toastError(e);
      safeSet(() => shops = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.has('purchase_tax.view')) return EmptyState('You do not have access to Purchase Tax Management.');
    if (shops == null || rules == null) return const Loading();
    final tabs = [
      ['daily', 'Daily Entries'],
      if (a.has('purchase_tax.verify.view')) ['verification', 'Verification'],
      if (a.isAdmin || rules!['sup_view'] == true) ['companies', 'Companies'],
      if (rules!['can_report'] != false) ['ledger', 'Tax Ledger'],
    ];
    if (!tabs.any((t) => t[0] == tab)) tab = 'daily';
    final shopName = '${shops!.where((s) => s['id'] == shopId).firstOrNull?['name'] ?? ''}';
    final tabIcons = {'daily': Lucide.fileText, 'verification': Lucide.clipboardCheck, 'companies': Lucide.building2, 'ledger': Lucide.receipt};
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Row(children: [
          Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
              child: Icon(Lucide.receipt, size: 16, color: AppColors.primary)),
          const Spacer(),
          const TutorialButton('purchase_tax'),
          const SizedBox(width: 6),
          if (shops!.isNotEmpty && (tab == 'daily' || tab == 'verification'))
            Container(
              height: 34,
              padding: const EdgeInsets.only(left: 12, right: 4),
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.border)),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: shopId,
                  isDense: true,
                  icon: Icon(Lucide.chevronDown, size: 18, color: AppColors.muted),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.foreground, fontFamily: UiPrefs.instance.font),
                  items: [for (final s in shops!) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}'))],
                  // On a narrow phone the closed box shortens a long shop name; the open list shows it whole.
                  selectedItemBuilder: (_) => [
                    for (final s in shops!)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width - 230).clamp(80, 320)),
                        child: Text('${s['name']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => shopId = v),
                ),
              ),
            ),
        ]),
      ),
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(14, 8, 14, 2), children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: InkWell(
                key: Key('pt-tab-${t[0]}'),
                borderRadius: BorderRadius.circular(99),
                onTap: () => setState(() => tab = t[0]),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: tab == t[0] ? primaryGradient() : null,
                    color: tab == t[0] ? null : AppColors.card,
                    borderRadius: BorderRadius.circular(99),
                    border: tab == t[0] ? null : Border.all(color: AppColors.border),
                  ),
                  child: Row(children: [
                    Icon(tabIcons[t[0]], size: 14, color: tab == t[0] ? Colors.white : AppColors.muted),
                    const SizedBox(width: 5),
                    Text(tr(t[1]), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tab == t[0] ? Colors.white : AppColors.foreground)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      if (shops!.isEmpty && tab != 'companies' && tab != 'ledger')
        Expanded(child: EmptyState('No Shop Access'))
      else
        Expanded(
          child: switch (tab) {
            'verification' => _DayView(
                key: ValueKey('v$shopId$date'),
                verify: true,
                shopId: shopId!,
                shopName: shopName,
                date: date,
                rules: rules!,
                onDate: (d) => setState(() => date = d)),
            'companies' => CompaniesTab(rules: rules!),
            'ledger' => TaxLedgerTab(shops: shops!),
            _ => _DayView(
                key: ValueKey('d$shopId$date'),
                verify: false,
                shopId: shopId!,
                shopName: shopName,
                date: date,
                rules: rules!,
                onDate: (d) => setState(() => date = d)),
          },
        ),
    ]);
  }
}

class _DayData {
  final List<Map<String, dynamic>> entries;
  final Map<String, dynamic> bal;
  final List<Map<String, dynamic>> closings;
  final Map<String, dynamic>? day;
  final Map<String, dynamic>? pendingReopen;
  final Map<String, String> names;
  _DayData(this.entries, this.bal, this.closings, this.day, this.pendingReopen, this.names);
  bool get locked => bal['ledger_status'] == 'locked';
}

class _DayView extends StatefulWidget {
  final bool verify;
  final String shopId, shopName, date;
  final Map<String, dynamic> rules;
  final void Function(String) onDate;
  const _DayView(
      {super.key, required this.verify, required this.shopId, required this.shopName, required this.date, required this.rules, required this.onDate});
  @override
  State<_DayView> createState() => _DayViewState();
}
