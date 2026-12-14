import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/i18n.dart';
import '../core/log.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/track_places.dart';
import '../core/track_report.dart';
import '../ui/widgets.dart';
import 'shell.dart' show goRoute;
import 'track_map.dart';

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

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _niceDay(String d) => '${int.parse(d.substring(8))} ${_months[int.parse(d.substring(5, 7)) - 1]}';

String _ago(String? t) {
  if (t == null) return tr('never');
  final m = DateTime.now().difference(DateTime.parse(t)).inMinutes;
  if (m < 1) return tr('just now');
  if (m < 60) return '$m ${tr('min ago')}';
  if (m < 1440) return '${m ~/ 60} h ${m % 60} ${tr('min ago')}';
  return '${_niceDay(_dayOf(DateTime.parse(t)))} ${fmtTime(DateTime.parse(t))}';
}

const _onlineMs = 3 * 60000;
const _routeColor = Color(0xFF4A3F5C);
const _driveColor = Color(0xFFE8913A);
const _gapColor = Color(0xFF94A3B8);
const _dayColors = [Color(0xFFE8913A), Color(0xFF2563EB), Color(0xFF9333EA), Color(0xFF0891B2), Color(0xFFDB2777), Color(0xFF65A30D), Color(0xFFCA8A04)];

class LiveTrackingScreen extends StatefulWidget {
  const LiveTrackingScreen({super.key});
  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

/// One day of the report (7-day view has up to seven).
class _Day {
  final String d;
  final TrackReport r;
  final Color color;
  _Day(this.d, this.r, this.color);
}

/// The trip that ended at a STOP: from where the previous stop ended (or the day's first fix) to arrival.
class _Trip {
  final String key, day;
  final int n; // number of the stop it ends at
  final List<Pt> pts;
  final int a, b; // indexes into pts
  final bool gap; // part of it had no signal
  final double km, sec;
  final Stop? from;
  final Stop to;
  _Trip(this.key, this.day, this.n, this.pts, this.a, this.b, this.gap, this.km, this.sec, this.from, this.to);
}

/// Colours of selected trips, in the order they were picked.
const _selColors = [Color(0xFF2563EB), Color(0xFF9333EA), Color(0xFF0D9488), Color(0xFFDB2777), Color(0xFF65A30D)];
const _selColorNames = ['Blue', 'Purple', 'Teal', 'Pink', 'Green'];

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  final mapCtl = TrackMapController();
  final _scroll = ScrollController();
  final _rev = ValueNotifier<int>(0); // bumps after each build so the full-screen map follows
  List<String> selTrips = []; // Report: picked trips (keys of _trips), each drawn in its own colour
  final Map<String, double> prog = {}; // how much of each picked trip is drawn (0..1)
  Map<String, _Trip> _trips = {};
  Timer? _drawT;
  bool showNames = true; // named places on the map
  Map<String, int> weekVisits = {};
  List<(double, double, int)> weekSpots = [];
  bool mapReady = false;
  String tab = 'live';
  String? sel;
  String date = _today();
  bool week = false;
  List<Map<String, dynamic>> people = [];
  Map<String, Map<String, dynamic>> tracks = {};
  List<Pt> route = [];
  List<Pt> todayRoute = [];
  bool loadingRoute = false;
  Timer? _poll, _play;
  double idx = 0;
  bool playing = false;
  int factor = 1;
  String _fitKey = '';
  String? err;
  int _tick = 0;

  // Cached analysis (recomputed only when the route changes).
  List<Pt>? _anFor;
  List<_Day> _days = [];
  TrackReport? _all;
  List<Pt>? _todayFor;
  TrackReport? _todayReport;

