import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session.dart';
import 'log.dart';

/// Sends this user's location while an admin has switched tracking on for them
/// (same rules as the web app: 25 m / 20 s filter, queued, flushed every 30 s).
class LocationTracker extends ChangeNotifier {
  LocationTracker._();
  static final instance = LocationTracker._();

  static const _queueKey = 'erp_loc_queue';
  static const _minMeters = 25.0;
  static const _minMs = 20000;

  bool enabled = false; // admin switched tracking on for this user
  LocationPermission permission = LocationPermission.denied;
  bool get permitted => permission == LocationPermission.always || permission == LocationPermission.whileInUse;

  StreamSubscription<Position>? _sub;
  Timer? _flush, _poll;
  Position? _last;
  int _lastAt = 0;

  Future<void> start() async {
    _poll?.cancel();
    await refresh();
    _poll = Timer.periodic(const Duration(minutes: 2), (_) => refresh());
  }

  Future<void> stopAll() async {
    _poll?.cancel();
    _poll = null;
    await _stopWatch();
    enabled = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    final uid = db.auth.currentUser?.id;
    if (uid == null) return stopAll();
    try {
      final r = await db.from('emp_tracking').select('tracking_enabled').eq('user_id', uid).maybeSingle();
      enabled = r?['tracking_enabled'] == true;
    } catch (e, st) {
      logError('location_tracker:50', e, st);
    }
    try {
      permission = await Geolocator.checkPermission();
    } catch (e, st) {
      logError('location_tracker:53', e, st);
    }
    if (enabled && permitted) {
      await _startWatch();
    } else {
      await _stopWatch();
    }
    notifyListeners();
  }

  Future<bool> requestPermission() async {
    try {
      permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.whileInUse) {
        // Background ("Allow all the time") so the route keeps recording with the screen off.
        final p = await Geolocator.requestPermission();
        if (p == LocationPermission.always) permission = p;
      }
    } catch (e, st) {
      logError('location_tracker:71', e, st);
    }
    await refresh();
    return permitted;
  }

  Future<void> _startWatch() async {
    if (_sub != null) return;
    final settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 15,
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'ShRiAh ERP',
              notificationText: 'Location tracking is active',
              enableWakeLock: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 15);
    try {
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(_onFix, onError: (_) {});
    } catch (_) {
      return;
    }
    _flush = Timer.periodic(const Duration(seconds: 30), (_) => flush());
  }

  Future<void> _stopWatch() async {
    await _sub?.cancel();
    _sub = null;
    _flush?.cancel();
    _flush = null;
    await flush();
  }

  static double _dist(double aLat, double aLng, double bLat, double bLng) {
    const r = math.pi / 180, R = 6371000.0;
    final h = math.pow(math.sin((bLat - aLat) * r / 2), 2) + math.cos(aLat * r) * math.cos(bLat * r) * math.pow(math.sin((bLng - aLng) * r / 2), 2);
    return 2 * R * math.asin(math.sqrt(h));
  }

  Future<void> _onFix(Position p) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final l = _last;
    if (l != null && _dist(l.latitude, l.longitude, p.latitude, p.longitude) < _minMeters && now - _lastAt < _minMs * 3) return;
    if (l != null && now - _lastAt < _minMs) return;
    _last = p;
    _lastAt = now;
    final q = await _load();
    q.add({
      'lat': p.latitude,
      'lng': p.longitude,
      'acc': p.accuracy,
      'speed': p.speed,
      'heading': p.heading,
      't': p.timestamp.toUtc().toIso8601String(),
    });
    await _save(q);
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final sp = await SharedPreferences.getInstance();
    try {
      return [for (final x in jsonDecode(sp.getString(_queueKey) ?? '[]') as List) Map<String, dynamic>.from(x as Map)];
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<Map<String, dynamic>> q) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_queueKey, jsonEncode(q.length > 2000 ? q.sublist(q.length - 2000) : q));
  }

  /// Sends queued fixes. Tracking stops when an admin switched it off (server returns -1).
  Future<void> flush() async {
    final q = await _load();
    if (q.isEmpty || db.auth.currentUser == null) return;
    final batch = q.take(200).toList();
    try {
      final r = await db.rpc('emp_push_locations', params: {'_points': batch});
      final rest = await _load();
      await _save(rest.length >= batch.length ? rest.sublist(batch.length) : []);
      if (r == -1) {
        await _save([]);
        enabled = false;
        await _sub?.cancel();
        _sub = null;
        _flush?.cancel();
        _flush = null;
        notifyListeners();
      }
    } catch (_) {
      // keep queued, retry later
    }
  }
}
