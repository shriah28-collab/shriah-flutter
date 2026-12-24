// Port of src/components/settings/{general,appearance,notification,offline}-settings.tsx.
// Backup / Delete All Data / Google Sheets / Find Image run as server functions on shriah.shop, so they open there.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/lucide.dart';
import '../core/i18n.dart';
import '../core/offline.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/offline_bar.dart';
import '../ui/topbar.dart';
import '../ui/widgets.dart';
import '../core/log.dart';
import '../core/image_store.dart';
import '../core/calc.dart';

const landingPages = [
  ['summary', 'Home / Summary'],
  ['shop', 'Shop'],
  ['reports', 'Reports'],
  ['daily-closing', 'Daily Closing'],
  ['ai-insights', 'ShRiAh AI (Ask AI)'],
  ['employees', 'Employees'],
  ['company-transactions', 'Company Transactions'],
  ['settings', 'Settings'],
  ['store-admin', 'WholeSale'],
  ['sales-return', 'Sales Returns'],
  ['my-expenses', 'My Wallet (Employee)'],
  ['employee-expenses', 'Employee Wallet (Admin)'],
  ['price-compare', 'Price Compare'],
  ['company-vault', 'Company Vault'],
  ['purchase-tax', 'Purchase Tax Management'],
  ['daily-report', 'Daily Report'],
  ['invoice-settings', 'Manage Invoice Settings'],
];

const _generalDefault = {
  'displayName': 'ShRiAh',
  'language': 'en',
  'timezone': 'Asia/Riyadh',
  'dateFormat': 'dd/MM/yyyy',
  'timeFormat': '12',
  'numberLocale': 'en-GB',
  'currencyDisplay': 'code',
  'landingPage': 'summary',
};

/// Pull this login's appearance (Classic / New UI, palette, text size) from app_user_preferences.
Future<void> syncUiPrefs() async {
  try {
    final p = await loadUserPrefs();
    final ap = (p['appearance'] as Map?) ?? {};
    await UiPrefs.instance
        .apply(ui: '${ap['ui'] ?? 'classic'}', palette: '${ap['palette'] ?? 'default'}', fontSize: '${ap['fontSize'] ?? UiPrefs.instance.fontSize}');
  } catch (e, st) {
    logError('settings_sections:32', e, st);
  }
}

Future<Map<String, dynamic>> loadUserPrefs() async {
  final r = await db.from('app_user_preferences').select('preferences').eq('user_id', AppSession.instance.user!.id).maybeSingle();
  return ((r?['preferences'] as Map?) ?? {}).cast<String, dynamic>();
}

Future<void> saveUserPrefs(Map<String, dynamic> prefs) async {
  await db.from('app_user_preferences').upsert({'user_id': AppSession.instance.user!.id, 'preferences': prefs}, onConflict: 'user_id');
}

Widget _select(String label, String value, List<List<String>> opts, ValueChanged<String>? on) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Labeled(tr(label),
          child: DropdownButtonFormField<String>(
            icon: const Icon(Lucide.chevronDown, size: 16),
            key: ValueKey('$label/$value'),
            isExpanded: true,
            initialValue: opts.any((o) => o[0] == value) ? value : opts.first[0],
            decoration: InputDecoration(),
            items: [for (final o in opts) DropdownMenuItem(value: o[0], child: Text(tr(o[1]), overflow: TextOverflow.ellipsis))],
            onChanged: on == null ? null : (v) => on(v ?? opts.first[0]),
          )),
    );

class GeneralSettingsScreen extends StatefulWidget {
  const GeneralSettingsScreen({super.key});
  @override
  State<GeneralSettingsScreen> createState() => _GeneralSettingsScreenState();
}

