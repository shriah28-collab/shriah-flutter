import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'access.dart';
import 'location_tracker.dart';
import 'log.dart';
import 'offline.dart';

SupabaseClient get db => Supabase.instance.client;

class LoginResult {
  final bool ok;
  final String? reason;
  final String? until;
  final int? triesLeft;
  const LoginResult(this.ok, [this.reason, this.until, this.triesLeft]);
}

/// Signed-in user, profile and access. One instance for the whole app.
class AppSession extends ChangeNotifier {
  AppSession._();
  static final AppSession instance = AppSession._();

  User? get user => db.auth.currentUser;
  Map<String, dynamic>? profile;
  UserAccess? access;
  bool loading = true;
  String? loadError;
  StreamSubscription<AuthState>? _sub;

  Future<void> start() async {
    _sub = db.auth.onAuthStateChange.listen((s) async {
      OfflineQueue.instance.setOwner(user?.id);
      if (s.event == AuthChangeEvent.signedIn || s.event == AuthChangeEvent.initialSession) {
        if (user != null && access == null) await refresh();
      } else if (s.event == AuthChangeEvent.signedOut) {
        profile = null;
        access = null;
        notifyListeners();
      }
    });
    OfflineQueue.instance.setOwner(user?.id);
    if (user != null) {
      await refresh();
    } else {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    final u = user;
    if (u == null) return;
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      final results = await Future.wait<dynamic>([
        db.rpc('my_access_basics'),
        db.rpc('rba_access_of', params: {'_uid': u.id}),
        db.from('profiles').select('id, full_name, email, username, mobile, avatar_url, landing_page').eq('id', u.id).maybeSingle(),
        db.from('app_settings').select('presentation_preferences').eq('id', 1).maybeSingle().then<dynamic>((v) => v, onError: (_) => null),
      ]);
      general = ((results[3] as Map?)?['presentation_preferences'] as Map?)?.cast<String, dynamic>() ?? {};
      final basics = (results[0] as Map?) ?? {};
      profile = results[2] as Map<String, dynamic>?;
      access = UserAccess(
        userId: u.id,
        roles: [for (final r in (basics['roles'] as List? ?? [])) r.toString()],
        grants: [for (final g in (basics['grants'] as List? ?? [])) g.toString()],
        legacyShopIds: [for (final s in (basics['shop_ids'] as List? ?? [])) s.toString()],
        landingPage: basics['landing_page']?.toString(),
        globalLanding: general['landingPage']?.toString(),
        rba: RbaSelf.parse(results[1]),
      );
    } catch (e) {
      loadError = e.toString();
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
    await LocationTracker.instance.stopAll();
    await db.auth.signOut();
    // The saved copy of lists goes; entries still waiting stay on the phone for that account.
    try {
      await OfflineQueue.instance.clearCache();
    } catch (e, st) {
      logError('session:offline-cache', e, st);
    }
    await OfflineQueue.instance.setOwner(null);
    profile = null;
    access = null;
    notifyListeners();
  }

  /// app_settings.presentation_preferences (General Settings).
  Map<String, dynamic> general = {};

  String get displayName => (profile?['full_name'] ?? profile?['username'] ?? user?.email ?? '').toString();

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Access token for sending saved offline entries; refreshed first when it has expired.
Future<String?> freshAccessToken() async {
  var s = db.auth.currentSession;
  if (s == null) return null;
  if (s.isExpired) {
    try {
      s = (await db.auth.refreshSession()).session;
    } catch (e, st) {
      logError('session:refresh-token', e, st);
      return null;
    }
  }
  return s?.accessToken;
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
