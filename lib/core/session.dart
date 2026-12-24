import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'access.dart';
import 'location_tracker.dart';
import 'log.dart';
import 'login_store.dart';
import 'offline.dart';
import 'image_store.dart';
import 'auth_share.dart';

SupabaseClient get db => Supabase.instance.client;

class LoginResult {
  final bool ok;
  final String? reason;
  final String? until;
  final int? triesLeft;
  const LoginResult(this.ok, [this.reason, this.until, this.triesLeft]);
}

/// Signed-in user, profile and access. One instance for the whole app.
class AppSession extends ChangeNotifier with WidgetsBindingObserver {
  AppSession._();
  static final AppSession instance = AppSession._();

  User? get user => db.auth.currentUser;
  Map<String, dynamic>? profile;
  UserAccess? access;
  bool loading = true;
  String? loadError;
  StreamSubscription<AuthState>? _sub;
  Timer? _tokenTimer;
  Timer? _retryTimer;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _sub = db.auth.onAuthStateChange.listen((s) async {
      OfflineQueue.instance.setOwner(user?.id);
      if (s.event == AuthChangeEvent.signedIn || s.event == AuthChangeEvent.initialSession) {
        if (user != null && access == null) await refresh();
      } else if (s.event == AuthChangeEvent.signedOut) {
        profile = null;
        access = null;
        notifyListeners();
        unawaited(wipeLocalData()); // also when an administrator signed this phone out
      }
    });
    // Renew the session on our own schedule (see _renewSession) so that while the phone is
    // offline, a failed refresh keeps the stored session instead of signing out.
    await _renewSession();
    OfflineQueue.instance.setOwner(user?.id);
    if (user != null) {
      await refresh();
    } else {
      loading = false;
      notifyListeners();
    }
  }

  /// Renew the access token from the stored refresh token. Without internet this is a no-op,
  /// so the user stays signed in on the phone until the refresh token itself has expired.
  Future<void> _renewSession() async {
    if (db.auth.currentSession == null) return;
    try {
      // Renews when expired, and takes over a newer login the background sync stored (core/auth_share.dart).
      await renewSessionShared(db.auth);
    } catch (e, st) {
      logError('session:renew', e, st);
    }
    _tokenTimer?.cancel();
    _tokenTimer = Timer.periodic(const Duration(minutes: 40), (_) => unawaited(_renewSession()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_renewSession());
  }

  /// Last known profile & access, kept on the phone so the app can open with no internet at all.
  static const _localKey = 'local_access_v1';

  Future<void> _saveLocal() async {
    if (profile == null || access == null || user == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_localKey, jsonEncode({'userId': user!.id, 'profile': profile, 'access': access!.toJson()}));
    } catch (e, st) {
      logError('session:save-local', e, st);
    }
  }

  Future<bool> _restoreLocal(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localKey);
      if (raw == null) return false;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if ('${j['userId']}' != uid) return false;
      profile = Map<String, dynamic>.from(j['profile'] as Map? ?? {});
      access = UserAccess.fromJson((j['access'] as Map).cast<String, dynamic>());
      return true;
    } catch (e, st) {
      logError('session:restore-local', e, st);
      return false;
    }
  }

  static bool _emptyAccess(Map b) => (b['roles'] as List? ?? const []).isEmpty && (b['grants'] as List? ?? const []).isEmpty;

  Future<void> refresh() async {
    final u = user;
    if (u == null) return;
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      // Each read tolerates a miss on its own: the last known profile and settings stay when
      // the server is unreachable; the two access RPCs are kept for offline use (core/offline.dart).
      final results = await Future.wait<dynamic>([
        db.rpc('my_access_basics'),
        db.rpc('rba_access_of', params: {'_uid': u.id}),
        db
            .from('profiles')
            .select('id, full_name, email, username, mobile, avatar_url, landing_page')
            .eq('id', u.id)
            .maybeSingle()
            .then((v) => v, onError: (_) => profile),
        db.from('app_settings').select('presentation_preferences').eq('id', 1).maybeSingle().then<dynamic>((v) => v, onError: (_) => null),
      ]);
      general = ((results[3] as Map?)?['presentation_preferences'] as Map?)?.cast<String, dynamic>() ?? general;
      var basics = (results[0] as Map?) ?? {}, rba = results[1];
      if (_emptyAccess(basics)) {
        // An empty answer often means the login token went stale while the app slept: renew it and ask once more
        // before showing "no access" (web use-user-access).
        try {
          await renewSessionShared(db.auth, force: true);
          basics = (await db.rpc('my_access_basics') as Map?) ?? {};
          rba = await db.rpc('rba_access_of', params: {'_uid': u.id});
        } catch (e, st) {
          logError('session:empty-access', e, st);
        }
      }
      profile = (results[2] as Map<String, dynamic>?) ?? profile;
      access = UserAccess(
        userId: u.id,
        roles: [for (final r in (basics['roles'] as List? ?? [])) r.toString()],
        grants: [for (final g in (basics['grants'] as List? ?? [])) g.toString()],
        legacyShopIds: [for (final s in (basics['shop_ids'] as List? ?? [])) s.toString()],
        landingPage: basics['landing_page']?.toString(),
        globalLanding: general['landingPage']?.toString(),
        rba: RbaSelf.parse(rba),
      );
      await _saveLocal();
    } catch (e) {
      loadError = e.toString();
      // The server is unreachable: fall back to the last known copy kept on the phone so the
      // app still opens offline; it is refreshed again on the next online attempt.
      if (await _restoreLocal(u.id)) loadError = null;
    }
    // While the access has not been resolved and nothing was restored, retry in the background
    // so the app opens itself the moment any connection (or cache) becomes available.
    if (access == null) {
      _retryTimer ??= Timer.periodic(const Duration(seconds: 30), (_) => unawaited(refresh()));
    } else {
      _retryTimer?.cancel();
      _retryTimer = null;
    }
    loading = false;
    notifyListeners();
  }

  /// Username / mobile / email + password, same rules as the web login.
  Future<LoginResult> signIn(String identifier, String password) async {
    final res = await db.functions.invoke('flutter-login', body: {'identifier': identifier.trim(), 'password': password});
    final data = res.data is Map ? res.data as Map : {};
    if (data['ok'] != true) {
      final left = data['tries_left'];
      return LoginResult(false, data['reason']?.toString(), data['until']?.toString(), left is num ? left.toInt() : null);
    }
    final tokenHash = data['token_hash']?.toString();
    if (tokenHash == null || tokenHash.isEmpty) return const LoginResult(false, 'error');
    await db.auth.verifyOTP(type: OtpType.magiclink, tokenHash: tokenHash);
    try {
      await db.rpc('reset_failed_login');
    } catch (e, st) {
      logError('session:89', e, st);
    }
    access = null;
    await refresh();
    return const LoginResult(true);
  }

  Future<void> signOut() async {
    Future<void> step(String name, Future<void> Function() run) async {
      try {
        await run();
      } catch (e, st) {
        logError('session:sign-out-$name', e, st);
      }
    }

    // Every step runs even when an earlier one fails (no internet: the server part fails, the phone is still cleared).
    await step('tracking', LocationTracker.instance.stopAll);
    await step('server', db.auth.signOut);
    if (db.auth.currentSession != null) await step('local', () => db.auth.signOut(scope: SignOutScope.local));
    await step('login', LoginStore.clear);
    await wipeLocalData();
    await step('queue', () => OfflineQueue.instance.setOwner(null));
    profile = null;
    access = null;
    notifyListeners();
  }

  /// The saved copy of lists, pictures and access. Entries still waiting stay on the phone for that account.
  Future<void> wipeLocalData() async {
    for (final (name, run) in <(String, Future<void> Function())>[
      ('access', () async => (await SharedPreferences.getInstance()).remove(_localKey)),
      ('lists', OfflineQueue.instance.clearCache),
      ('pictures', ImageStore.clear),
    ]) {
      try {
        await run();
      } catch (e, st) {
        logError('session:wipe-$name', e, st);
      }
    }
  }

  /// app_settings.presentation_preferences (General Settings).
  Map<String, dynamic> general = {};

  String get displayName => (profile?['full_name'] ?? profile?['username'] ?? user?.email ?? '').toString();

  @override
  void dispose() {
    _sub?.cancel();
    _tokenTimer?.cancel();
    _retryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// Access token for sending saved offline entries; refreshed first when it has expired.
Future<String?> freshAccessToken() async {
  final s = db.auth.currentSession;
  if (s == null) return null;
  if (!s.isExpired) return s.accessToken;
  try {
    return (await renewSessionShared(db.auth))?.accessToken;
  } catch (e, st) {
    logError('session:refresh-token', e, st);
    return null;
  }
}

/// Calls a Flutter edge function action (server-side twin of a web createServerFn).
Future<dynamic> callServer(String function, String action, [Map<String, dynamic> data = const {}]) async {
  try {
    final r = await db.functions.invoke(function, body: {'action': action, 'data': data});
    final body = r.data;
    if (body is Map && body['error'] != null) throw Exception(body['error']);
    return body is Map ? body['result'] : body;
  } on FunctionException catch (e) {
    final d = e.details;
    throw Exception(d is Map && d['error'] != null ? d['error'] : (e.reasonPhrase ?? 'Request failed'));
  }
}
