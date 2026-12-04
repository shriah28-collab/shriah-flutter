import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'shell.dart';
import '../core/log.dart';

// ---- track utils (same maths as web lib/track-utils.ts) ----
class Pt {
  final double lat, lng;
  final DateTime t;
  final double? speed;
  Pt(this.lat, this.lng, this.t, this.speed);
  LatLng get ll => LatLng(lat, lng);
}

class Stop {
  final double lat, lng, seconds;
  final DateTime start, end;
  final int from, to;
  Stop(this.lat, this.lng, this.start, this.end, this.seconds, this.from, this.to);
}

class TrackReport {
  final double distanceKm, maxKmh, avgKmh, movingSec, stoppedSec;
  final int points;
  final List<Stop> stops;
  TrackReport(this.distanceKm, this.maxKmh, this.avgKmh, this.movingSec, this.stoppedSec, this.points, this.stops);
}

double _meters(Pt a, Pt b) {
  const r = math.pi / 180, R = 6371000.0;
  final h = math.pow(math.sin((b.lat - a.lat) * r / 2), 2) + math.cos(a.lat * r) * math.cos(b.lat * r) * math.pow(math.sin((b.lng - a.lng) * r / 2), 2);
  return 2 * R * math.asin(math.sqrt(h));
}

double? pointKmh(List<Pt> pts, int i) {
  final p = pts[i];
  if (p.speed != null && p.speed! >= 0 && p.speed! < 56) return p.speed! * 3.6;
  if (i == 0) return null;
  final dt = p.t.difference(pts[i - 1].t).inMilliseconds / 1000;
  if (dt < 2) return null;
  return _meters(pts[i - 1], p) / dt * 3.6;
}

List<Stop> findStops(List<Pt> pts) {
  final out = <Stop>[];
  var i = 0;
  while (i < pts.length) {
    var j = i;
    while (j + 1 < pts.length && _meters(pts[i], pts[j + 1]) < 50) {
      j++;
    }
    final sec = pts[j].t.difference(pts[i].t).inMilliseconds / 1000;
    if (j > i && sec >= 60) {
      var la = 0.0, ln = 0.0;
      for (var k = i; k <= j; k++) {
        la += pts[k].lat;
        ln += pts[k].lng;
      }
      out.add(Stop(la / (j - i + 1), ln / (j - i + 1), pts[i].t, pts[j].t, sec, i, j));
      i = j + 1;
    } else {
      i++;
    }
  }
  return out;
}

TrackReport analyze(List<Pt> pts) {
  final stops = findStops(pts);
  final inStop = List<int>.filled(pts.length, -1);
  for (var si = 0; si < stops.length; si++) {
    for (var k = stops[si].from; k <= stops[si].to; k++) {
      inStop[k] = si;
    }
  }
  var dist = 0.0, moving = 0.0, max = 0.0;
  for (var i = 1; i < pts.length; i++) {
    if (inStop[i] != -1 && inStop[i] == inStop[i - 1]) continue;
    final dt = pts[i].t.difference(pts[i - 1].t).inMilliseconds / 1000;
    if (dt <= 0 || dt > 600) continue;
    final d = _meters(pts[i - 1], pts[i]);
    if (d / dt * 3.6 > 200) continue;
    dist += d;
    moving += dt;
    final v = pointKmh(pts, i);
    if (v != null && v <= 200 && v > max) max = v;
  }
  final stopped = stops.fold<double>(0, (a, s) => a + s.seconds);
  return TrackReport(dist / 1000, max, moving > 0 ? dist / moving * 3.6 : 0, moving, stopped, pts.length, stops);
}

String fmtDur(double sec) {
  final m = (sec / 60).round();
  if (m < 60) return '$m min';
  return '${m ~/ 60}h ${'${m % 60}'.padLeft(2, '0')}m';
}

DateTime _ksa(DateTime t) => t.toUtc().add(const Duration(hours: 3));
String fmtTime(DateTime t) {
  final k = _ksa(t);
  return '${'${k.hour}'.padLeft(2, '0')}:${'${k.minute}'.padLeft(2, '0')}';
}

String _dayOf(DateTime t) {
  final k = _ksa(t);
  return '${k.year}-${'${k.month}'.padLeft(2, '0')}-${'${k.day}'.padLeft(2, '0')}';
}

String _today() => _dayOf(DateTime.now());

