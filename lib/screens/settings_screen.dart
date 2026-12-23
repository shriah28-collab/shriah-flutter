// Settings hub (port of src/routes/_app/settings.tsx essentials) + Recycle Bin (components/recycle-bin.tsx).
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'activity_screen.dart';
import 'pages.dart';
import 'payroll_screen.dart';
import 'rules_screen.dart';
import 'settings_sections.dart';
import 'shop_management_screen.dart';
import '../core/log.dart';

const softDeletableTables = {
  'transactions': 'Transaction', 'shop_entries': 'Shop entry', 'warehouse_ledger': 'Warehouse entry', 'warehouse_items': 'Stock item',
  'categories': 'Category', 'sub_categories': 'Sub-category', 'parties': 'Party', 'cashiers': 'Cashier', 'shops': 'Shop', 'employees': 'Employee',
  'employee_entries': 'Employee entry', 'shop_sales': 'POS sale', 'shop_purchases': 'POS purchase', 'shop_orders': 'Website order', 'shop_products': 'Product',
  'pos_customers': 'Customer', 'company_transactions': 'Company transaction', 'vault_documents': 'Vault document', 'vault_transactions': 'Vault transaction',
  'ahsan_account_entries': 'Ahsan Account entry',
};

typedef _Item = (IconData, String, String, WidgetBuilder, bool);

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    final full = a.isAdmin || a.hasPage('settings');
    final groups = <(String, List<_Item>)>[
      ('Application', [
        if (full) (Lucide.slidersHorizontal, 'General Settings', 'Display name, landing page, regional format.', (_) => const GeneralSettingsScreen(), false),
        (Lucide.palette, 'Appearance & Display', 'Language and text size for your login.', (_) => const AppearanceSettingsScreen(), false),
      ]),
      ('Notifications', [
        (Lucide.bell, 'Notification Center', 'Order alerts and notification switches.', (_) => const NotificationSettingsScreen(), false),
      ]),
      if (full)
        ('Data Management', [
          (Lucide.databaseBackup, 'Backup', 'Make or download a backup (opens the web app).',
              (_) => const WebSectionScreen(section: 'backup', title: 'Backup', text: 'Backups are made on the server. Open the web app to back up, download or restore.'), false),
          (Lucide.trash2, 'Recycle Bin', 'Restore items that were deleted by mistake.', (_) => const RecycleBinScreen(), false),
          if (a.isAdmin)
            (Lucide.trash2, 'Delete All Data', 'Danger zone (opens the web app).',
                (_) => const WebSectionScreen(section: 'delete', title: 'Delete All Data', text: 'Deleting all data is done only in the web app, with extra checks.'), true),
        ]),
      if (full)
        ('Security & Monitoring', [
          (Lucide.history, 'Business Activity Log', 'See who added, changed or deleted business entries.', (_) => const ActivityScreen(), false),
        ]),
      ('Connectivity', [
        (Lucide.wifiOff, 'Offline Mode', 'Save entries without internet and send them later.', (_) => const OfflineSettingsScreen(), false),
        if (full) ...[
          (Lucide.fileSpreadsheet, 'Google Sheets Integration', 'Sync to Google Sheets (opens the web app).',
              (_) => const WebSectionScreen(section: 'google-sheets', title: 'Google Sheets Integration', text: 'Google Sheets sync is set up on the server. Open the web app to connect or check it.'), false),
          (Lucide.scanSearch, 'Find Image & Hosting', 'Product image search and hosting (opens the web app).',
              (_) => const WebSectionScreen(section: 'find-image', title: 'Find Image & Hosting', text: 'Image search and hosting keys are managed on the server. Open the web app to change them.'), false),
        ],
      ]),
      if (full)
        ('Workspace & Account', [
          (Lucide.store, 'Shop Management', 'Create, edit, activate and archive shops.', (_) => const ShopManagementScreen(), false),
          (Lucide.shieldCheck, 'Rules & Permission', 'Roles, permissions and entry rules.', (_) => const RulesScreen(), false),
          if (a.isAdmin) (Lucide.banknote, 'Payroll', 'Monthly salary, shop-wise, with pay slips.', (_) => const PayrollScreen(), false),
        ]),
    ];
    final needle = q.trim().toLowerCase();
    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
      TextField(
        decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 19), hintText: tr('Search settings')),
        onChanged: (v) => setState(() => q = v),
      ),
      for (final (g, items) in groups)
        ...() {
          final shown = items.where((i) => needle.isEmpty || '${tr(i.$2)} ${tr(i.$3)}'.toLowerCase().contains(needle)).toList();
          if (shown.isEmpty) return <Widget>[];
          return <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 16, 6, 6),
              child: Text(tr(g), style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
            ),
            Panel(
              padding: EdgeInsets.zero,
              margin: EdgeInsets.zero,
              child: Column(children: [
                for (var k = 0; k < shown.length; k++) ...[
                  if (k > 0) Divider(height: 1, color: AppColors.border),
                  InkWell(
                    onTap: () => openPage(context, shown[k].$2, shown[k].$4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      child: Row(children: [
                        Expanded(child: Text(tr(shown[k].$2), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: shown[k].$5 ? AppColors.danger : AppColors.foreground))),
                        Icon(Lucide.chevronRight, size: 18, color: AppColors.muted),
                      ]),
                    ),
                  ),
                ],
              ]),
            ),
          ];
        }(),
      const SizedBox(height: 18),
      OutlinedButton.icon(
        key: const Key('settings-signout'),
        style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
        onPressed: () => AppSession.instance.signOut(),
        icon: const Icon(Lucide.logOut),
        label: Text(tr('Sign out')),
      ),
    ]);
  }
}

