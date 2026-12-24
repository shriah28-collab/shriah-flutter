import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';
import 'log.dart';
import 'session.dart';
import 'track_report.dart';
import 'calc.dart';

const placeKinds = ['shop', 'warehouse', 'customer', 'fuel', 'other'];
const placeKindIcon = {'shop': '🏪', 'warehouse': '📦', 'customer': '👤', 'fuel': '⛽', 'other': '📌'};
const placeKindLabel = {'shop': 'Shop', 'warehouse': 'Warehouse', 'customer': 'Customer', 'fuel': 'Fuel', 'other': 'Other'};

/// A place the owner named (shop, warehouse, a customer area visited often).
class TrackPlace {
  final String id, name, kind;
  final double lat, lng;
  final int radius;
  TrackPlace(this.id, this.name, this.lat, this.lng, this.radius, [this.kind = 'shop']);
  factory TrackPlace.fromRow(Map r) => TrackPlace('${r['id']}', '${r['name']}', (r['lat'] as num).toDouble(), (r['lng'] as num).toDouble(),
      (r['radius_m'] as num?)?.toInt() ?? 80, '${r['kind'] ?? 'shop'}');
  String get icon => placeKindIcon[kind] ?? '📌';
}

/// What to show for a spot: [title] big (own place name, else street and building),
/// [sub] small (area · city). [place] is set when the spot is inside a named place.
class PlaceLabel {
  final String title, sub;
  final TrackPlace? place;
  const PlaceLabel(this.title, this.sub, [this.place]);
}

class _Addr {
  final String street, area;
  const _Addr(this.street, this.area);
}

/// Names for STOP signs: the owner's own place names first, otherwise the street and area
/// from the phone's map service (cached on the phone, so each spot is looked up once).
class PlaceNames extends ChangeNotifier {
  PlaceNames._();
  static final instance = PlaceNames._();

  List<TrackPlace> places = [];
  final Map<String, _Addr?> _addr = {};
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

  // ~11 m grid: spots this close share one lookup.
  String _key(double lat, double lng) => '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)},${I18n.instance.lang}';

  _Addr? _address(double lat, double lng) {
    final k = _key(lat, lng);
    if (_addr.containsKey(k)) return _addr[k];
    _lookup(lat, lng, k);
    return null;
  }

  /// Full label for a spot. Street and area arrive a moment later (listeners are notified).
  PlaceLabel label(double lat, double lng) {
    final p = placeAt(lat, lng);
    final a = _address(p?.lat ?? lat, p?.lng ?? lng);
    if (p != null) return PlaceLabel('${p.icon} ${p.name}', a == null ? '' : [a.street, a.area].where((s) => s.isNotEmpty).join(' · '), p);
    if (a == null || (a.street.isEmpty && a.area.isEmpty)) return PlaceLabel(tr('Unnamed place'), '');
    return PlaceLabel(a.street.isNotEmpty ? a.street : a.area, a.street.isNotEmpty ? a.area : '');
  }

  /// Short name (map popups, buttons); null while unknown.
  String? nameAt(double lat, double lng) {
    final l = label(lat, lng);
    return l.title == tr('Unnamed place') ? null : l.title;
  }

  Future<void> _lookup(double lat, double lng, String k) async {
    if (_asking.contains(k)) return;
    _asking.add(k);
    try {
      final sp = await SharedPreferences.getInstance();
      final cached = sp.getString('geo2:$k');
      if (cached != null) {
        final j = jsonDecode(cached) as Map;
        _addr[k] = _Addr('${j['s'] ?? ''}', '${j['a'] ?? ''}');
        notifyListeners();
        return;
      }
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
      await geo.setLocaleIdentifier(I18n.instance.lang == 'ar' ? 'ar_SA' : 'en_US');
      final list = await geo.placemarkFromCoordinates(lat, lng);
      final m = list.isEmpty ? null : list.first;
      String clean(String? s) => (s ?? '').trim();
      final road = clean(m?.thoroughfare);
      final no = clean(m?.subThoroughfare);
      final named = clean(m?.name);
      // Street + building number; else the spot's own name when it is not just a number or a plus code.
      var street = road.isNotEmpty ? (no.isNotEmpty ? '$road, $no' : road) : '';
      if (street.isEmpty && named.isNotEmpty && !named.contains('+') && int.tryParse(named) == null) street = named;
      final area = [clean(m?.subLocality), clean(m?.locality)].where((s) => s.isNotEmpty).toSet().join(' · ');
      _addr[k] = _Addr(street, area);
      await sp.setString('geo2:$k', jsonEncode({'s': street, 'a': area}));
      notifyListeners();
    } catch (e, st) {
      // No address for this spot (or no network): do not ask again in this session.
      _addr[k] = const _Addr('', '');
      if (!'$e'.contains('NOT_FOUND')) logError('track_places:geocode', e, st);
      notifyListeners();
    } finally {
      _asking.remove(k);
    }
  }

  Future<void> save({String? id, required String name, required double lat, required double lng, int radius = 80, String kind = 'shop'}) async {
    final row = {'name': name.trim(), 'lat': lat, 'lng': lng, 'radius_m': radius, 'kind': kind, 'updated_at': DateTime.now().toUtc().toIso8601String()};
    if (id == null) {
      await db.from('track_places').insert(row);
    } else {
      await mustChange(db.from('track_places').update(row).eq('id', id));
    }
    await loadPlaces();
  }

  Future<void> delete(String id) async {
    await mustChange(db.from('track_places').delete().eq('id', id));
    await loadPlaces();
  }
}

/// Opens the spot in the Google Maps app (or google.com/maps): free, no API key needed.
Future<void> openInGoogleMaps(double lat, double lng) async {
  final u = Uri.parse('https://www.google.com/maps/search/?api=1&query=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}');
  if (!await launchUrl(u, mode: LaunchMode.externalApplication)) await launchUrl(u);
}