class _GeneralSettingsScreenState extends State<GeneralSettingsScreen> {
  Map<String, dynamic> saved = {}, draft = {};
  bool loading = true, busy = false;
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await db.from('app_settings').select('presentation_preferences').eq('id', 1).maybeSingle();
      saved = {..._generalDefault, ...((r?['presentation_preferences'] as Map?) ?? {}).cast<String, dynamic>()};
    } catch (e) {
      saved = {..._generalDefault};
      toastError(e);
    }
    draft = {...saved};
    _name.text = '${draft['displayName']}';
    safeSet(() => loading = false);
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return toast('Application display name is required', error: true);
    setState(() => busy = true);
    try {
      draft['displayName'] = _name.text.trim();
      try {
        await db.rpc('ensure_app_settings');
      } catch (e, st) {
        logError('settings_sections:93', e, st);
      }
      await mustChange(db.from('app_settings').update({'presentation_preferences': draft}).eq('id', 1));
      saved = {...draft};
      AppSession.instance.general = {...draft};
      toast('General settings saved');
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Loading();
    final admin = AppSession.instance.access!.isAdmin;
    void ch(String k, String v) => setState(() => draft[k] = v);
    return Scaffold(
      bottomNavigationBar: admin
          ? FooterBar([
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => setState(() {
                          draft = {..._generalDefault};
                          _name.text = '${draft['displayName']}';
                        }),
                icon: const Icon(Lucide.rotateCcw, size: 16),
                label: FitText(tr('Reset to default')),
              ),
              FilledButton.icon(onPressed: busy ? null : _save, icon: const Icon(Lucide.save, size: 16), label: FitText(tr(busy ? 'Saving…' : 'Save changes'))),
            ])
          : null,
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (!admin)
          Panel(child: Padding(padding: EdgeInsets.zero, child: Text(tr('Global defaults are read-only. Administrator access is required to save changes.')))),
        SectionCard(
          title: 'Workspace',
          child: Column(children: [
            Labeled(tr('Application display name'), child: TextField(controller: _name, enabled: admin, maxLength: 60, decoration: InputDecoration())),
            _select('Default landing page after login', '${draft['landingPage']}', landingPages, admin ? (v) => ch('landingPage', v) : null),
          ]),
        ),
        const SizedBox(height: 8),
        SectionCard(
          title: 'Regional format',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('How dates, times, numbers and money are shown across the app.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            _select(
                'Default language',
                '${draft['language']}',
                const [
                  ['en', 'English'],
                  ['bn', 'বাংলা'],
                  ['ar', 'العربية']
                ],
                admin ? (v) => ch('language', v) : null),
            _select(
                'Display timezone',
                '${draft['timezone']}',
                [
                  for (final z in ['Asia/Riyadh', 'Asia/Dhaka', 'UTC', 'Europe/London', 'America/New_York']) [z, z]
                ],
                admin ? (v) => ch('timezone', v) : null),
            _select(
                'Number formatting',
                '${draft['numberLocale']}',
                [
                  for (final z in ['en-GB', 'en-US', 'ar-SA', 'bn-BD']) [z, z]
                ],
                admin ? (v) => ch('numberLocale', v) : null),
            _select(
                'Currency display (SAR)',
                '${draft['currencyDisplay']}',
                const [
                  ['code', 'Currency code'],
                  ['symbol', 'Currency symbol']
                ],
                admin ? (v) => ch('currencyDisplay', v) : null),
          ]),
        ),
        const SizedBox(height: 8),
        Panel(
          color: AppColors.soft.withValues(alpha: .5),
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('PREVIEW'), style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(draft['dateFormat'] == 'yyyy-MM-dd' ? '2026-11-01, 07:16 pm' : '01/11/2026, 07:16 pm', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(draft['currencyDisplay'] == 'symbol' ? '﷼ 12,345.67' : 'SAR 12,345.67'),
              const SizedBox(height: 4),
              Text(tr('Business dates, invoice values and stored currency remain unchanged. Individual permitted landing pages take precedence.'),
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class AppearanceSettingsScreen extends StatefulWidget {
  const AppearanceSettingsScreen({super.key});
  @override
  State<AppearanceSettingsScreen> createState() => _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState extends State<AppearanceSettingsScreen> {
  Map<String, dynamic>? prefs;

  @override
  void initState() {
    super.initState();
    loadUserPrefs().then((p) => safeSet(() => prefs = p)).catchError((e) {
      safeSet(() => prefs = {});
    });
  }

  Future<void> _setLang(String? v) async {
    try {
      final next = {...?prefs, 'language': v};
      await saveUserPrefs(next);
      await I18n.instance.setLang(v ?? '${AppSession.instance.general['language'] ?? 'en'}');
      safeSet(() => prefs = next);
      toast('Language saved');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _setAppearance(String k, String v) async {
    await UiPrefs.instance.apply(ui: k == 'ui' ? v : null, palette: k == 'palette' ? v : null);
    try {
      final ap = {...((prefs?['appearance'] as Map?) ?? {}).cast<String, dynamic>(), k: v};
      final next = {...?prefs, 'appearance': ap};
      await saveUserPrefs(next);
      safeSet(() => prefs = next);
      toast('Display preferences saved');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _setFont(String v) async {
    await UiPrefs.instance.setFont(v);
    try {
      final ap = {...((prefs?['appearance'] as Map?) ?? {}).cast<String, dynamic>(), 'fontSize': v};
      final next = {...?prefs, 'appearance': ap};
      await saveUserPrefs(next);
      safeSet(() => prefs = next);
      toast('Display preferences saved');
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (prefs == null) return const Loading();
    final lang = prefs!['language'];
    return ListView(padding: const EdgeInsets.all(12), children: [
      SectionCard(
        title: 'Language',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in const [
              [null, 'Default'],
              ['en', 'English'],
              ['bn', 'বাংলা'],
              ['ar', 'العربية']
            ])
              ChoicePill(label: Text(tr('${o[1]}')), selected: lang == o[0], onSelected: (_) => _setLang(o[0])),
          ]),
          const SizedBox(height: 4),
          Text(tr('Only for your login. Default follows the company language.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      const SizedBox(height: 8),
      SectionCard(
        title: 'Interface style',
        child: ListenableBuilder(
          listenable: UiPrefs.instance,
          builder: (_, __) => Row(children: [
            for (final o in const [
              ['classic', 'Classic', 'Current look'],
              ['new', 'New UI', 'Aurora · modern']
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: ChoicePill(
                    label: Column(children: [Text(tr(o[1])), Text(tr(o[2]), style: const TextStyle(fontSize: 12))]),
                    selected: UiPrefs.instance.ui == o[0],
                    onSelected: (_) => _setAppearance('ui', o[0]),
                  ),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      SectionCard(
        title: 'Colour palette',
        child: ListenableBuilder(
          listenable: UiPrefs.instance,
          builder: (_, __) => Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in const [
              ['default', 'Default'],
              ['plum', 'Plum & Cream'],
              ['sage', 'Sage'],
              ['ocean', 'Ocean Teal'],
              ['terracotta', 'Terracotta'],
              ['slate', 'Slate Blue'],
              ['rose', 'Rose Wine']
            ])
              ChoicePill(
                avatar: CircleAvatar(backgroundColor: palettes[o[0]]?.primary ?? const Color(0xFF14B8A6), radius: 8),
                label: Text(tr(o[1])),
                selected: UiPrefs.instance.palette == o[0],
                onSelected: (_) => _setAppearance('palette', o[0]),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      SectionCard(
        title: 'Tables & text',
        child: ListenableBuilder(
          listenable: UiPrefs.instance,
          builder: (_, __) => Wrap(spacing: 6, children: [
            for (final o in const [
              ['small', 'Small'],
              ['standard', 'Standard'],
              ['large', 'Large']
            ])
              ChoicePill(label: Text(tr(o[1])), selected: UiPrefs.instance.fontSize == o[0], onSelected: (_) => _setFont(o[0])),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      Text(tr('Font size changes the whole app at once.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
    ]);
  }
}

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});
  @override
  State<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen> {
  Map<String, dynamic>? prefs;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    loadUserPrefs().then((p) => safeSet(() => prefs = p)).catchError((e) {
      safeSet(() => prefs = {});
    });
  }

  Map<String, dynamic> get _n => {
        'enabled': true,
        'push': true,
        'transaction': true,
        'security': true,
        'backup': true,
        'system': true,
        ...((prefs?['notifications'] as Map?) ?? {}).cast<String, dynamic>()
      };

  Future<void> _change(String k, bool v) async {
    setState(() => busy = true);
    try {
      final next = {
        ...?prefs,
        'notifications': {..._n, k: v}
      };
      await saveUserPrefs(next);
      prefs = next;
      toast('Notification preference saved');
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (prefs == null) return const Loading();
    final o = OrderNotifications.instance;
    return ListView(padding: const EdgeInsets.all(12), children: [
      SectionCard(
        title: 'Alerts',
        child: Column(children: [
          SwitchRow(title: Text(tr('Enable notifications')), value: _n['enabled'] == true, onChanged: busy ? null : (v) => _change('enabled', v)),
          SwitchRow(title: Text(tr('Transaction alerts')), value: _n['transaction'] == true, onChanged: busy ? null : (v) => _change('transaction', v)),
        ]),
      ),
      const SizedBox(height: 8),
      ListenableBuilder(
        listenable: o,
        builder: (_, __) => Panel(
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${tr('Order notifications')} · ${o.unread} ${tr('unread')}', style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(tooltip: tr('Mark all as read'), icon: const Icon(Lucide.checkCheck), onPressed: o.markAllRead),
                IconButton(tooltip: tr('Clear device notification history'), icon: const Icon(Lucide.trash2), onPressed: o.clear),
              ]),
              if (o.items.isEmpty) Text(tr('No order notifications on this device.'), style: TextStyle(color: AppColors.muted)),
              for (final n in o.items.take(25))
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${tr('Order')} #${n.orderNumber} · ${n.customer}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: n.read ? FontWeight.w500 : FontWeight.w700)),
                        Text('${tr('Transaction')} · ${tr(n.read ? 'Read' : 'Unread')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                    if (!n.read) TextButton(onPressed: () => o.markRead(n.id), child: Text(tr('Mark read'))),
                  ]),
                ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(tr('Phone push alerts (when the app is closed) are not set up in this app yet.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
    ]);
  }
}

class OfflineSettingsScreen extends StatefulWidget {
  const OfflineSettingsScreen({super.key});
  @override
  State<OfflineSettingsScreen> createState() => _OfflineSettingsScreenState();
}

class _OfflineSettingsScreenState extends State<OfflineSettingsScreen> {
  bool? online;
  int? copyBytes;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() => online = null);
    final q = OfflineQueue.instance;
    await q.refresh();
    try {
      final r = await InternetAddress.lookup(q.base.host).timeout(const Duration(seconds: 5));
      safeSet(() => online = r.isNotEmpty);
    } catch (_) {
      safeSet(() => online = false);
    }
    try {
      final b = await q.savedCopySize() + await ImageStore.size();
      safeSet(() => copyBytes = b);
    } catch (e, st) {
      logError('settings:offline-size', e, st);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: OfflineQueue.instance,
        builder: (context, _) {
          final q = OfflineQueue.instance;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Panel(
              child: Padding(
                padding: EdgeInsets.zero,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Offline entry is always on'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                      tr('Without internet you can keep adding Shop, Wholesale, Employee expense / My Wallet and Price Compare entries. They are saved on this phone and sent automatically when the internet returns. Tap Download for offline once a day while online so every list is available offline.'),
                      style: TextStyle(color: AppColors.muted, fontSize: 13)),
                  const SizedBox(height: 6),
                  Text(tr('Anything else (reports, settings, user and permission changes, deleting records) needs internet.'),
                      style: TextStyle(color: AppColors.muted, fontSize: 12)),
                ]),
              ),
            ),
            const OfflineDownloadCard(),
            Panel(
              child: Column(children: [
                KV('Connection', online == null ? tr('Checking…') : tr(online! ? 'Online' : 'Offline'),
                    bold: true, color: online == false ? AppColors.danger : AppColors.success),
                KV('Entries waiting to send', '${q.pending}'),
                KV('Entries rejected by the server', '${q.failed}', color: q.failed > 0 ? AppColors.danger : null),
                KV('Saved data copy on this phone', copyBytes == null ? '…' : '${(copyBytes! / 1024 / 1024).toStringAsFixed(1)} MB'),
              ]),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: _check, icon: const Icon(Lucide.refreshCw), label: Text(tr('Refresh status'))),
              OutlinedButton.icon(
                  key: const Key('offline-open-list'),
                  onPressed: () => showOfflineEntries(context),
                  icon: const Icon(Lucide.list),
                  label: Text(tr('Offline entries'))),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (!await confirm(context, 'Clear saved data copy?',
                      message:
                          'Removes the offline copy of lists and pages data from this device. Entries still waiting to be sent are NOT removed. The copy rebuilds while you use the app online.',
                      ok: 'Clear copy')) {
                    return;
                  }
                  await q.clearCache();
                  await ImageStore.clear();
                  toast('Offline data copy cleared');
                  _check();
                },
                icon: const Icon(Lucide.trash2),
                label: Text(tr('Clear saved data copy')),
              ),
            ]),
          ]);
        },
      );
}

/// Server-side sections (backup, delete-all, Google Sheets, image hosting) open in the web app.
class WebSectionScreen extends StatelessWidget {
  final String section, title, text;
  const WebSectionScreen({super.key, required this.section, required this.title, required this.text});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        Icon(Lucide.externalLink, size: 48, color: AppColors.primary.withValues(alpha: .7)),
        const SizedBox(height: 10),
        Text(tr(text), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => launchUrl(Uri.parse('https://shriah.shop/settings?section=$section'), mode: LaunchMode.externalApplication),
          icon: const Icon(Lucide.externalLink),
          label: Text('${tr('Open')} ${tr(title)}'),
        ),
      ]);
}
