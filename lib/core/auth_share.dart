// The open app and the background sync (core/background_sync.dart) both renew the login.
// A refresh token may be used only once: if both used the same one, the server would end the
// session and the user would be signed out. So a renewal always
//  1. takes a lock file that the other side also respects, and
//  2. first adopts a newer login that the other side may have stored on the phone.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show GoTrueClient, Session;

import 'config.dart';
import 'log.dart';

/// Where the Supabase package keeps the login on the phone (its own name for it).
String get sessionStorageKey => 'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';

/// A lock shared between the app and its background work (a file in the app folder).
class FileLock {
  final String name;
  FileLock(this.name);

  File? _file;
  bool _held = false;

  Future<File> _f() async => _file ??= File('${(await getApplicationSupportDirectory()).path}/$name.lock');

  /// Takes the lock if it is free (or left behind for longer than [stale]).
  Future<bool> tryLock({Duration stale = const Duration(minutes: 3)}) async {
    final f = await _f();
    try {
      await f.create(exclusive: true);
      _held = true;
      return true;
    } on FileSystemException {
      try {
        if (DateTime.now().difference(await f.lastModified()) > stale) {
          await f.delete();
          await f.create(exclusive: true);
          _held = true;
          return true;
        }
      } catch (_) {
        // someone else took it in the meantime
      }
      return false;
    }
  }

  /// Waits up to [wait] for the lock. Returns false when it could not be taken.
  Future<bool> lock({Duration wait = const Duration(seconds: 20), Duration stale = const Duration(minutes: 1)}) async {
    final until = DateTime.now().add(wait);
    while (true) {
      if (await tryLock(stale: stale)) return true;
      if (DateTime.now().isAfter(until)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  Future<void> unlock() async {
    if (!_held) return;
    _held = false;
    try {
      await (await _f()).delete();
    } catch (_) {
      // already gone
    }
  }
}

final _authLock = FileLock('auth');

/// Renews the login of [auth] safely (see the top of this file). With [force] it renews even when the
/// login is still valid. [persist]: also store the new login on the phone (the background sync uses a
/// plain client that does not do this by itself; the app's Supabase client does).
/// Throws like refreshSession (no internet keeps the stored login as it is).
Future<Session?> renewSessionShared(GoTrueClient auth, {bool force = false, bool persist = false}) async {
  final locked = await _authLock.lock();
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the other side may have stored a newer login
    final stored = prefs.getString(sessionStorageKey);
    final cur = auth.currentSession;
    if (stored != null) {
      Session? s;
      try {
        s = Session.fromJson(jsonDecode(stored) as Map<String, dynamic>);
      } catch (e, st) {
        logError('auth-share:stored', e, st);
      }
      if (s != null &&
          (cur == null || (s.user.id == cur.user.id && s.refreshToken != cur.refreshToken && (s.expiresAt ?? 0) >= (cur.expiresAt ?? 0)))) {
        if (!s.isExpired) {
          await auth.recoverSession(stored);
          return auth.currentSession;
        }
        if (s.refreshToken != null) {
          final r = await auth.setSession(s.refreshToken!);
          if (persist) await _store(prefs, r.session);
          return r.session;
        }
      }
    }
    final now = auth.currentSession;
    if (now == null) return null;
    if (!force && !now.isExpired) return now;
    final r = await auth.refreshSession();
    if (persist) await _store(prefs, r.session);
    return r.session;
  } finally {
    if (locked) await _authLock.unlock();
  }
}

Future<void> _store(SharedPreferences prefs, Session? s) async {
  if (s == null) return;
  await prefs.setString(sessionStorageKey, jsonEncode(s.toJson()));
}
