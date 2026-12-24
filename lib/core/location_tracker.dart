import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:shared_preferences/shared_preferences.dart';

import 'session.dart';
import 'log.dart';

/// Sends this user's location while an admin has switched tracking on for them
/// (same rules as the web app: 25 m / 20 s filter, queued, flushed every 30 s).
/// On Android it runs as a foreground service (notification + wake lock), so it keeps
/// sending while the phone is locked; a standing-still phone still sends a point
/// every minute so the admin's live view keeps showing it online.
class LocationTracker extends ChangeNotifier with WidgetsBindingObserver {
  LocationTracker._();
  static final instance = LocationTracker._();

  /// Waiting points belong to one user: the next person on this phone never sends them.
  String get _queueKey => 'erp_loc_queue_${db.auth.currentUser?.id ?? 'none'}';
  static const _minMeters = 25.0;
  static const _minMs = 12000;
  static const _movingMs = 15000; // while driving: a fix every 15 s, so stops and starts are timed to the minute
  static const _heartbeatMs = 60000; // live view marks a user offline after 3 min without a point

  bool enabled = false; // admin switched tracking on for this user
  LocationPermission permission = LocationPermission.denied;
  bool get permitted => permission == LocationPermission.always || permission == LocationPermission.whileInUse;
  bool get background => permission == LocationPermission.always;

  /// False when Android battery optimisation may stop tracking while the phone is locked.
  bool batteryUnrestricted = true;
  bool _observing = false;

  StreamSubscription<Position>? _sub;
  Timer? _flush, _poll;
  Position? _last;
  int _lastAt = 0;
  bool _moving = false;
  int _ticks = 0;

  Future<void> start() async {
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _poll?.cancel();
    await refresh();
    _poll = Timer.periodic(const Duration(minutes: 2), (_) => refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A watch that could not start in the background (Android blocks that) starts on return.
    if (state == AppLifecycleState.resumed && db.auth.currentUser != null) refresh();
  }

  Future<void> stopAll() async {
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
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
    if (enabled && defaultTargetPlatform == TargetPlatform.android) {
      try {
        batteryUnrestricted = await ph.Permission.ignoreBatteryOptimizations.isGranted;
      } catch (e, st) {
        logError('location_tracker:batt', e, st);
      }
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
      if (permitted && defaultTargetPlatform == TargetPlatform.android) {
        await ph.Permission.notification.request(); // Android 13+: shows the tracking notification
        await requestBatteryUnrestricted();
      }
    } catch (e, st) {
      logError('location_tracker:71', e, st);
    }
    await refresh();
    return permitted;
  }

  /// Asks Android to stop battery optimisation for this app, so the phone's power saver
  /// does not kill tracking while it is locked.
  Future<void> requestBatteryUnrestricted() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      if (!await ph.Permission.ignoreBatteryOptimizations.isGranted) {
        await ph.Permission.ignoreBatteryOptimizations.request();
      }
      batteryUnrestricted = await ph.Permission.ignoreBatteryOptimizations.isGranted;
    } catch (e, st) {
      logError('location_tracker:batt-req', e, st);
    }
    notifyListeners();
  }

  Future<void> _startWatch() async {
    if (_sub != null) return;
    final settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            // No distance filter: a phone standing still must keep reporting, or the live
            // view shows it offline. _onFix thins the fixes (25 m / 20 s, 1 per minute idle).
            distanceFilter: 0,
            // While driving _tick asks for a fix every 15 s itself; standing still, half as many GPS wake-ups are enough.
            intervalDuration: const Duration(seconds: 30),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'ShRiAh ERP',
              notificationText: 'Location tracking is active',
              enableWakeLock: true,
              enableWifiLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 0);
    try {
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(_onFix, onError: _onStreamError);
    } catch (e, st) {
      logError('location_tracker:stream', e, st);
      _sub = null;
      return;
    }
    // Many phones throttle the location stream in the background (seen: one fix per 90 s while
    // driving), so every 15 s the app also asks for a fix itself when one is due.
    _flush = Timer.periodic(const Duration(seconds: 15), (_) => _tick());
  }

  // E.g. Android refused to start the service from the background, or GPS was switched off:
  // drop the watch so the next refresh (every 2 min, or on app resume) starts it again.
  void _onStreamError(Object e, StackTrace st) {
    logError('location_tracker:stream', e, st);
    _sub?.cancel();
    _sub = null;
    _flush?.cancel();
    _flush = null;
  }

  bool _beating = false;
  Future<void> _tick() async {
    // Ask for a fix directly when one is due: every 15 s while moving, every minute when still.
    final due = _moving ? _movingMs : _heartbeatMs + 15000;
    if (!_beating && DateTime.now().millisecondsSinceEpoch - _lastAt > due - 1000) {
      _beating = true;
      try {
        final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
        );
        await _onFix(p);
      } catch (_) {
        // no fix right now (GPS off / indoors); try again next tick
      } finally {
        _beating = false;
      }
    }
    _ticks++;
    if (_ticks.isEven) await flush();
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
    if (l != null && _dist(l.latitude, l.longitude, p.latitude, p.longitude) < _minMeters && now - _lastAt < _heartbeatMs) return;
    if (l != null && now - _lastAt < _minMs) return;
    final secs = (now - _lastAt) / 1000;
    final jump = l == null || secs <= 0 ? 0.0 : _dist(l.latitude, l.longitude, p.latitude, p.longitude) / secs;
    _moving = p.speed > 2 || (jump > 2 && secs < 300);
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