  @override
  void initState() {
    super.initState();
    PlaceNames.instance.addListener(_refresh);
    PlaceNames.instance.loadPlaces();
    SharedPreferences.getInstance().then((p) {
      final v = p.getBool('lt_show_names');
      if (v != null && mounted) setState(() => showNames = v);
    });
    _loadPeople();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      _tick++;
      _loadTracks();
      if (tab == 'live' && _tick % 4 == 0) _loadToday();
      if (tab == 'report' && (week || date == _today())) _loadRoute();
    });
  }

  @override
  void dispose() {
    PlaceNames.instance.removeListener(_refresh);
    _poll?.cancel();
    _play?.cancel();
    _drawT?.cancel();
    _scroll.dispose();
    _rev.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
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
      _loadToday();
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
      logError('live_tracking_screen:tracks', e, st);
    }
  }

  Future<List<Pt>> _fetch(String user, String fromDay, int days) async {
    final day0 = DateTime.parse('${fromDay}T00:00:00+03:00');
    final from = day0.toUtc().toIso8601String();
    final to = day0.add(Duration(days: days)).toUtc().toIso8601String();
    final all = <Pt>[];
    for (var page = 0; page < 40; page++) {
      final d = await db.from('emp_locations').select('lat,lng,speed,accuracy,recorded_at').eq('user_id', user).gte('recorded_at', from).lt('recorded_at', to).order('recorded_at').range(page * 1000, page * 1000 + 999);
      for (final x in d) {
        all.add(Pt((x['lat'] as num).toDouble(), (x['lng'] as num).toDouble(), DateTime.parse('${x['recorded_at']}'), (x['speed'] as num?)?.toDouble(), (x['accuracy'] as num?)?.toDouble()));
      }
      if (d.length < 1000) break;
    }
    return all;
  }

  Future<void> _loadToday() async {
    final u = sel;
    if (u == null) return;
    try {
      final pts = await _fetch(u, _today(), 1);
      if (!mounted || sel != u) return;
      setState(() => todayRoute = pts);
    } catch (e, st) {
      logError('live_tracking_screen:today', e, st);
    }
  }

  Future<void> _loadRoute() async {
    final u = sel;
    if (u == null) return;
    setState(() => loadingRoute = true);
    var all = <Pt>[];
    try {
      final start = week ? _dayOf(DateTime.parse('${date}T12:00:00+03:00').subtract(const Duration(days: 6))) : date;
      all = await _fetch(u, start, week ? 7 : 1);
    } catch (e) {
      toastError(e);
    }
    if (!mounted || sel != u) return;
    setState(() {
      route = all;
      loadingRoute = false;
    });
    _fit();
  }

  void _setTab(String t) {
    _stopPlay();
    selTrips = [];
    setState(() {
      tab = t;
      idx = 0;
    });
    mapCtl.select(null);
    if (t == 'maps') _loadWeek();
    if (t == 'report' || t == 'play') {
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

  void _clearSel() {
    _drawT?.cancel();
    selTrips = [];
    prog.clear();
  }

  /// Pick or drop a trip; a new pick is drawn from its start in about a second.
  void _toggleTrip(String key) {
    setState(() {
      if (selTrips.contains(key)) {
        selTrips.remove(key);
      } else {
        selTrips.add(key);
        prog[key] = 0;
      }
    });
    _drawT?.cancel();
    _drawT = Timer.periodic(const Duration(milliseconds: 40), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      var busy = false;
      setState(() {
        for (final k in selTrips) {
          final v = prog[k] ?? 1;
          if (v < 1) {
            prog[k] = math.min(1, v + .04);
            busy = true;
          }
        }
      });
      if (!busy) t.cancel();
    });
    final pts = [
      for (final k in selTrips)
        if (_trips[k] case final tr?) ...[for (final p in tr.pts.sublist(tr.a, tr.b + 1)) (p.lat, p.lng)],
    ];
    if (pts.isNotEmpty) {
      mapCtl.fit(pts);
    } else {
      _fit(force: true);
    }
  }

  /// "Live location" button: the selected person's last position, from any tab.
  void _recenter([TrackMapController? ctl]) {
    final t = sel == null ? null : tracks[sel];
    final lat = (t?['last_lat'] as num?)?.toDouble(), lng = (t?['last_lng'] as num?)?.toDouble();
    if (lat != null && lng != null) {
      (ctl ?? mapCtl).moveTo(lat, lng, zoom: 16);
    } else if (ctl != null) {
      ctl.fit(_boundsPoints());
    } else {
      _fit(force: true);
    }
  }

  void _togglePlay() {
    if (playing) {
      setState(_stopPlay);
      return;
    }
    final pts = _all?.pts ?? const <Pt>[];
    if (pts.length < 2) return;
    if (idx >= pts.length - 1) idx = 0;
    playing = true;
    _play = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final rate = math.max(6, pts.length / 40) * factor;
      setState(() {
        idx += rate * 0.1;
        if (idx >= pts.length - 1) {
          idx = (pts.length - 1).toDouble();
          _stopPlay();
        }
      });
      final p = pts[idx.floor()];
      mapCtl.moveTo(p.lat, p.lng);
    });
    setState(() {});
  }

  void _analyze() {
    if (!identical(_anFor, route)) {
      _anFor = route;
      _all = analyze(route);
      final grouped = <String, List<Pt>>{};
      for (final p in route) {
        grouped.putIfAbsent(_dayOf(p.t), () => []).add(p);
      }
      final keys = grouped.keys.toList()..sort();
      _days = [for (final (i, k) in keys.indexed) _Day(k, keys.length == 1 ? _all! : analyze(grouped[k]!), _dayColors[i % _dayColors.length])];
      _trips = {};
      for (final day in _days) {
        final evs = day.r.events;
        Stop? prev;
        var since = 0; // first event index after the previous stop
        for (var i = 0; i < evs.length; i++) {
          final ev = evs[i];
          if (ev is! StopEvent) continue;
          final a = prev?.to ?? 0, b = ev.stop.from;
          if (b > a) {
            final between = evs.sublist(since, i);
            final drives = between.whereType<DriveEvent>();
            final key = '${day.d}|${ev.n}';
            _trips[key] = _Trip(key, day.d, ev.n, day.r.pts, a, b, between.any((e) => e is GapEvent), drives.fold(0.0, (x, d) => x + d.km),
                drives.fold(0.0, (x, d) => x + d.end.difference(d.start).inSeconds), prev, ev.stop);
          }
          prev = ev.stop;
          since = i + 1;
        }
      }
      selTrips = [for (final k in selTrips) if (_trips.containsKey(k)) k];
    }
    if (!identical(_todayFor, todayRoute)) {
      _todayFor = todayRoute;
      _todayReport = analyze(todayRoute);
    }
  }

  List<(double, double)> _boundsPoints() {
    if (tab == 'live') {
      return [
        for (final e in people)
          if (tracks['${e['user_id']}'] case final t? when t['tracking_enabled'] == true && t['last_lat'] != null && t['last_lng'] != null)
            ((t['last_lat'] as num).toDouble(), (t['last_lng'] as num).toDouble()),
      ];
    }
    if (tab == 'maps') return [for (final p in PlaceNames.instance.places) (p.lat, p.lng)];
    return [for (final p in _all?.pts ?? const <Pt>[]) (p.lat, p.lng)];
  }

  void _fit({bool force = false}) {
    if (!mapReady || (selTrips.isNotEmpty && !force)) return;
    _analyze();
    final key = '$tab|$sel|$date|$week|${route.length}';
    if (!force && _fitKey == key) return;
    final pts = _boundsPoints();
    if (pts.isEmpty) return;
    _fitKey = key;
    mapCtl.fit(pts);
  }

  bool _online(Map? t) => t?['tracking_enabled'] == true && t?['last_at'] != null && DateTime.now().difference(DateTime.parse('${t!['last_at']}')).inMilliseconds < _onlineMs;

  String _placeName(double lat, double lng) => PlaceNames.instance.label(lat, lng).title;

  // ---------------------------------------------------------------- map data
  /// Named places as circles (all tabs, when the names switch is on); Places tab adds often-visited unnamed spots.
  List<TCircle> _circles() => [
        if (showNames || tab == 'maps')
          for (final p in PlaceNames.instance.places) TCircle('c-${p.id}', p.lat, p.lng, p.radius.toDouble(), _routeColor),
        if (tab == 'maps')
          for (final x in weekSpots) TCircle('cw-${x.$1}-${x.$2}', x.$1, x.$2, 40, _driveColor),
      ];

  void _placeMarks(List<TMark> marks) {
    if (!showNames && tab != 'maps') return;
    for (final p in PlaceNames.instance.places) {
      // Label just above the circle (1° latitude ≈ 111 km).
      marks.add(TMark('pl-${p.id}', p.lat + p.radius / 111320, p.lng, MarkKind.place,
          label: '${p.icon} ${p.name}', short: p.icon, title: '${p.icon} ${p.name}', body: '${tr('Radius')} ${p.radius} m'));
    }
    if (tab == 'maps') {
      for (final x in weekSpots) {
        marks.add(TMark('ws-${x.$1}-${x.$2}', x.$1 + 40 / 111320, x.$2, MarkKind.place,
            label: '${tr('No name')} · ${x.$3} ${tr('stops')}', short: '❓', title: _placeName(x.$1, x.$2), body: '${x.$3} ${tr('stops')} · ${tr('last 7 days')}', color: _driveColor));
      }
    }
  }

  (List<TMark>, List<TLine>) _mapData() {
    final marks = <TMark>[];
    final lines = <TLine>[];
    final me = AppSession.instance.user?.id;
    _placeMarks(marks);
    if (tab == 'live') {
      for (final e in people) {
        final t = tracks['${e['user_id']}'];
        if (t == null || t['tracking_enabled'] != true || t['last_lat'] == null || t['last_lng'] == null) continue;
        final on = _online(t);
        final at = t['last_at'] != null ? fmtTime(DateTime.parse('${t['last_at']}')) : '';
        final kmh = t['last_speed'] != null ? (t['last_speed'] as num) * 3.6 : null;
        final lat = (t['last_lat'] as num).toDouble(), lng = (t['last_lng'] as num).toDouble();
        marks.add(TMark(
          'p-${e['user_id']}',
          lat,
          lng,
          on ? MarkKind.person : MarkKind.personOff,
          label: '${e['name']}${at.isNotEmpty ? ' · $at' : ''}',
          title: '${e['name']}${e['user_id'] == me ? ' (${tr('You')})' : ''}',
          body: '${on ? (kmh != null && kmh > 3 ? '${tr('Moving')} · ${kmh.round()} km/h' : tr('Stopped')) : '${tr('Offline')} · ${_ago(t['last_at']?.toString())}'}\n${_hereText(lat, lng)}',
        ));
      }
      return (marks, lines);
    }
    if (tab == 'maps') return (marks, lines);

    final multi = _days.length > 1;
    final picked = tab == 'report' && selTrips.isNotEmpty;
    for (final day in _days) {
      final r = day.r;
      final col = (multi ? day.color : _driveColor).withValues(alpha: picked ? .3 : 1);
      final prefix = multi ? '${_niceDay(day.d)} · ' : '';
      for (final ev in r.events) {
        if (ev is DriveEvent) {
          lines.add(TLine('d-${day.d}-${ev.from}', [for (final p in r.pts.sublist(ev.from, ev.to + 1)) (p.lat, p.lng)], tab == 'play' ? _gapColor : col, width: picked ? 4 : 5));
        } else if (ev is GapEvent) {
          final a = r.pts[ev.before], b = r.pts[ev.after];
          lines.add(TLine('g-${day.d}-${ev.before}', [(a.lat, a.lng), (b.lat, b.lng)], _gapColor.withValues(alpha: picked ? .4 : 1), width: 3, dashed: true));
        }
      }
      // One STOP sign per spot; numbers of every visit on it ("1, 6").
      final groups = <(Stop, List<int>)>[];
      for (final ev in r.events.whereType<StopEvent>()) {
        final g = groups.where((x) => meters(x.$1.lat, x.$1.lng, ev.stop.lat, ev.stop.lng) < 40).firstOrNull;
        if (g == null) {
          groups.add((ev.stop, [ev.n]));
        } else {
          g.$2.add(ev.n);
        }
      }
      for (final (s, ns) in groups) {
        final visits = [for (final ev in r.events.whereType<StopEvent>()) if (ns.contains(ev.n)) ev];
        marks.add(TMark('s-${day.d}-${ns.first}', s.lat, s.lng, MarkKind.stop, n: ns.join(', '),
            title: '$prefix${tr('Stop')} ${ns.join(', ')} · ${_placeName(s.lat, s.lng)}',
            body: [
              for (final v in visits)
                '${v.n}. ${fmtTime(v.stop.start)} → ${day.d == _today() && v == r.events.last && DateTime.now().difference(v.stop.end).inMinutes < 5 ? tr('now') : fmtTime(v.stop.end)} · ${fmtDur(v.stop.seconds)}',
            ].join('\n')));
      }
      for (final (i, ev) in r.events.indexed) {
        if (ev is! DriveEvent) continue;
        final prev = i > 0 ? r.events[i - 1] : null;
        final from = prev is StopEvent ? prev.stop : null;
        final name = from != null ? _placeName(from.lat, from.lng) : _placeName(ev.startLat, ev.startLng);
        marks.add(TMark('st-${day.d}-${ev.from}', from?.lat ?? ev.startLat, from?.lng ?? ev.startLng, MarkKind.start, beside: from != null,
            title: '$prefix${tr('Start')} · $name',
            body: '${tr('Started at')} ${fmtTime(ev.start)}\n${tr('Drove')} ${ev.km.toStringAsFixed(1)} km · ${fmtDur(ev.end.difference(ev.start).inSeconds.toDouble())}'));
      }
    }
    if (tab == 'report') {
      for (final (i, k) in selTrips.indexed) {
        final t = _trips[k];
        if (t == null) continue;
        final c = _selColors[i % _selColors.length];
        final all = [for (final p in t.pts.sublist(t.a, t.b + 1)) (p.lat, p.lng)];
        lines.add(TLine('selbg-$k', all, c.withValues(alpha: .18), width: 11));
        lines.add(TLine('sel-$k', _part(all, prog[k] ?? 1), c, width: 6, dashed: t.gap && all.length <= 3));
        final mid = _part(all, .5).last;
        marks.add(TMark('num-$k', mid.$1, mid.$2, MarkKind.num, n: '${t.n}', color: c,
            title: '${t.n}. ${t.from != null ? _placeName(t.from!.lat, t.from!.lng) : tr('Day start')} → ${_placeName(t.to.lat, t.to.lng)}',
            body: t.gap ? tr('No signal for part of this trip') : '${fmtDur(t.sec)} · ${t.km.toStringAsFixed(1)} km'));
      }
    }
    final pts = _all?.pts ?? const <Pt>[];
    if (tab == 'play' && pts.isNotEmpty) {
      final i = math.min(idx.floor(), pts.length - 1);
      lines.add(TLine('played', [for (final p in pts.take(i + 1)) (p.lat, p.lng)], _routeColor, width: 6));
      marks.add(TMark('playhead', pts[i].lat, pts[i].lng, MarkKind.playhead));
    }
    return (marks, lines);
  }

  /// First [t] (0..1) of a line, by length.
  List<(double, double)> _part(List<(double, double)> pts, double t) {
    if (t >= 1 || pts.length < 2) return pts;
    final seg = <double>[];
    var tot = 0.0;
    for (var i = 1; i < pts.length; i++) {
      final d = meters(pts[i - 1].$1, pts[i - 1].$2, pts[i].$1, pts[i].$2);
      seg.add(d);
      tot += d;
    }
    var want = tot * math.max(0, t);
    final out = [pts.first];
    for (var i = 1; i < pts.length; i++) {
      if (want >= seg[i - 1]) {
        out.add(pts[i]);
        want -= seg[i - 1];
        continue;
      }
      final f = seg[i - 1] == 0 ? 0.0 : want / seg[i - 1];
      out.add((pts[i - 1].$1 + (pts[i].$1 - pts[i - 1].$1) * f, pts[i - 1].$2 + (pts[i].$2 - pts[i - 1].$2) * f));
      break;
    }
    return out;
  }

  /// "🏪 Azzouz-এ আছে" style text for a live position inside a named place, else the area.
  String _hereText(double lat, double lng) {
    final p = PlaceNames.instance.placeAt(lat, lng);
    return p != null ? '${p.icon} ${p.name} · ${tr('here')}' : _placeName(lat, lng);
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Admin only.');
    if (err != null && people.isEmpty) return ErrorView(err!, onRetry: _loadPeople);
    _analyze();
    final (marks, lines) = _mapData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _rev.value++;
    });

    // Person, tabs, dates and the map stay put; only the lists below the map scroll,
    // so a tapped timeline card and its trip on the map are seen together.
    final h = MediaQuery.sizeOf(context).height;
    final mapH = (tab == 'live' || tab == 'play' ? h * .40 : h * .32).clamp(220.0, 420.0);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: Column(children: [
          if (tab != 'maps') _personCard(),
          if (tab != 'maps') const SizedBox(height: 10),
          _tabs(),
          if (tab == 'report' || tab == 'play') ...[const SizedBox(height: 10), _dateRow()],
        ]),
      ),
      Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 0), child: SizedBox(height: mapH, child: _mapBox(marks, lines))),
      if (tab == 'report') Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 0), child: _selBar()),
      Expanded(
        child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(14, 8, 14, 28), children: [
          if (tab == 'live') ..._liveBelow(),
          if (tab == 'report') ..._reportTop(),
          if (tab == 'report') ..._reportBelow(),
          if (tab == 'maps') ..._placesBelow(),
        ]),
      ),
    ]);
  }

  Widget _namesSwitch(VoidCallback after) => Material(
        color: Colors.white.withValues(alpha: .94),
        borderRadius: BorderRadius.circular(11),
        elevation: 2,
        shadowColor: Colors.black26,
        child: InkWell(
          key: const Key('lt-names'),
          borderRadius: BorderRadius.circular(11),
          onTap: () {
            setState(() => showNames = !showNames);
            SharedPreferences.getInstance().then((p) => p.setBool('lt_show_names', showNames));
            after();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Place names'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF2B2433))),
              const SizedBox(width: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 30,
                height: 17,
                padding: const EdgeInsets.all(2),
                alignment: showNames ? Alignment.centerRight : Alignment.centerLeft,
                decoration: BoxDecoration(color: showNames ? AppColors.primary : const Color(0xFF9CA3AF), borderRadius: BorderRadius.circular(9)),
                child: Container(width: 13, height: 13, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              ),
            ]),
          ),
        ),
      );

  Widget _mapBox(List<TMark> marks, List<TLine> lines) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border), boxShadow: softShadow()),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned.fill(
            child: TrackMap(
              marks: marks,
              lines: lines,
              circles: _circles(),
              controller: mapCtl,
              onLongPress: tab == 'maps' ? (lat, lng) => _editPlace(lat: lat, lng: lng) : null,
              onReady: () {
                mapReady = true;
                _fit(force: true);
              },
            ),
          ),
          Positioned(
            left: 10,
            top: 10,
            child: Column(children: [
              _iconBtn(Icons.fullscreen, 'Full screen', () => _openFull(), key: const Key('lt-full')),
              const SizedBox(height: 8),
              _iconBtn(Icons.my_location, 'Live location', () => _recenter(), key: const Key('lt-recenter')),
            ]),
          ),
          if (tab != 'maps') Positioned(right: 10, top: 10, child: _namesSwitch(() {})),
          if (loadingRoute) const Positioned(right: 16, top: 50, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          if (tab == 'live') Positioned(left: 10, right: 10, bottom: 10, child: _liveSheet()),
          if (tab == 'report' && selTrips.isEmpty) Positioned(left: 10, bottom: 10, child: _legend()),
          if (tab == 'play') Positioned(left: 10, right: 10, bottom: 10, child: _playCard()),
          if (tab == 'maps')
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: _glass(Text(tr('Long-press on the map to add a place here.'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF334155)))),
            ),
        ]),
      );

  /// Picked trips as coloured chips under the map (✕ drops one), or a hint.
  Widget _selBar() {
    if (selTrips.isEmpty) {
      return Text(tr('Tap a card: the trip to that place is drawn on the map. You can pick several.'), style: TextStyle(fontSize: 11.5, color: AppColors.muted));
    }
    return SizedBox(
      height: 34,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        ActionChip(
          key: const Key('lt-sel-clear'),
          label: Text(tr('Clear all'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          visualDensity: VisualDensity.compact,
          onPressed: () {
            setState(_clearSel);
            _fit(force: true);
          },
        ),
        for (final (i, k) in selTrips.indexed)
          if (_trips[k] case final t?)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: InputChip(
                visualDensity: VisualDensity.compact,
                side: BorderSide(color: _selColors[i % _selColors.length], width: 1.5),
                backgroundColor: AppColors.card,
                avatar: CircleAvatar(radius: 6, backgroundColor: _selColors[i % _selColors.length]),
                label: Text('${t.n} → ${PlaceNames.instance.label(t.to.lat, t.to.lng).title}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                onDeleted: () => _toggleTrip(k),
                onPressed: () => mapCtl.fit([for (final p in t.pts.sublist(t.a, t.b + 1)) (p.lat, p.lng)]),
              ),
            ),
      ]),
    );
  }

  Widget _glass(Widget child, {EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9)}) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .95),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 18, spreadRadius: -6, offset: Offset(0, 6))],
        ),
        child: child,
      );

  Widget _iconBtn(IconData i, String tip, VoidCallback onTap, {Key? key}) => Material(
        key: key,
        color: Colors.white.withValues(alpha: .94),
        elevation: 2,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Tooltip(message: tr(tip), child: SizedBox(width: 38, height: 38, child: Icon(i, size: 19, color: const Color(0xFF334155)))),
        ),
      );

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
      );

  Widget _stat(String label, String value, {String unit = '', Color? bg}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(color: bg ?? AppColors.soft, borderRadius: BorderRadius.circular(12), border: bg == null ? null : Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w500)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.foreground)),
              if (unit.isNotEmpty) TextSpan(text: ' $unit', style: TextStyle(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w500)),
            ])),
          ),
        ]),
      );

  // ---------------------------------------------------------------- header parts
  Widget _personCard() {
    final me = AppSession.instance.user?.id;
    final selEmp = people.where((e) => e['user_id'] == sel).firstOrNull;
    final t = sel == null ? null : tracks[sel];
    final on = _online(t);
    final status = selEmp == null
        ? tr('Choose a person')
        : t?['tracking_enabled'] != true
            ? tr('Tracking off')
            : on
                ? '${tr('Online')} · ${tr('updated')} ${fmtTime(DateTime.parse('${t!['last_at']}'))}'
                : '${tr('Offline')} · ${_ago(t?['last_at']?.toString())}';
    final name = '${selEmp?['name'] ?? tr('Select')}';
    return PopupMenuButton<String>(
      key: const Key('lt-person'),
      position: PopupMenuPosition.under,
      onSelected: (v) {
        _stopPlay();
        setState(() {
          sel = v;
          idx = 0;
          todayRoute = [];
        });
        mapCtl.select(null);
        _clearSel();
        _loadToday();
        if (tab == 'report' || tab == 'play') _loadRoute();
      },
      itemBuilder: (_) => [
        for (final e in people)
          PopupMenuItem(value: '${e['user_id']}', child: Text('${e['name']}${e['user_id'] == me ? ' (${tr('You')})' : ''}${tracks['${e['user_id']}']?['tracking_enabled'] == true ? '' : ' (${tr('off')})'}')),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: LinearGradient(colors: [AppColors.primary, AppColors.primaryGlow], begin: Alignment.topLeft, end: Alignment.bottomRight)),
              child: Text(name.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
            ),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(width: 12, height: 12, decoration: BoxDecoration(shape: BoxShape.circle, color: on ? AppColors.success : const Color(0xFF9CA3AF), border: Border.all(color: AppColors.card, width: 2))),
            ),
          ]),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$name${selEmp?['user_id'] == me && selEmp != null ? ' (${tr('You')})' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 1),
              Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: on ? AppColors.success : AppColors.muted, fontWeight: FontWeight.w500)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Change'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.muted)),
              Icon(Icons.expand_more, size: 15, color: AppColors.muted),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _tabs() {
    Widget b(String k, String label, IconData icon) {
      final on = tab == k;
      return Expanded(
        child: GestureDetector(
          key: Key('lt-tab-$k'),
          onTap: () => _setTab(k),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 38,
            decoration: BoxDecoration(color: on ? AppColors.card : Colors.transparent, borderRadius: BorderRadius.circular(11), boxShadow: on ? softShadow() : null),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 15, color: on ? AppColors.primaryGlow : AppColors.muted),
              const SizedBox(width: 4),
              Flexible(child: Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: on ? AppColors.foreground : AppColors.muted))),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        b('live', 'Live', Icons.sensors),
        b('play', 'Play', Icons.play_arrow_rounded),
        b('report', 'Report', Icons.bar_chart_rounded),
        b('maps', 'Places', Icons.place_outlined),
      ]),
    );
  }

  Widget _dateRow() {
    Widget seg(String label, bool on, VoidCallback tap) => GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(color: on ? AppColors.primary : AppColors.card, borderRadius: BorderRadius.circular(11), border: Border.all(color: on ? AppColors.primary : AppColors.border)),
            child: Text(tr(label), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: on ? Colors.white : AppColors.muted)),
          ),
        );
    final label = week ? '${_niceDay(_dayOf(DateTime.parse('${date}T12:00:00+03:00').subtract(const Duration(days: 6))))} – ${_niceDay(date)}' : (date == _today() ? '${tr('Today')} · ${_niceDay(date)}' : _niceDay(date));
    return Row(children: [
      seg('Day', !week, () {
        setState(() => week = false);
        _clearSel();
        _loadRoute();
      }),
      const SizedBox(width: 6),
      seg('7 days', week, () {
        setState(() => week = true);
        _clearSel();
        _loadRoute();
      }),
      const Spacer(),
      InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate: DateTime(2024), lastDate: DateTime.parse(_today()));
          if (d == null) return;
          setState(() => date = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
          _clearSel();
        _loadRoute();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(11), border: Border.all(color: AppColors.border)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.calendar_today_outlined, size: 14, color: AppColors.muted),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            Icon(Icons.expand_more, size: 15, color: AppColors.muted),
          ]),
        ),
      ),
    ]);
  }

  // ---------------------------------------------------------------- live
  Widget _liveSheet() {
    final t = sel == null ? null : tracks[sel];
    if (t == null || t['tracking_enabled'] != true) {
      return _glass(Text(sel == null ? tr('No employee with a login yet.') : tr('Tracking is off for this person.'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155))));
    }
    final on = _online(t);
    final kmh = t['last_speed'] != null ? (t['last_speed'] as num) * 3.6 : null;
    final moving = kmh != null && kmh > 3;
    final r = _todayReport;
    final lat = (t['last_lat'] as num?)?.toDouble(), lng = (t['last_lng'] as num?)?.toDouble();
    return _glass(
      padding: const EdgeInsets.all(11),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (on) _chip(moving ? '● ${tr('Moving')}' : '● ${tr('Stopped')}', moving ? const Color(0xFFDCFCE7) : AppColors.accent, moving ? const Color(0xFF15803D) : AppColors.accentFg),
          if (on) const SizedBox(width: 6),
          _chip(on ? tr('Online') : tr('Offline'), on ? const Color(0x1A16A34A) : const Color(0xFFF1F5F9), on ? const Color(0xFF15803D) : const Color(0xFF64748B)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(lat == null ? '' : _hereText(lat, lng!), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w500)),
          ),
        ]),
        const SizedBox(height: 9),
        Row(children: [
          Expanded(child: _stat('Speed', on && kmh != null ? '${kmh.round()}' : '—', unit: 'km/h')),
          const SizedBox(width: 7),
          Expanded(child: _stat('Today', r == null ? '—' : r.distanceKm.toStringAsFixed(1), unit: 'km')),
          const SizedBox(width: 7),
          Expanded(child: _stat('Stops', r == null ? '—' : '${r.stops.length}')),
          const SizedBox(width: 7),
          Expanded(child: _stat('Last fix', t['last_at'] == null ? '—' : fmtTime(DateTime.parse('${t['last_at']}')))),
        ]),
      ]),
    );
  }

  List<Widget> _liveBelow() {
    final online = people.where((e) => _online(tracks['${e['user_id']}'])).length;
    final tracked = people.where((e) => tracks['${e['user_id']}']?['tracking_enabled'] == true).length;
    return [
      const SizedBox(height: 10),
      Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: online > 0 ? AppColors.success : const Color(0xFF9CA3AF), shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text('$online ${tr('of')} $tracked ${tr('online')}', style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
        const Spacer(),
        InkWell(
          onTap: () => goRoute(context, 'rules-by-ahsan'),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text.rich(TextSpan(style: TextStyle(fontSize: 11.5, color: AppColors.muted), children: [
              TextSpan(text: '${tr('Who is tracked')}: '),
              TextSpan(text: '${tr('Rules')} → ${tr('Tracking')}', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
            ])),
          ),
        ),
      ]),
    ];
  }

  // ---------------------------------------------------------------- play
  Widget _playCard() {
    final pts = _all?.pts ?? const <Pt>[];
    if (pts.length < 2) {
      return _glass(Text(loadingRoute ? tr('Loading…') : tr('No route for this period.'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155))));
    }
    final i = math.min(idx.floor(), pts.length - 1);
    final cur = pts[i];
    final kmh = pointKmh(pts, i);
    return _glass(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 6),
      Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          SizedBox(
            width: 44,
            height: 44,
            child: FilledButton(
              key: const Key('lt-play'),
              style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), padding: EdgeInsets.zero),
              onPressed: _togglePlay,
              child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(fmtTime(cur.t), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                if (week) Text('  ${_niceDay(_dayOf(cur.t))}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                const Spacer(),
                Text(kmh != null ? '${kmh.round()} km/h' : '—', style: TextStyle(fontSize: 11.5, color: AppColors.muted, fontWeight: FontWeight.w600)),
              ]),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(trackHeight: 5, overlayShape: SliderComponentShape.noOverlay, activeTrackColor: AppColors.primaryGlow, thumbColor: AppColors.primaryGlow),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Slider(
                    value: idx.floorToDouble().clamp(0, (pts.length - 1).toDouble()),
                    min: 0,
                    max: (pts.length - 1).toDouble(),
                    onChanged: (v) {
                      setState(() {
                        _stopPlay();
                        idx = v;
                      });
                      final p = pts[v.floor()];
                      mapCtl.moveTo(p.lat, p.lng);
                    },
                  ),
                ),
              ),
              Row(children: [
                Text(fmtTime(pts.first.t), style: TextStyle(fontSize: 10, color: AppColors.muted)),
                const Spacer(),
                Text(fmtTime(pts.last.t), style: TextStyle(fontSize: 10, color: AppColors.muted)),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() => factor = factor >= 8 ? 1 : factor * 2),
            child: Container(
              width: 38,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(9)),
              child: Text('$factor×', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.accentFg)),
            ),
          ),
        ]),
      ]),
    );
  }

  // ---------------------------------------------------------------- report
  Widget _legend() {
    Widget item(Widget icon, String t) => Row(mainAxisSize: MainAxisSize.min, children: [SizedBox(width: 14, height: 14, child: icon), const SizedBox(width: 4), Text(tr(t))]);
    return _glass(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      DefaultTextStyle(
        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          item(const _MiniSign(stop: false), 'Start'),
          const SizedBox(width: 10),
          item(const _MiniSign(stop: true), 'Stop'),
          const SizedBox(width: 10),
          item(const Center(child: Text('···', style: TextStyle(color: _gapColor, fontWeight: FontWeight.w900, fontSize: 14, height: .8))), 'No signal'),
        ]),
      ),
    );
  }

  Widget _tile(String icon, String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        child: Column(children: [
          Text(icon, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 2),
          Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: AppColors.muted)),
          const SizedBox(height: 1),
          FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
        ]),
      );

  List<Widget> _reportTop() {
    final days = _days;
    var driveSec = 0.0;
    for (final d in days) {
      for (final e in d.r.events.whereType<DriveEvent>()) {
        driveSec += e.end.difference(e.start).inSeconds;
      }
    }
    final stopCount = days.fold<int>(0, (a, d) => a + d.r.stops.length);
    final distance = days.fold<double>(0, (a, d) => a + d.r.distanceKm);
    final stopped = days.fold<double>(0, (a, d) => a + d.r.stoppedSec);
    return [
      Row(children: [
        Expanded(child: _tile('🛑', 'Stops', '$stopCount')),
        const SizedBox(width: 6),
        Expanded(child: _tile('⏱', 'Stopped', fmtDur(stopped))),
        const SizedBox(width: 6),
        Expanded(child: _tile('🚗', 'Driving', fmtDur(driveSec))),
        const SizedBox(width: 6),
        Expanded(child: _tile('📏', 'Distance', '${distance.toStringAsFixed(1)} km')),
      ]),
      const SizedBox(height: 2),
      const SizedBox(height: 10),
    ];
  }

  List<Widget> _reportBelow() {
    final r = _all;
    if (route.isEmpty || r == null) {
      return [
        const SizedBox(height: 12),
        Panel(child: Text(loadingRoute ? tr('Loading…') : tr('No data for this period.'), style: TextStyle(color: AppColors.muted))),
      ];
    }
    final days = _days;
    return [
      const SizedBox(height: 10),
      Panel(
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(tr('Trip timeline'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
            const SizedBox(width: 6),
            if (days.length == 1) Text(_niceDay(days.first.d), style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
            const Spacer(),
            const SizedBox(width: 12, height: 12, child: MarkWidget(kind: MarkKind.stop, small: true)),
            const SizedBox(width: 3),
            Text(tr('Arrived'), style: TextStyle(fontSize: 10, color: AppColors.muted)),
            const SizedBox(width: 8),
            const SizedBox(width: 12, height: 12, child: MarkWidget(kind: MarkKind.start, small: true)),
            const SizedBox(width: 3),
            Text(tr('Left'), style: TextStyle(fontSize: 10, color: AppColors.muted)),
          ]),
          const SizedBox(height: 8),
          for (final d in days.reversed) ...[
            if (days.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 6),
                child: Row(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: d.color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(_niceDay(d.d), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  const Spacer(),
                  Text('${d.r.distanceKm.toStringAsFixed(1)} km · ${d.r.stops.length} ${tr('stops')}', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
            ..._timeline(d),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('▶ Play = the trip to that place on the map · 📍 = open in Google Maps'), textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _stat('Max speed', '${r.maxKmh.round()}', unit: 'km/h', bg: AppColors.card)),
        const SizedBox(width: 7),
        Expanded(child: _stat('Average speed', '${r.avgKmh.round()}', unit: 'km/h', bg: AppColors.card)),
      ]),
    ];
  }

  /// One day as cards: STOP card, then how the car got to the next one (drive or no signal).
  List<Widget> _timeline(_Day day) {
    final r = day.r;
    final evs = r.events;
    final out = <Widget>[];
    for (var i = 0; i < evs.length; i++) {
      final ev = evs[i];
      final last = i == evs.length - 1;
      if (ev is StopEvent) {
        out.add(_stopCard(day, ev, now: day.d == _today() && last && DateTime.now().difference(ev.stop.end).inMinutes < 5));
      } else if (ev is DriveEvent) {
        out.add(_connector(
          icon: '🚗',
          text: '${tr('Drove')} ',
          bold: '${fmtDur(ev.end.difference(ev.start).inSeconds.toDouble())} · ${ev.km.toStringAsFixed(1)} km',
          moving: last,
        ));
      } else if (ev is GapEvent) {
        out.add(_connector(icon: '📵', text: '${tr('No signal')} ', bold: '${fmtTime(ev.start)} → ${fmtTime(ev.end)}', dashed: true));
      }
    }
    if (out.isEmpty) out.add(Padding(padding: const EdgeInsets.all(8), child: Text(tr('No stops yet.'), style: TextStyle(color: AppColors.muted))));
    return out;
  }

  Widget _timeChip(Widget icon, String t, {Color? color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(9)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 12, height: 12, child: icon),
          const SizedBox(width: 4),
          Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
        ]),
      );

  Widget _stopCard(_Day day, StopEvent ev, {required bool now}) {
    final s = ev.stop;
    final l = PlaceNames.instance.label(s.lat, s.lng);
    final key = '${day.d}|${ev.n}';
    final pick = selTrips.indexOf(key);
    final pc = pick >= 0 ? _selColors[pick % _selColors.length] : null;
    final stayed = now ? DateTime.now().difference(s.start).inSeconds.toDouble() : s.seconds;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 24,
        height: 24,
        margin: const EdgeInsets.only(top: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
        child: Text('${ev.n}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: InkWell(
          key: Key('lt-stop-${ev.n}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (_trips.containsKey(key)) {
              _toggleTrip(key);
            } else {
              toast(tr('First stop of the day – no trip before it.'));
            }
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: pc != null
                  ? Border(left: BorderSide(color: pc, width: 6), top: BorderSide(color: pc, width: 1.5), right: BorderSide(color: pc, width: 1.5), bottom: BorderSide(color: pc, width: 1.5))
                  : Border.all(color: now ? AppColors.success : AppColors.border, width: now ? 1.5 : 1),
              boxShadow: pc != null ? [BoxShadow(color: pc.withValues(alpha: .25), blurRadius: 0, spreadRadius: 3)] : null,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: l.title),
                        if (pc != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: pc, borderRadius: BorderRadius.circular(7)),
                              child: Text('${tr(_selColorNames[pick % _selColorNames.length])} ${tr('line')}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                            ),
                          ),
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    if (l.sub.isNotEmpty) Text(l.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted)),
                    if (l.place == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: InkWell(
                          onTap: () => _editPlace(lat: s.lat, lng: s.lng, suggestion: PlaceNames.instance.nameAt(s.lat, s.lng)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(8)),
                            child: Text('✎ ${tr('Name this place')}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.accentFg)),
                          ),
                        ),
                      ),
                  ]),
                ),
                _gmapsBtn(s.lat, s.lng, key: Key('lt-gmaps-${ev.n}')),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                _timeChip(const _MiniSign(stop: true), fmtTime(s.start)),
                const SizedBox(width: 5),
                _timeChip(const _MiniSign(stop: false), now ? tr('now') : fmtTime(s.end), color: now ? AppColors.success : null),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(9)),
                  child: Text('⏱ ${fmtDur(stayed)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.accentFg)),
                ),
              ]),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _gmapsBtn(double lat, double lng, {Key? key}) => Material(
        key: key,
        color: const Color(0xFFE8F0FE),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: const BorderSide(color: Color(0xFFC6D7FB))),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => openInGoogleMaps(lat, lng),
          child: Tooltip(message: tr('Open in Google Maps'), child: const SizedBox(width: 34, height: 34, child: Icon(Icons.location_on_rounded, size: 19, color: Color(0xFFEA4335)))),
        ),
      );

  Widget _connector({required String icon, required String text, required String bold, bool dashed = false, bool moving = false}) =>
      IntrinsicHeight(
        child: Row(children: [
          SizedBox(
            width: 24,
            child: Center(
              child: dashed
                  ? Column(children: [for (var k = 0; k < 5; k++) Container(width: 2, height: 4, margin: const EdgeInsets.symmetric(vertical: 2), color: _gapColor)])
                  : Container(width: 2, color: AppColors.primary.withValues(alpha: .35)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Text.rich(TextSpan(style: TextStyle(fontSize: 11.5, color: AppColors.muted), children: [
                TextSpan(text: '$icon $text'),
                TextSpan(text: bold, style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.foreground)),
                if (moving) TextSpan(text: ' · ${tr('driving now')}', style: TextStyle(color: AppColors.success, fontWeight: FontWeight.w700)),
              ])),
            ),
          ),
        ]),
      );

  // ---------------------------------------------------------------- places
  /// Last 7 days of the selected person: visits per named place and often-visited unnamed spots.
  Future<void> _loadWeek() async {
    final u = sel;
    if (u == null) return;
    try {
      final start = _dayOf(DateTime.now().subtract(const Duration(days: 6)));
      final pts = await _fetch(u, start, 7);
      if (!mounted || sel != u) return;
      final stops = analyze(pts).stops;
      final visits = <String, int>{};
      final spots = <(double, double, int)>[];
      for (final s in stops) {
        final p = PlaceNames.instance.placeAt(s.lat, s.lng);
        if (p != null) {
          visits[p.id] = (visits[p.id] ?? 0) + 1;
          continue;
        }
        final k = spots.indexWhere((x) => meters(x.$1, x.$2, s.lat, s.lng) < 60);
        if (k < 0) {
          spots.add((s.lat, s.lng, 1));
        } else {
          spots[k] = (spots[k].$1, spots[k].$2, spots[k].$3 + 1);
        }
      }
      setState(() {
        weekVisits = visits;
        weekSpots = [for (final x in spots) if (x.$3 >= 3) x]..sort((a, b) => b.$3.compareTo(a.$3));
      });
    } catch (e, st) {
      logError('live_tracking_screen:week', e, st);
    }
  }

  List<Widget> _placesBelow() {
    final places = PlaceNames.instance.places;
    final who = people.where((e) => e['user_id'] == sel).firstOrNull?['name'];
    return [
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: Text(tr('Named places'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        FilledButton.icon(
          key: const Key('lt-place-add'),
          onPressed: () async {
            final here = tracks[AppSession.instance.user?.id];
            final lat = (here?['last_lat'] as num?)?.toDouble(), lng = (here?['last_lng'] as num?)?.toDouble();
            await _editPlace(lat: lat ?? 21.3891, lng: lng ?? 39.8579);
          },
          icon: const Icon(Icons.add_location_alt_outlined, size: 18),
          label: Text(tr('Add place')),
        ),
      ]),
      const SizedBox(height: 4),
      Text(
        '${tr('Shops, warehouse and places visited often. A stop inside the circle shows its name in reports.')}${who != null ? '\n${tr('Visits')}: $who · ${tr('last 7 days')}' : ''}',
        style: TextStyle(fontSize: 11.5, color: AppColors.muted),
      ),
      const SizedBox(height: 8),
      if (places.isEmpty && weekSpots.isEmpty) Panel(child: Text(tr('No places yet.'), style: TextStyle(color: AppColors.muted))),
      for (final p in places)
        Panel(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          onTap: () => mapCtl.select('pl-${p.id}'),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(10)),
              child: Text(p.icon, style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${tr('Radius')} ${p.radius} m${weekVisits[p.id] != null ? ' · ${weekVisits[p.id]} ${tr('stops')}' : ''}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
            _gmapsBtn(p.lat, p.lng),
            IconButton(tooltip: tr('Edit'), onPressed: () => _editPlace(lat: p.lat, lng: p.lng, place: p), icon: Icon(Icons.edit_outlined, size: 19, color: AppColors.muted)),
            IconButton(
              tooltip: tr('Delete'),
              onPressed: () async {
                if (!await confirm(context, tr('Delete place?'), message: p.name, danger: true, ok: 'Delete')) return;
                try {
                  await PlaceNames.instance.delete(p.id);
                  toast(tr('Deleted'));
                } catch (e) {
                  toastError(e);
                }
              },
              icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
            ),
          ]),
        ),
      for (final x in weekSpots)
        Panel(
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
          onTap: () => mapCtl.select('ws-${x.$1}-${x.$2}'),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xFFFDE2E2), borderRadius: BorderRadius.circular(10)),
              child: const Text('❓', style: TextStyle(fontSize: 17)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(PlaceNames.instance.label(x.$1, x.$2).title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${tr('No name')} · ${x.$3} ${tr('stops')}', style: TextStyle(fontSize: 11, color: AppColors.accentFg, fontWeight: FontWeight.w600)),
              ]),
            ),
            _gmapsBtn(x.$1, x.$2),
            const SizedBox(width: 6),
            FilledButton.tonal(
              onPressed: () => _editPlace(lat: x.$1, lng: x.$2, suggestion: PlaceNames.instance.nameAt(x.$1, x.$2)),
              child: Text(tr('Name it')),
            ),
          ]),
        ),
    ];
  }

  Future<void> _editPlace({required double lat, required double lng, TrackPlace? place, String? suggestion}) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PlaceEditor(lat: place?.lat ?? lat, lng: place?.lng ?? lng, place: place, suggestion: suggestion),
    ));
    if (saved == true) {
      toast(tr('Place saved'));
      _loadWeek();
    }
  }

  // ---------------------------------------------------------------- full screen
  Future<void> _openFull() async {
    final ctl = TrackMapController();
    final selEmp = people.where((e) => e['user_id'] == sel).firstOrNull;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) => ValueListenableBuilder<int>(
        valueListenable: _rev,
        builder: (ctx, _, __) {
        final (marks, lines) = _mapData();
        return Scaffold(
          body: Stack(children: [
            Positioned.fill(child: TrackMap(marks: marks, lines: lines, circles: _circles(), controller: ctl, onReady: () => ctl.fit(_boundsPoints()))),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  Row(children: [
                    Expanded(
                      child: _glass(Text(
                        '${tab == 'maps' ? tr('Places') : selEmp?['name'] ?? ''} · ${tr({'live': 'Live Now', 'play': 'Route Play', 'report': 'Travel Report', 'maps': 'Named places'}[tab]!)}${tab == 'report' || tab == 'play' ? ' · ${week ? tr('7 days') : _niceDay(date)}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF1E293B)),
                      )),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(borderRadius: BorderRadius.circular(14), onTap: () => Navigator.pop(ctx), child: const SizedBox(width: 44, height: 44, child: Icon(Icons.close, color: Colors.white))),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    _iconBtn(Icons.my_location, 'Live location', () => _recenter(ctl), key: const Key('lt-full-recenter')),
                    const Spacer(),
                    if (tab != 'maps') _namesSwitch(() => _rev.value++),
                  ]),
                  const Spacer(),
                  if (tab == 'report' && selTrips.isEmpty) Align(alignment: Alignment.centerLeft, child: _legend()),
                  if (tab == 'play') _playCard(),
                ]),
              ),
            ),
          ]),
        );
        },
      ),
    ));
    if (mounted) setState(() {});
  }
}

