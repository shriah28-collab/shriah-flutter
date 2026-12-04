// Settings hub (port of src/routes/_app/settings.tsx essentials) + Recycle Bin (components/recycle-bin.tsx).
import 'package:flutter/material.dart';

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

const softDeletableTables = {
  'transactions': 'Transaction', 'shop_entries': 'Shop entry', 'warehouse_ledger': 'Warehouse entry', 'warehouse_items': 'Stock item',
  'categories': 'Category', 'sub_categories': 'Sub-category', 'parties': 'Party', 'cashiers': 'Cashier', 'shops': 'Shop', 'employees': 'Employee',
  'employee_entries': 'Employee entry', 'shop_sales': 'POS sale', 'shop_purchases': 'POS purchase', 'shop_orders': 'Website order', 'shop_products': 'Product',
  'pos_customers': 'Customer', 'company_transactions': 'Company transaction', 'vault_documents': 'Vault document', 'vault_transactions': 'Vault transaction',
};

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    final full = a.isAdmin || a.hasPage('settings');
    final p = AppSession.instance.profile;
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person)),
          title: Text('${p?['full_name'] ?? p?['username'] ?? ''}'),
          subtitle: Text('${p?['username'] ?? ''} · ${a.roles.join(', ')}'),
        ),
      ),
      _group('APPLICATION'),
      if (full) _tile(context, Icons.tune, 'General Settings', 'Display name, landing page, regional format.', (_) => const GeneralSettingsScreen()),
      _tile(context, Icons.palette_outlined, 'Appearance & Display', 'Language and text size for your login.', (_) => const AppearanceSettingsScreen()),
      _group('NOTIFICATIONS'),
      _tile(context, Icons.notifications_outlined, 'Notification Center', 'Order alerts and notification switches.', (_) => const NotificationSettingsScreen()),
      if (full) ...[
        _group('DATA MANAGEMENT'),
        _tile(context, Icons.backup_outlined, 'Backup', 'Make or download a backup (opens the web app).',
            (_) => const WebSectionScreen(section: 'backup', title: 'Backup', text: 'Backups are made on the server. Open the web app to back up, download or restore.')),
        _tile(context, Icons.delete_sweep_outlined, 'Recycle Bin', 'Restore items that were deleted by mistake.', (_) => const RecycleBinScreen()),
        if (a.isAdmin)
          _tile(context, Icons.delete_forever_outlined, 'Delete All Data', 'Danger zone (opens the web app).',
              (_) => const WebSectionScreen(section: 'delete', title: 'Delete All Data', text: 'Deleting all data is done only in the web app, with extra checks.')),
        _group('SECURITY & MONITORING'),
        _tile(context, Icons.history, 'Business Activity Log', 'See who added, changed or deleted business entries.', (_) => const ActivityScreen()),
      ],
      _group('CONNECTIVITY'),
      _tile(context, Icons.wifi_off_outlined, 'Offline Mode', 'Connection status for this phone.', (_) => const OfflineSettingsScreen()),
      if (full) ...[
        _tile(context, Icons.table_chart_outlined, 'Google Sheets Integration', 'Sync to Google Sheets (opens the web app).',
            (_) => const WebSectionScreen(section: 'google-sheets', title: 'Google Sheets Integration', text: 'Google Sheets sync is set up on the server. Open the web app to connect or check it.')),
        _tile(context, Icons.image_search_outlined, 'Find Image & Hosting', 'Product image search and hosting (opens the web app).',
            (_) => const WebSectionScreen(section: 'find-image', title: 'Find Image & Hosting', text: 'Image search and hosting keys are managed on the server. Open the web app to change them.')),
        _group('WORKSPACE & ACCOUNT'),
        _tile(context, Icons.store_mall_directory_outlined, 'Shop Management', 'Create, edit, activate and archive shops.', (_) => const ShopManagementScreen()),
        _tile(context, Icons.admin_panel_settings_outlined, 'Rules & Permission', 'Roles, permissions and entry rules.', (_) => const RulesScreen()),
        if (a.isAdmin) _tile(context, Icons.payments_outlined, 'Payroll', 'Monthly salary, shop-wise, with pay slips.', (_) => const PayrollScreen()),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
        key: const Key('settings-signout'),
        style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
        onPressed: () => AppSession.instance.signOut(),
        icon: const Icon(Icons.logout),
        label: Text(tr('Sign out')),
      ),
    ]);
  }

  Widget _group(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
        child: Text(tr(t), style: const TextStyle(fontSize: 11, letterSpacing: 1, color: AppColors.muted, fontWeight: FontWeight.w600)),
      );

  Widget _tile(BuildContext context, IconData i, String t, String sub, WidgetBuilder b) => Card(
        child: ListTile(
          leading: Icon(i, color: AppColors.primary),
          title: Text(tr(t)),
          subtitle: Text(tr(sub)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(context, t, b),
        ),
      );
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
              } catch (_) {}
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
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text('${tr('All')} (${all.length})'), selected: table == 'all', onSelected: (_) => setState(() => table = 'all'))),
                for (final e in counts.entries)
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text('${tr(softDeletableTables[e.key]!)} (${e.value})'), selected: table == e.key, onSelected: (_) => setState(() => table = e.key))),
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
                        return ListTile(
                          title: Text(_title(t, r), maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${tr(softDeletableTables[t]!)} · ${fmtDateTime(r['deleted_at'])} · ${names.data?['${r['deleted_by']}'] ?? '—'}${amount != null ? ' · ${sar(amount)}' : ''}'),
                          trailing: TextButton.icon(
                            icon: const Icon(Icons.restore, size: 18),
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
