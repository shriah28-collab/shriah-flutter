import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';
import 'log.dart';
import 'session.dart';
import 'track_report.dart';

/// A place the owner named (shop, warehouse, a customer area visited often).
class TrackPlace {
  final String id, name;
  final double lat, lng;
  final int radius;
  TrackPlace(this.id, this.name, this.lat, this.lng, this.radius);
  factory TrackPlace.fromRow(Map r) => TrackPlace('${r['id']}', '${r['name']}', (r['lat'] as num).toDouble(), (r['lng'] as num).toDouble(), (r['radius_m'] as num?)?.toInt() ?? 80);
}

/// Names for STOP signs: the owner's own place names first, otherwise the area name
/// from the phone's map service (cached on the phone, so each spot is looked up once).
class PlaceNames extends ChangeNotifier {
  PlaceNames._();
  static final instance = PlaceNames._();

  List<TrackPlace> places = [];
  final Map<String, String> _area = {};
  final Set<String> _asking = {};

  Future<void> loadPlaces() async {
    try {
      final r = await db.from('track_places').select().order('name');
      places = [for (final x in r) TrackPlace.fromRow(x)];
      notifyListeners();
    } catch (e, st) {
      logError('track_places:load', e, st);
    }
  }

  /// The nearest saved place that contains this point.
  TrackPlace? placeAt(double lat, double lng) {
    TrackPlace? best;
    var bestD = double.infinity;
    for (final p in places) {
      final d = meters(lat, lng, p.lat, p.lng);
      if (d <= p.radius && d < bestD) {
        best = p;
        bestD = d;
      }
    }
    return best;
  }

  String _key(double lat, double lng) => '${lat.toStringAsFixed(3)},${lng.toStringAsFixed(3)},${I18n.instance.lang}';

  /// Name to show for a stop; null while the area name is still being looked up.
  String? nameAt(double lat, double lng) {
    final p = placeAt(lat, lng);
    if (p != null) return p.name;
    final k = _key(lat, lng);
    final hit = _area[k];
    if (hit != null) return hit.isEmpty ? null : hit;
    _lookup(lat, lng, k);
    return null;
  }

  Future<void> _lookup(double lat, double lng, String k) async {
    if (_asking.contains(k)) return;
    _asking.add(k);
    try {
      final sp = await SharedPreferences.getInstance();
      final cached = sp.getString('geo:$k');
      if (cached != null) {
        _area[k] = cached;
        notifyListeners();
        return;
      }
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
      final lang = I18n.instance.lang == 'ar' ? 'ar_SA' : 'en_US';
      await geo.setLocaleIdentifier(lang);
      final list = await geo.placemarkFromCoordinates(lat, lng);
      final m = list.isEmpty ? null : list.first;
      final name = [m?.subLocality, m?.locality, m?.thoroughfare, m?.name].firstWhere((s) => s != null && s.trim().isNotEmpty, orElse: () => '')!.trim();
      _area[k] = name;
      await sp.setString('geo:$k', name);
      notifyListeners();
    } catch (e, st) {
      // No address for this spot (or no network): do not ask again in this session.
      _area[k] = '';
      if ('$e'.contains('NOT_FOUND')) {
        try {
          (await SharedPreferences.getInstance()).setString('geo:$k', '');
        } catch (_) {}
      } else {
        logError('track_places:geocode', e, st);
      }
    } finally {
      _asking.remove(k);
    }
  }

  Future<void> save({String? id, required String name, required double lat, required double lng, int radius = 80}) async {
    final row = {'name': name.trim(), 'lat': lat, 'lng': lng, 'radius_m': radius, 'updated_at': DateTime.now().toUtc().toIso8601String()};
    if (id == null) {
      await db.from('track_places').insert(row);
    } else {
      await db.from('track_places').update(row).eq('id', id);
    }
    await loadPlaces();
  }

  Future<void> delete(String id) async {
    await db.from('track_places').delete().eq('id', id);
    await loadPlaces();
  }
}
