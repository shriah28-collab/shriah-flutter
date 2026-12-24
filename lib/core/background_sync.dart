// Background sync: every few hours, while the phone has internet, Android wakes the app in the
// background (even when nobody opened it for days) to
//  - send the entries waiting on the phone, and
//  - download the offline copy again (lists, history, Price Compare photos),
// so a user who opens the app days later with no internet still sees recent data.
//
// It never runs at the same time as the open app: the app keeps a heartbeat file fresh while it is in
// front, and the waiting-entries queue and the login renewal are guarded by lock files (auth_share.dart).

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, SupabaseClient;
import 'package:workmanager/workmanager.dart';

import 'auth_share.dart';
import 'config.dart';
import 'image_store.dart';
import 'log.dart';
import 'offline.dart';

const _task = 'shriah-offline-sync';

/// How often Android may wake the app (it picks the moment; never more often than this).
const backgroundSyncEvery = Duration(hours: 3);

/// The shared lock for sending waiting entries (the open app and the background use the same queue files).
final flushLock = FileLock('flush');

/// Turns background sync on (safe to call at every start; keeps one schedule).
Future<void> scheduleBackgroundSync() async {
  try {
    await Workmanager().initialize(backgroundSyncDispatcher);
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: backgroundSyncEvery,
      initialDelay: const Duration(minutes: 30),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  } catch (e, st) {
    logError('bg-sync:schedule', e, st);
  }
}

@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      await runBackgroundSync();
    } catch (e, st) {
      logError('bg-sync', e, st);
    }
    return true; // done (Android repeats it on the schedule, no quick retries)
  });
}

/// One background round. Does nothing while the app is open in front (it does the same itself).
Future<void> runBackgroundSync() async {
  if (await AppHeartbeat.appInFront()) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  if (prefs.getString(sessionStorageKey) == null) return; // nobody signed in

  final q = OfflineQueue.instance;
  final inner = http.Client();
  await q.init(inner: inner, supabaseUrl: supabaseUrl, apiKey: supabaseAnonKey);
  final client = SupabaseClient(supabaseUrl, supabaseAnonKey, httpClient: OfflineClient(q), authOptions: const AuthClientOptions(autoRefreshToken: false));
  try {
    final session = await renewSessionShared(client.auth, persist: true);
    if (session == null) return;
    q.tokenProvider = () async {
      final s = client.auth.currentSession;
      if (s != null && !s.isExpired) return s.accessToken;
      return (await renewSessionShared(client.auth, persist: true))?.accessToken;
    };
    q.lockFlush = flushLock.tryLock;
    q.unlockFlush = flushLock.unlock;
    await q.setOwner(session.user.id, flushNow: false);
    await q.flush();
    final r = await q.download();
    debugPrint('bg-sync: ${r.tables} lists, ${r.rows} rows, ${q.pending} waiting');
    await prefetchProductPhotos(await q.snapsFor(session.user.id));
  } finally {
    client.dispose();
    inner.close();
  }
}

/// While the app is in front it touches a file every minute; the background sync stays away then.
class AppHeartbeat with WidgetsBindingObserver {
  AppHeartbeat._();
  static final instance = AppHeartbeat._();
  Timer? _timer;

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/foreground.beat');

  static Future<bool> appInFront() async {
    try {
      final f = await _file();
      return await f.exists() && DateTime.now().difference(await f.lastModified()) < const Duration(minutes: 3);
    } catch (_) {
      return false;
    }
  }

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _beat();
  }

  void _beat() {
    _timer?.cancel();
    unawaited(_touch());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_touch()));
  }

  Future<void> _touch() async {
    try {
      await (await _file()).writeAsString('${DateTime.now().millisecondsSinceEpoch}', flush: true);
    } catch (e, st) {
      logError('bg-sync:heartbeat', e, st);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _beat();
      // the background may have sent entries or downloaded a newer copy meanwhile
      unawaited(OfflineQueue.instance.reloadFromDisk());
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _timer?.cancel();
      _timer = null;
      unawaited(_stop());
    }
  }

  Future<void> _stop() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {
      // nothing to remove
    }
  }
}