String _ago(String? t) {
  if (t == null) return 'never';
  final m = DateTime.now().difference(DateTime.parse(t)).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m min ago';
  if (m < 1440) return '${m ~/ 60} h ${m % 60} min ago';
  return '${_dayOf(DateTime.parse(t))} ${fmtTime(DateTime.parse(t))}';
}

const _dayColors = [Color(0xFF2563EB), Color(0xFF9333EA), Color(0xFFEA580C), Color(0xFF0891B2), Color(0xFFDB2777), Color(0xFF65A30D), Color(0xFFCA8A04)];
const _onlineMs = 3 * 60000;

class LiveTrackingScreen extends StatefulWidget {
  const LiveTrackingScreen({super.key});
  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  final map = MapController();
  bool mapReady = false;
  String tab = 'live';
  String? sel;
  String date = _today();
  bool week = false;
  List<Map<String, dynamic>> people = [];
  Map<String, Map<String, dynamic>> tracks = {};
  List<Pt> route = [];
  bool loadingRoute = false;
  Timer? _poll, _play;
  double idx = 0;
  bool playing = false;
  int factor = 1;
  String _fitKey = '';
  String? err;

  @override
  void initState() {
    super.initState();
    _loadPeople();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      _loadTracks();
      if (tab != 'live' && tab != 'play' && (week || date == _today())) _loadRoute();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _play?.cancel();
    super.dispose();
  }

  Future<void> _loadPeople() async {
    try {
      final r = await db.rpc('emp_track_people');
      people = [for (final x in (r as List? ?? [])) Map<String, dynamic>.from(x as Map)];
      await _loadTracks();
      final me = AppSession.instance.user?.id;
      sel ??= people.isEmpty
          ? null
          : '${(people.where((e) => tracks['${e['user_id']}']?['tracking_enabled'] == true).firstOrNull ?? people.where((e) => e['user_id'] == me).firstOrNull ?? people.first)['user_id']}';
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  Future<void> _loadTracks() async {
    try {
      final r = await db.from('emp_tracking').select();
      tracks = {for (final t in r) '${t['user_id']}': t};
      if (mounted) setState(() {});
      if (tab == 'live') _fit();
    } catch (e, st) {
      logError('live_tracking_screen:193', e, st);
    }
  }

  Future<void> _loadRoute() async {
    if (sel == null) return;
    setState(() => loadingRoute = true);
    final day0 = DateTime.parse('${date}T00:00:00+03:00');
    final from = (week ? day0.subtract(const Duration(days: 6)) : day0).toUtc().toIso8601String();
    final to = day0.add(const Duration(days: 1)).toUtc().toIso8601String();
    final all = <Pt>[];
    try {
      for (var page = 0; page < 40; page++) {
        final d = await db.from('emp_locations').select('lat,lng,speed,recorded_at').eq('user_id', sel!).gte('recorded_at', from).lt('recorded_at', to).order('recorded_at').range(page * 1000, page * 1000 + 999);
        for (final x in d) {
          all.add(Pt((x['lat'] as num).toDouble(), (x['lng'] as num).toDouble(), DateTime.parse('${x['recorded_at']}'), (x['speed'] as num?)?.toDouble()));
        }
        if (d.length < 1000) break;
      }
    } catch (e) {
      toastError(e);
    }
    if (!mounted) return;
    setState(() {
      route = all;
      loadingRoute = false;
    });
    _fit();
  }

  void _setTab(String t) {
    _stopPlay();
    setState(() {
      tab = t;
      idx = 0;
    });
    if (t != 'live') {
      _loadRoute();
    } else {
      _fit(force: true);
    }
  }

  void _stopPlay() {
    _play?.cancel();
    _play = null;
    playing = false;
  }

  void _togglePlay() {
    if (playing) {
      setState(_stopPlay);
      return;
    }
    if (idx >= route.length - 1) idx = 0;
    playing = true;
    _play = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final rate = math.max(6, route.length / 40) * factor;
      setState(() {
        idx += rate * 0.1;
        if (idx >= route.length - 1) {
          idx = (route.length - 1).toDouble();
          _stopPlay();
        }
      });
      final p = route[idx.floor()];
      if (mapReady && !map.camera.visibleBounds.contains(p.ll)) map.move(p.ll, map.camera.zoom);
    });
    setState(() {});
  }

