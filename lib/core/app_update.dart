import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/popup.dart';
import '../ui/lucide.dart';
import 'config.dart';
import 'i18n.dart';
import 'log.dart';

/// This build's number (CI passes --dart-define=BUILD=<run number>); 0 for local builds.
const appBuild = int.fromEnvironment('BUILD');

/// Only the build server can write here (GitHub releases of this repository). The TEST and the LIVE app
/// each have their own channel; nothing in the TEST database can reach a LIVE phone.
const _releases = 'https://github.com/shriah28-collab/shriah-flutter/releases/download/';
const _channel = '${_releases}update-${isLiveDb ? 'live' : 'test'}/latest.json';

class AppUpdate {
  final int build;
  final String url, notes;

  /// This version is too old to be used (a wrong calculation was fixed): it must be updated first.
  final bool required;
  const AppUpdate(this.build, this.url, this.notes, {this.required = false});
}

/// What the channel file says to this phone. Null: nothing to do.
/// `min_build`: older builds are stopped. `rollout`: percent of phones that are offered the new build.
/// A 32-bit phone gets its own file.
AppUpdate? readUpdate(Map<dynamic, dynamic> j, {required int current, required int phone, bool arm32 = false}) {
  final b = (j['build'] as num?)?.toInt() ?? 0, min = (j['min_build'] as num?)?.toInt() ?? 0;
  final url = '${(arm32 ? j['url_arm32'] : null) ?? j['url'] ?? ''}';
  if (b <= current || !url.startsWith(_releases)) return null;
  final required = current < min;
  if (!required && phone >= ((j['rollout'] as num?)?.toInt() ?? 100)) return null;
  return AppUpdate(b, url, '${j['notes'] ?? ''}', required: required);
}

/// A fixed number 0–99 for this phone, for releases that go out step by step.
Future<int> _phoneSlot(SharedPreferences p) async {
  final v = p.getInt('update_slot');
  if (v != null) return v;
  final n = Random().nextInt(100);
  await p.setInt('update_slot', n);
  return n;
}

const _requiredKey = 'update_required_v1';

/// Newer build published by CI. Without internet the last "must update" answer still counts.
Future<AppUpdate?> checkForUpdate() async {
  if (kIsWeb || appBuild == 0 || defaultTargetPlatform != TargetPlatform.android) return null;
  final prefs = await SharedPreferences.getInstance();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.parse('$_channel?t=${DateTime.now().millisecondsSinceEpoch}'));
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) return null;
    final body = await res.transform(utf8.decoder).join();
    final u = readUpdate(jsonDecode(body) as Map, current: appBuild, phone: await _phoneSlot(prefs), arm32: Abi.current() == Abi.androidArm);
    u?.required == true ? await prefs.setString(_requiredKey, body) : await prefs.remove(_requiredKey);
    return u;
  } catch (e, st) {
    logError('app_update:check', e, st);
    try {
      final last = prefs.getString(_requiredKey);
      final u = last == null ? null : readUpdate(jsonDecode(last) as Map, current: appBuild, phone: 0, arm32: Abi.current() == Abi.androidArm);
      return u?.required == true ? u : null;
    } catch (_) {
      return null;
    }
  } finally {
    client.close();
  }
}

bool _shown = false;

/// Once per app start: if a newer build exists, offer it. Tapping Update downloads the APK in the
/// browser; Android then asks to install it over the current app and refuses a file signed with another key.
Future<void> offerUpdate(BuildContext context) async {
  if (_shown) return;
  final u = await checkForUpdate();
  if (u == null || !context.mounted) return;
  _shown = true;
  await showDialog<void>(
    context: context,
    barrierDismissible: !u.required,
    builder: (ctx) => PopScope(
      canPop: !u.required,
      child: SheetDialog(
        key: const Key('update-dialog'),
        icon: const Icon(Lucide.smartphone, size: 34),
        title: Text(tr(u.required ? 'Update needed' : 'New update available')),
        content: Text([
          '${tr('Build')} ${u.build}',
          if (u.notes.isNotEmpty) u.notes,
          if (u.required) tr('This version can show wrong amounts, so it can no longer be used.'),
          tr('Download, then tap the file to install. Your data stays.'),
        ].join('\n\n')),
        actions: [
          if (!u.required) TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Later'))),
          FilledButton.icon(
            key: const Key('update-now'),
            onPressed: () async {
              if (!u.required) Navigator.pop(ctx);
              await launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Lucide.download, size: 18),
            label: Text(tr('Update')),
          ),
        ],
      ),
    ),
  );
}