class RecycleBinScreen extends StatefulWidget {
  const RecycleBinScreen({super.key});
  @override
  State<RecycleBinScreen> createState() => _RecycleBinScreenState();
}

class _RecycleBinScreenState extends State<RecycleBinScreen> {
  String table = 'all';

  String _title(String t, Map r) {
    for (final k in ['name', 'title', 'customer_name', 'supplier_name', 'description', 'category', 'invoice_number']) {
      if (r[k] != null && '${r[k]}'.isNotEmpty) return k == 'invoice_number' ? '#${r[k]}' : '${r[k]}';
    }
    return '${r['id']}'.substring(0, 8);
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Only admin can open the Recycle Bin.');
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async {
        final out = <Map<String, dynamic>>[];
        await Future.wait([
          for (final t in softDeletableTables.keys)
            () async {
              try {
                final r = rows(await db.from(t == 'shop_products' ? 'shop_products_safe' : t).select().eq('is_deleted', true).order('deleted_at', ascending: false).limit(500));
                for (final x in r) {
                  out.add({...x, '__table': t});
                }
              } catch (e, st) {
                logError('settings_screen:155', e, st);
              }
            }(),
        ]);
        out.sort((a, b) => '${b['deleted_at']}'.compareTo('${a['deleted_at']}'));
        return out;
      },
      builder: (context, all, reload) {
        final counts = <String, int>{};
        for (final r in all) {
          counts['${r['__table']}'] = (counts['${r['__table']}'] ?? 0) + 1;
        }
        final list = all.where((r) => table == 'all' || r['__table'] == table).toList();
        return FutureBuilder<Map<String, String>>(
          future: profileNames(),
          builder: (c, names) => Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoicePill(label: Text('${tr('All')} (${all.length})'), selected: table == 'all', onSelected: (_) => setState(() => table = 'all'))),
                for (final e in counts.entries)
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoicePill(label: Text('${tr(softDeletableTables[e.key]!)} (${e.value})'), selected: table == e.key, onSelected: (_) => setState(() => table = e.key))),
              ]),
            ),
            Expanded(
              child: list.isEmpty
                  ? EmptyState('Recycle Bin is empty.')
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final r = list[i];
                        final t = '${r['__table']}';
                        final amount = r['amount'] ?? r['total'];
                        return Panel(
                          margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(_title(t, r), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                const SizedBox(height: 3),
                                Text('${tr(softDeletableTables[t]!)}${amount != null ? ' · ${sar(amount)}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                Text('${fmtDateTime(r['deleted_at'])} · ${names.data?['${r['deleted_by']}'] ?? '—'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted)),
                              ]),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(minimumSize: const Size(40, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                              icon: const Icon(Lucide.archiveRestore, size: 15),
                              label: Text(tr('Restore')),
                              onPressed: () async {
                                try {
                                  await restoreRecord(t, '${r['id']}');
                                  toast('Record restored');
                                  reload();
                                } catch (e) {
                                  showActionError(e);
                                }
                              },
                            ),
                          ]),
                        );
                      },
                    ),
            ),
          ]),
        );
      },
    );
  }
}