  List<LatLng> _boundsPoints() {
    if (tab == 'live') {
      return [
        for (final e in people)
          if (tracks['${e['user_id']}'] case final t? when t['tracking_enabled'] == true && t['last_lat'] != null && t['last_lng'] != null)
            LatLng((t['last_lat'] as num).toDouble(), (t['last_lng'] as num).toDouble()),
      ];
    }
    return [for (final p in route) p.ll];
  }

  void _fit({bool force = false}) {
    if (!mapReady) return;
    final key = '$tab|$sel|$date|$week';
    if (!force && _fitKey == key) return;
    final pts = _boundsPoints();
    if (pts.isEmpty) return;
    _fitKey = key;
    if (pts.length == 1) {
      map.move(pts.first, 15);
    } else {
      map.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.all(50), maxZoom: 16));
    }
  }

  void _fitOn(MapController c) {
    final pts = _boundsPoints();
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      c.move(pts.first, 15);
    } else {
      c.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.all(50), maxZoom: 16));
    }
  }

  bool _online(Map? t) => t?['tracking_enabled'] == true && t?['last_at'] != null && DateTime.now().difference(DateTime.parse('${t!['last_at']}')).inMilliseconds < _onlineMs;

  Widget _dot(Color c, double s) => Container(width: s, height: s, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)]));
  Widget _pill(String t, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)]),
        child: Text(t, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
      );

  Widget _mapWidget(TrackReport report, List<({String d, List<Pt> pts, Color color})> days, {MapController? ctrl}) {
    final markers = <Marker>[];
    final lines = <Polyline>[];
    if (tab == 'live') {
      for (final e in people) {
        final t = tracks['${e['user_id']}'];
        if (t == null || t['tracking_enabled'] != true || t['last_lat'] == null || t['last_lng'] == null) continue;
        final on = _online(t);
        markers.add(Marker(
          point: LatLng((t['last_lat'] as num).toDouble(), (t['last_lng'] as num).toDouble()),
          width: 160,
          height: 46,
          alignment: Alignment.topCenter,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _pill('${e['name']}${t['last_at'] != null ? ' · ${fmtTime(DateTime.parse('${t['last_at']}'))}' : ''}', on ? const Color(0xFF0F172A) : const Color(0xFF475569)),
            const SizedBox(height: 3),
            _dot(on ? const Color(0xFF2563EB) : const Color(0xFF9CA3AF), 16),
          ]),
        ));
      }
    } else {
      for (final x in days) {
        if (x.pts.length > 1) {
          lines.add(Polyline(
            points: [for (final p in x.pts) p.ll],
            color: tab == 'play' ? const Color(0xFF94A3B8) : x.color,
            strokeWidth: 4,
            pattern: tab == 'maps' ? StrokePattern.dotted(spacingFactor: 2) : const StrokePattern.solid(),
          ));
        }
      }
      for (final s in report.stops) {
        markers.add(Marker(
          point: LatLng(s.lat, s.lng),
          width: 140,
          height: tab == 'maps' ? 40 : 16,
          alignment: tab == 'maps' ? Alignment.topCenter : Alignment.center,
          child: tab == 'maps'
              ? Column(mainAxisSize: MainAxisSize.min, children: [_pill('${fmtTime(s.start)} · ${fmtDur(s.seconds)}', const Color(0xFF0F172A)), const SizedBox(height: 3), _dot(const Color(0xFFF59E0B), 14)])
              : _dot(const Color(0xFFF59E0B), 14),
        ));
      }
      if (route.isNotEmpty) {
        markers.add(Marker(point: route.first.ll, width: 16, height: 16, child: _dot(const Color(0xFF16A34A), 16)));
        if (tab != 'play' && route.length > 1) markers.add(Marker(point: route.last.ll, width: 18, height: 18, child: _dot(const Color(0xFF2563EB), 18)));
        if (tab == 'play') {
          final i = math.min(idx.floor(), route.length - 1);
          lines.add(Polyline(points: [for (final p in route.take(i + 1)) p.ll], color: const Color(0xFF2563EB), strokeWidth: 7));
          markers.add(Marker(point: route[i].ll, width: 24, height: 24, child: _dot(const Color(0xFFF97316), 24)));
        }
      }
    }
    return FlutterMap(
      mapController: ctrl ?? map,
      options: MapOptions(
        initialCenter: const LatLng(24.7, 46.7),
        initialZoom: 9,
        onMapReady: () {
          if (ctrl != null) return _fitOn(ctrl);
          mapReady = true;
          _fit(force: true);
        },
      ),
      children: [
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.shriahgroup.erp.flutter'),
        PolylineLayer(polylines: lines),
        MarkerLayer(markers: markers),
        const SimpleAttributionWidget(source: Text('OpenStreetMap')),
      ],
    );
  }

  Widget _iconBtn(IconData i, String tip, VoidCallback onTap, {Key? key}) => Material(
        key: key,
        color: Colors.white,
        elevation: 3,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Tooltip(message: tr(tip), child: SizedBox(width: 36, height: 36, child: Icon(i, size: 18, color: const Color(0xFF334155)))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Admin only.');
    if (err != null && people.isEmpty) return ErrorView(err!, onRetry: _loadPeople);
    final report = analyze(route);
    final grouped = <String, List<Pt>>{};
    for (final p in route) {
      grouped.putIfAbsent(_dayOf(p.t), () => []).add(p);
    }
    final days = [for (final (i, e) in grouped.entries.indexed) (d: e.key, pts: e.value, color: _dayColors[i % _dayColors.length])];
    final selEmp = people.where((e) => e['user_id'] == sel).firstOrNull;
    final selTrack = sel == null ? null : tracks[sel];
    final selOnline = _online(selTrack);
    final selKmh = selTrack?['last_speed'] != null ? (selTrack!['last_speed'] as num) * 3.6 : null;
    final selStatus = selTrack?['tracking_enabled'] != true
        ? tr('Tracking off')
        : selOnline
            ? '${selKmh != null && selKmh > 3 ? tr('Moving') : tr('Stopped')}${selKmh != null ? ' · ${selKmh.round()} km/h' : ''} · ${fmtTime(DateTime.parse('${selTrack!['last_at']}'))}'
            : '${tr('Offline')} · ${_ago(selTrack?['last_at']?.toString())}';
    final cur = route.isEmpty ? null : route[math.min(idx.floor(), route.length - 1)];
    final curKmh = cur == null ? null : pointKmh(route, math.min(idx.floor(), route.length - 1));
    final me = AppSession.instance.user?.id;

    Widget tabBtn(String k, String label, IconData icon) => Expanded(
          child: InkWell(
            key: Key('lt-tab-$k'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => _setTab(k),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(color: tab == k ? AppColors.primary : null, borderRadius: BorderRadius.circular(12)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 16, color: tab == k ? Colors.white : AppColors.muted),
                const SizedBox(height: 2),
                Text(tr(label), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: tab == k ? Colors.white : AppColors.muted)),
              ]),
            ),
          ),
        );

    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
      Row(children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
            child: Row(children: [tabBtn('live', 'Live', Icons.sensors), tabBtn('play', 'Play', Icons.play_arrow), tabBtn('report', 'Report', Icons.bar_chart), tabBtn('maps', 'Maps', Icons.map_outlined)]),
          ),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          key: const Key('lt-person'),
          onSelected: (v) {
            _stopPlay();
            setState(() {
              sel = v;
              idx = 0;
            });
            if (tab != 'live') _loadRoute();
          },
          itemBuilder: (_) => [
            for (final e in people)
              PopupMenuItem(value: '${e['user_id']}', child: Text('${e['name']}${e['user_id'] == me ? ' (${tr('You')})' : ''}${tracks['${e['user_id']}']?['tracking_enabled'] == true ? '' : ' (${tr('off')})'}')),
          ],
          child: Container(
            width: 120,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF2563EB), Color(0xFF7C3AED)])),
                child: Text('${selEmp?['name'] ?? '?'}'.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${selEmp?['name'] ?? tr('Select')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  Text(selEmp == null ? tr('Choose') : selTrack?['tracking_enabled'] != true ? tr('Off') : selOnline ? '● ${tr('Online')}' : tr('Offline'),
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: selOnline ? AppColors.success : AppColors.muted)),
                ]),
              ),
              Icon(Icons.expand_more, size: 15, color: AppColors.muted),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      Container(
        height: 320,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border), boxShadow: softShadow()),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned.fill(child: _mapWidget(report, days)),
          Positioned(
            left: 10,
            top: 10,
            child: Column(children: [
              _iconBtn(Icons.fullscreen, 'Full screen', () => _openFull(report, days), key: const Key('lt-full')),
              const SizedBox(height: 8),
              _iconBtn(Icons.my_location, 'Recenter', () => _fit(force: true)),
            ]),
          ),
          if (loadingRoute) const Positioned(right: 12, top: 12, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          Positioned(
            left: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .95), borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)]),
              child: tab == 'live'
                  ? Text(selEmp == null ? '' : selStatus, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF334155)))
                  : const Text.rich(TextSpan(style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF334155)), children: [
                      TextSpan(text: '● ', style: TextStyle(color: Color(0xFF16A34A))),
                      TextSpan(text: 'Start  '),
                      TextSpan(text: '● ', style: TextStyle(color: Color(0xFFF59E0B))),
                      TextSpan(text: 'Stop  '),
                      TextSpan(text: '● ', style: TextStyle(color: Color(0xFF2563EB))),
                      TextSpan(text: 'Now'),
                    ])),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      if (tab != 'live')
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ChoiceChip(label: Text(tr('Day')), selected: !week, onSelected: (_) {
            setState(() => week = false);
            _loadRoute();
          }),
          ChoiceChip(label: Text(tr('7 days')), selected: week, onSelected: (_) {
            setState(() => week = true);
            _loadRoute();
          }),
          ActionChip(
            avatar: const Icon(Icons.calendar_today_outlined, size: 14),
            label: Text(date),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate: DateTime(2024), lastDate: DateTime.parse(_today()));
              if (d == null) return;
              setState(() => date = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
              _loadRoute();
            },
          ),
        ]),
      if (tab == 'live') ...[
        if (people.isEmpty) Text(tr('No employee with a login yet.'), style: TextStyle(color: AppColors.muted)),
        if (selEmp != null)
          Panel(
            child: Row(children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(shape: BoxShape.circle, color: selOnline ? const Color(0xFF3B82F6) : const Color(0xFF9CA3AF))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${selEmp['name']}${selEmp['user_id'] == me ? ' (${tr('You')})' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(selStatus, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: InkWell(
            onTap: () => goRoute(context, 'rules-by-ahsan'),
            child: Text.rich(TextSpan(style: TextStyle(fontSize: 11, color: AppColors.muted), children: [
              TextSpan(text: '${tr('Who is tracked is managed in')} '),
              TextSpan(text: 'Rules By Ahsan → Tracking', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600, decoration: TextDecoration.underline)),
            ])),
          ),
        ),
      ],
      if (tab == 'play')
        Panel(
          child: route.length < 2
              ? Text('${tr('No route for this period')}${selEmp != null ? ' (${selEmp['name']})' : ''}.', style: TextStyle(color: AppColors.muted))
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: FilledButton(key: const Key('lt-play'), style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero), onPressed: _togglePlay, child: Icon(playing ? Icons.pause : Icons.play_arrow)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(TextSpan(children: [
                          TextSpan(text: cur == null ? '—' : fmtTime(cur.t), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                          if (week && cur != null) TextSpan(text: '  ${_dayOf(cur.t).substring(5)}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ])),
                        Text('${curKmh != null ? '${curKmh.round()} km/h' : '—'} · ${fmtTime(route.first.t)} → ${fmtTime(route.last.t)}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                      ]),
                    ),
                  ]),
                  Slider(
                    value: idx.floorToDouble().clamp(0, (route.length - 1).toDouble()),
                    min: 0,
                    max: (route.length - 1).toDouble(),
                    onChanged: (v) => setState(() {
                      _stopPlay();
                      idx = v;
                    }),
                  ),
                  Row(children: [
                    for (final s in const [1, 2, 4, 8])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: factor == s
                              ? FilledButton(onPressed: () => setState(() => factor = s), child: Text('${s}x'))
                              : OutlinedButton(onPressed: () => setState(() => factor = s), child: Text('${s}x')),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 6),
                  Text.rich(TextSpan(style: TextStyle(fontSize: 11, color: AppColors.muted), children: [
                    const TextSpan(text: '● ', style: TextStyle(color: Color(0xFFF59E0B))),
                    TextSpan(text: '= ${tr('stopped 1 min or more')}'),
                  ])),
                ]),
        ),
      if (tab == 'report')
        route.isEmpty
            ? Text(tr('No data for this period.'), style: TextStyle(color: AppColors.muted))
            : Column(children: [
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: 2.2,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  children: [
                    for (final (l, v, u) in [
                      ('Total Distance', report.distanceKm.toStringAsFixed(1), 'km'),
                      ('Max Speed', '${report.maxKmh.round()}', 'km/h'),
                      ('Average Speed', '${report.avgKmh.round()}', 'km/h'),
                      ('Points', '${report.points}', ''),
                      ('Moving', fmtDur(report.movingSec), ''),
                      ('Stopped', fmtDur(report.stoppedSec), ''),
                    ])
                      Panel(
                        margin: EdgeInsets.zero,
                        padding: const EdgeInsets.all(10),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text(tr(l), style: TextStyle(fontSize: 10, color: AppColors.muted)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text.rich(TextSpan(children: [
                              TextSpan(text: v, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                              if (u.isNotEmpty) TextSpan(text: ' $u', style: const TextStyle(fontSize: 11)),
                            ])),
                          ),
                        ]),
                      ),
                  ],
                ),
                if (week && days.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final x in days)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: AppColors.border)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 8, height: 8, decoration: BoxDecoration(color: x.color, shape: BoxShape.circle)),
                            const SizedBox(width: 4),
                            Text('${x.d.substring(5)} · ${analyze(x.pts).distanceKm.toStringAsFixed(1)} km', style: const TextStyle(fontSize: 12)),
                          ]),
                        ),
                    ]),
                  ),
              ]),
      if (tab == 'maps')
        Panel(
          padding: EdgeInsets.zero,
          child: route.isEmpty
              ? Padding(padding: const EdgeInsets.all(12), child: Text(tr('No route for this period.'), style: TextStyle(color: AppColors.muted)))
              : Column(children: [
                  _timeline(const Color(0xFF16A34A), 'Start', fmtTime(route.first.t), week ? _dayOf(route.first.t).substring(5) : ''),
                  for (final (i, s) in report.stops.indexed) _timeline(const Color(0xFFF59E0B), '${tr('Stop')} ${i + 1}', fmtTime(s.start), '${tr('stopped')} ${fmtDur(s.seconds)}'),
                  _timeline(const Color(0xFF2563EB), date == _today() ? 'Now' : 'End', fmtTime(route.last.t), '', last: true),
                ]),
        ),
    ]);
  }

  Widget _timeline(Color c, String title, String time, String note, {bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 12),
          Expanded(child: Text(tr(title), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
          Text(note, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(width: 8),
          Text(time, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        ]),
      );

  Future<void> _openFull(TrackReport report, List<({String d, List<Pt> pts, Color color})> days) async {
    final online = people.where((e) => _online(tracks['${e['user_id']}'])).length;
    final tracked = people.where((e) => tracks['${e['user_id']}']?['tracking_enabled'] == true).length;
    final selEmp = people.where((e) => e['user_id'] == sel).firstOrNull;
    final fm = MapController();
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) => Scaffold(
        body: Stack(children: [
          Positioned.fill(child: _mapWidget(report, days, ctrl: fm)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)]),
                      child: Text('${selEmp?['name'] ?? 'Live'} · ${tr({'live': 'Live Now', 'play': 'Route Play', 'report': 'Travel Report', 'maps': 'Maps'}[tab]!)}${tab != 'live' ? ' · ${week ? '7 days' : date}' : ''}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF1E293B))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(borderRadius: BorderRadius.circular(16), onTap: () => Navigator.pop(ctx), child: const SizedBox(width: 44, height: 44, child: Icon(Icons.close, color: Colors.white))),
                  ),
                ]),
                const Spacer(),
                Align(alignment: Alignment.centerLeft, child: _iconBtn(Icons.my_location, 'Recenter', () => _fitOn(fm))),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)]),
                  child: DefaultTextStyle(
                    style: const TextStyle(color: Color(0xFF1E293B), fontSize: 12),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      if (tab == 'live') ...[
                        _stat('Online', '$online'),
                        _stat('Tracked', '$tracked'),
                      ] else ...[
                        _stat('Distance', '${report.distanceKm.toStringAsFixed(1)} km'),
                        _stat('Stops', '${report.stops.length}'),
                        _stat('Start', route.isEmpty ? '—' : fmtTime(route.first.t)),
                        _stat('End', route.isEmpty ? '—' : fmtTime(route.last.t)),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    ));
    if (mounted) setState(() {});
  }

  Widget _stat(String l, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(l), style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
        Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
      ]);
}