/// Name a place: the pin stays in the middle, move the map under it; the circle shows the radius live.
class _PlaceEditor extends StatefulWidget {
  final double lat, lng;
  final TrackPlace? place;
  final String? suggestion;
  const _PlaceEditor({required this.lat, required this.lng, this.place, this.suggestion});
  @override
  State<_PlaceEditor> createState() => _PlaceEditorState();
}

class _PlaceEditorState extends State<_PlaceEditor> {
  final ctl = TrackMapController();
  late final name = TextEditingController(text: widget.place?.name ?? widget.suggestion ?? '');
  late double lat = widget.lat, lng = widget.lng;
  late double radius = (widget.place?.radius ?? 80).toDouble();
  late String kind = widget.place?.kind ?? 'shop';
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) {
      toast(tr('Enter a name'), error: true);
      return;
    }
    setState(() => saving = true);
    try {
      await PlaceNames.instance.save(id: widget.place?.id, name: name.text, lat: lat, lng: lng, radius: radius.round(), kind: kind);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      toastError(e);
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final addr = PlaceNames.instance.label(lat, lng);
    return Scaffold(
      appBar: AppBar(title: Text(tr(widget.place == null ? 'Name this place' : 'Edit place'))),
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              child: TrackMap(
                marks: const [],
                lines: const [],
                circles: [TCircle('edit', lat, lng, radius, _routeColor)],
                controller: ctl,
                onReady: () => ctl.moveTo(widget.lat, widget.lng, zoom: 17),
                onCameraMove: (a, b) {
                  if (a == lat && b == lng) return;
                  // Can fire while the map lays out: update after this frame.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    setState(() {
                      lat = a;
                      lng = b;
                    });
                  });
                },
              ),
            ),
            // Fixed pin in the middle: its tip marks the place.
            const IgnorePointer(child: Center(child: Padding(padding: EdgeInsets.only(bottom: 40), child: Icon(Icons.location_on, size: 44, color: Color(0xFFEA4335))))),
            Positioned(
              left: 10,
              right: 10,
              top: 10,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .94), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                  child: Text(tr('Move the map to put the pin on the place. Stops inside the circle get this name.'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                ),
              ),
            ),
          ]),
        ),
        Material(
          color: AppColors.card,
          elevation: 8,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(addr.place == null && addr.title != tr('Unnamed place') ? [addr.title, addr.sub].where((x) => x.isNotEmpty).join(' · ') : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('lt-place-name'),
                  controller: name,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: tr('Place name'), hintText: tr('e.g. Shop 1 – Waly Al Ahd'), counterText: ''),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in placeKinds)
                    ChoiceChip(
                      label: Text('${placeKindIcon[k]} ${tr(placeKindLabel[k]!)}'),
                      selected: kind == k,
                      onSelected: (_) => setState(() => kind = k),
                      visualDensity: VisualDensity.compact,
                    ),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  Text(tr('Radius'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Expanded(child: Slider(value: radius, min: 30, max: 300, divisions: 27, label: '${radius.round()} m', onChanged: (v) => setState(() => radius = v))),
                  SizedBox(width: 52, child: Text('${radius.round()} m', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
                ]),
                Text(tr('Small shop ≈ 50 m · market ≈ 150 m'), style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                const SizedBox(height: 10),
                FilledButton(
                  key: const Key('lt-place-save'),
                  onPressed: saving ? null : _save,
                  child: Text(tr('Save')),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Tiny STOP / START sign for chips and legends (12 px).
class _MiniSign extends StatelessWidget {
  final bool stop;
  const _MiniSign({required this.stop});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 12,
        height: 12,
        child: stop
            ? ClipPath(clipper: const OctagonClipper(), child: Container(color: stopRed))
            : Container(
                decoration: const BoxDecoration(color: startGreen, shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, size: 10, color: Colors.white),
              ),
      );
}
