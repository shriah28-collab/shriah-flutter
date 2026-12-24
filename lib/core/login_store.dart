// The login on this phone, kept in Android's encrypted store (Keystore), not in plain preferences.
// The app and the background sync both read and write it through here.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show LocalStorage;

import 'auth_share.dart' show sessionStorageKey;
import 'log.dart';

class LoginStore {
  static const _secure = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  /// The stored login. One saved by an older version is moved into the encrypted store.
  static Future<String?> read() async {
    try {
      final v = await _secure.read(key: sessionStorageKey);
      if (v != null) return v;
    } catch (e, st) {
      logError('login-store:read', e, st);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final old = prefs.getString(sessionStorageKey);
    if (old != null) await write(old);
    return old;
  }

  static Future<void> write(String session) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await _secure.write(key: sessionStorageKey, value: session);
      await prefs.remove(sessionStorageKey);
    } catch (e, st) {
      // A phone whose Keystore is broken still has to stay signed in.
      logError('login-store:write', e, st);
      await prefs.setString(sessionStorageKey, session);
    }
  }

  static Future<void> clear() async {
    try {
      await _secure.delete(key: sessionStorageKey);
    } catch (e, st) {
      logError('login-store:clear', e, st);
    }
    await (await SharedPreferences.getInstance()).remove(sessionStorageKey);
  }
}

/// Hands [LoginStore] to the Supabase client.
class SecureLoginStorage extends LocalStorage {
  const SecureLoginStorage();
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => await LoginStore.read() != null;
  @override
  Future<String?> accessToken() => LoginStore.read();
  @override
  Future<void> removePersistedSession() => LoginStore.clear();
  @override
  Future<void> persistSession(String persistSessionString) => LoginStore.write(persistSessionString);
}
