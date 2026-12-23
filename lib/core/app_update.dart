import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/popup.dart';
import '../ui/lucide.dart';
import 'config.dart';
import 'i18n.dart';
import 'log.dart';

/// This build's number (CI passes --dart-define=BUILD=<run number>); 0 for local builds.
const appBuild = int.fromEnvironment('BUILD');

const _base = 'https://fauqsskztslvkvheubzh.supabase.co/storage/v1/object/public/apk';

class AppUpdate {
  final int build;
  final String url, notes;
  AppUpdate(this.build, this.url, this.notes);
}

/// Newer build published by CI (TEST app checks the test channel, LIVE app the live channel).
Future<AppUpdate?> checkForUpdate() async {
  if (kIsWeb || appBuild == 0 || defaultTargetPlatform != TargetPlatform.android) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.parse('$_base/${isLiveDb ? 'live' : 'test'}/latest.json?t=${DateTime.now().millisecondsSinceEpoch}'));
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    final b = (j['build'] as num?)?.toInt() ?? 0;
    final url = '${j['url'] ?? ''}';
    if (b <= appBuild || !url.startsWith(_base)) return null;
    return AppUpdate(b, url, '${j['notes'] ?? ''}');
  } catch (e, st) {
    logError('app_update:check', e, st);
    return null;
  } finally {
    client.close();
  }
}

bool _shown = false;

/// Once per app start: if a newer build exists, offer it. Tapping Update downloads the APK in the
/// browser; Android then asks to install it over the current app (same signing key, data kept).
Future<void> offerUpdate(BuildContext context) async {
  if (_shown) return;
  final u = await checkForUpdate();
  if (u == null || !context.mounted) return;
  _shown = true;
  await showDialog<void>(
    context: context,
    builder: (ctx) => SheetDialog(
      key: const Key('update-dialog'),
      icon: const Icon(Lucide.smartphone, size: 34),
      title: Text(tr('New update available')),
      content: Text('${tr('Build')} ${u.build}${u.notes.isNotEmpty ? '\n\n${u.notes}' : ''}\n\n${tr('Download, then tap the file to install. Your data stays.')}'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Later'))),
        FilledButton.icon(
          key: const Key('update-now'),
          onPressed: () async {
            Navigator.pop(ctx);
            await launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication);
          },
          icon: const Icon(Lucide.download, size: 18),
          label: Text(tr('Update')),
        ),
      ],
    ),
  );
}
