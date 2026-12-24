import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/lucide.dart';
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
  // Map window: sits under the tabs ('dock') or floats over the page like picture-in-picture ('float').
  final _stackKey = GlobalKey();
  final _mapKey = GlobalKey();
  String _win = 'dock';
  bool _winMin = false;
  bool _dragging = false;
  double _dockH = 0; // 0 = default height
  Rect _fl = Rect.zero; // floating window, in page coordinates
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
      final w = p.getString('lt_win')?.split(',');
      if (!mounted) return;
      setState(() {
        if (v != null) showNames = v;
        if (w != null && w.length == 6) {
          _win = w[0] == 'float' ? 'float' : 'dock';
          _dockH = double.tryParse(w[1]) ?? 0;
          final n = [for (final x in w.sublist(2)) double.tryParse(x) ?? 0];
          if (n[2] > 0 && n[3] > 0) _fl = Rect.fromLTWH(n[0], n[1], n[2], n[3]);
        }
      });
    });
    _loadPeople();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) return; // nobody is looking
      _tick++;
      _loadTracks();
      if (tab == 'live' && _tick % 4 == 0) _loadToday();
      if (tab == 'report' && (week || date == _today())) _loadRoute(quiet: true);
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

  /// The points of one person in some days. [known]: what is on the screen already, so only what came after it is read.
  /// Points sent late (the phone had no internet) come with the full read every 10 minutes.
  Future<List<Pt>> _fetch(String user, String fromDay, int days, {List<Pt> known = const []}) async {
    final day0 = DateTime.parse('${fromDay}T00:00:00+03:00');
    final add = known.isNotEmpty && _tick % 40 != 0;
    final from = (add ? known.last.t.add(const Duration(microseconds: 1)) : day0).toUtc().toIso8601String();
    final to = day0.add(Duration(days: days)).toUtc().toIso8601String();
    final all = <Pt>[if (add) ...known];
    for (var page = 0; page < 40; page++) {
      final d = await db
          .from('emp_locations')
          .select('lat,lng,speed,accuracy,recorded_at')
          .eq('user_id', user)
          .gte('recorded_at', from)
          .lt('recorded_at', to)
          .order('recorded_at')
          .range(page * 1000, page * 1000 + 999);
      for (final x in d) {
        all.add(Pt((x['lat'] as num).toDouble(), (x['lng'] as num).toDouble(), DateTime.parse('${x['recorded_at']}'), (x['speed'] as num?)?.toDouble(),
            (x['accuracy'] as num?)?.toDouble()));
      }
      if (d.length < 1000) break;
    }
    return all;
  }

  Future<void> _loadToday() async {
    final u = sel;
    if (u == null) return;
    try {
      final key = '$u|${_today()}';
      final pts = await _fetch(u, _today(), 1, known: _todayKey == key ? todayRoute : const []);
      if (!mounted || sel != u) return;
      _todayKey = key;
      setState(() => todayRoute = pts);
    } catch (e, st) {
      logError('live_tracking_screen:today', e, st);
    }
  }

  String? _todayKey, _routeKey;

  /// [quiet]: the regular refresh of an open report, without the loading sign.
  Future<void> _loadRoute({bool quiet = false}) async {
    final u = sel;
    if (u == null) return;
    if (!quiet) setState(() => loadingRoute = true);
    final List<Pt> all;
    final String key;
    try {
      final start = week ? _dayOf(DateTime.parse('${date}T12:00:00+03:00').subtract(const Duration(days: 6))) : date;
      key = '$u|$start|$week';
      all = await _fetch(u, start, week ? 7 : 1, known: quiet && _routeKey == key ? route : const []);
    } catch (e) {
      if (!quiet) toastError(e); // what is on the screen stays
      if (mounted) setState(() => loadingRoute = false);
      return;
    }
    if (!mounted || sel != u) return;
    if (quiet && all.length == route.length && _routeKey == key) return; // nothing new
    _routeKey = key;
    setState(() {
      route = all;
      loadingRoute = false;
    });
    if (!quiet) _fit();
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
    final only = selTrips.contains(key) ? [key] : selTrips;
    final pts = [
      for (final k in only)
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
      selTrips = [
        for (final k in selTrips)
          if (_trips.containsKey(k)) k
      ];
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

  bool _online(Map? t) =>
      t?['tracking_enabled'] == true && t?['last_at'] != null && DateTime.now().difference(DateTime.parse('${t!['last_at']}')).inMilliseconds < _onlineMs;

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
            label: '${tr('No name')} · ${x.$3} ${tr('stops')}',
            short: '❓',
            title: _placeName(x.$1, x.$2),
            body: '${x.$3} ${tr('stops')} · ${tr('last 7 days')}',
            color: _driveColor));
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
          body:
              '${on ? (kmh != null && kmh > 3 ? '${tr('Moving')} · ${kmh.round()} km/h' : tr('Stopped')) : '${tr('Offline')} · ${_ago(t['last_at']?.toString())}'}\n${_hereText(lat, lng)}',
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
          lines.add(TLine('d-${day.d}-${ev.from}', [for (final p in r.pts.sublist(ev.from, ev.to + 1)) (p.lat, p.lng)], tab == 'play' ? _gapColor : col,
              width: picked ? 4 : 5));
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
        final visits = [
          for (final ev in r.events.whereType<StopEvent>())
            if (ns.contains(ev.n)) ev
        ];
        marks.add(TMark('s-${day.d}-${ns.first}', s.lat, s.lng, MarkKind.stop,
            n: ns.join(', '),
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
        marks.add(TMark('st-${day.d}-${ev.from}', from?.lat ?? ev.startLat, from?.lng ?? ev.startLng, MarkKind.start,
            beside: from != null,
            title: '$prefix${tr('Start')} · $name',
            body:
                '${tr('Started at')} ${fmtTime(ev.start)}\n${tr('Drove')} ${ev.km.toStringAsFixed(1)} km · ${fmtDur(ev.end.difference(ev.start).inSeconds.toDouble())}'));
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
        marks.add(TMark('num-$k', mid.$1, mid.$2, MarkKind.num,
            n: '${t.n}',
            color: c,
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

    // Name + tabs on one line, then the map (docked under them, or floating like picture-in-picture),
    // the date filter, and the lists. Only the lists scroll.
    return LayoutBuilder(builder: (context, c) {
      final pageW = c.maxWidth, pageH = c.maxHeight;
      final dockH = (_dockH > 0 ? _dockH : pageH * .34).clamp(150.0, math.max(150.0, pageH * .7)).toDouble();
      if (_fl == Rect.zero) {
        final w = pageW * .62;
        _fl = Rect.fromLTWH(pageW - w - 10, pageH - w * .72 - 14, w, w * .72);
      }
      final fl = _clampWin(_fl, pageW, pageH);
      final docked = _win == 'dock';
      final map = KeyedSubtree(key: _mapKey, child: _mapBox(marks, lines, docked: docked, width: docked ? pageW - 24 : fl.width));
      return Stack(key: _stackKey, children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(children: [_personCard(), const SizedBox(width: 6), Expanded(child: _tabs())]),
          ),
          if (docked) Offstage(offstage: _winMin, child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: SizedBox(height: dockH, child: map))),
          if (tab == 'report' || tab == 'play') Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: _dateRow()),
          if (tab == 'report' && selTrips.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 0), child: _selBar()),
          Expanded(
            child: ListView(controller: _scroll, padding: EdgeInsets.fromLTRB(12, 6, 12, docked ? 28 : pageH * .45), children: [
              if (tab == 'live') ...[_liveSheet(), ..._liveBelow()],
              if (tab == 'play') _playCard(),
              if (tab == 'report') ..._reportTop(),
              if (tab == 'report') ..._reportBelow(),
              if (tab == 'maps') ..._placesBelow(),
            ]),
          ),
        ]),
        if (!docked)
          AnimatedPositioned(
            duration: _dragging ? Duration.zero : const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            left: fl.left,
            top: fl.top,
            width: fl.width,
            height: fl.height,
            child: Offstage(offstage: _winMin, child: map),
          ),
        if (_winMin)
          Positioned(
            right: 12,
            top: docked ? 54 : fl.top,
            child: Material(
              key: const Key('lt-map-show'),
              color: AppColors.primary,
              elevation: 6,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() => _winMin = false),
                child: Tooltip(message: tr('Show map'), child: const SizedBox(width: 52, height: 52, child: Icon(Lucide.map, color: Colors.white))),
              ),
            ),
          ),
      ]);
    });
  }

  Rect _clampWin(Rect r, double pageW, double pageH) {
    final w = r.width.clamp(140.0, math.max(140.0, pageW - 8)).toDouble();
    final h = r.height.clamp(100.0, math.max(100.0, pageH - 20)).toDouble();
    return Rect.fromLTWH(r.left.clamp(4.0, math.max(4.0, pageW - w - 4)).toDouble(), r.top.clamp(4.0, math.max(4.0, pageH - h - 4)).toDouble(), w, h);
  }

  RenderBox? get _page => _stackKey.currentContext?.findRenderObject() as RenderBox?;

  void _saveWin() => SharedPreferences.getInstance()
      .then((p) => p.setString('lt_win', '$_win,${_dockH.round()},${_fl.left.round()},${_fl.top.round()},${_fl.width.round()},${_fl.height.round()}'));

  /// Drag by the bar on top: a docked map comes loose and floats; a floating one moves.
  void _moveStart(DragStartDetails d) {
    _dragging = true;
    if (_win != 'dock') return;
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    final page = _page;
    if (box == null || page == null) return;
    final o = page.globalToLocal(box.localToGlobal(Offset.zero));
    final w = math.min(box.size.width, page.size.width * .75);
    setState(() {
      _win = 'float';
      _fl = Rect.fromLTWH(o.dx, o.dy, w, w * .72);
    });
  }

  void _moveUpdate(DragUpdateDetails d) {
    final page = _page;
    if (page == null) return;
    setState(() => _fl = _clampWin(_fl.shift(d.delta), page.size.width, page.size.height));
  }

  void _resizeUpdate(DragUpdateDetails d) {
    final page = _page;
    if (page == null) return;
    setState(() {
      if (_win == 'dock') {
        final cur = _dockH > 0 ? _dockH : page.size.height * .34;
        _dockH = (cur + d.delta.dy).clamp(150.0, page.size.height * .7).toDouble();
      } else {
        _fl = _clampWin(Rect.fromLTWH(_fl.left, _fl.top, _fl.width + d.delta.dx, _fl.height + d.delta.dy), page.size.width, page.size.height);
      }
    });
  }

  void _dragEnd([_]) {
    setState(() => _dragging = false);
    _saveWin();
  }

  void _dock() {
    setState(() => _win = 'dock');
    _saveWin();
  }

  /// Before a trip is drawn: show the map again and, if it floats over the tapped card, move it aside.
  void _mapForCard(BuildContext card) {
    setState(() => _winMin = false);
    if (_win != 'float') return;
    final page = _page, box = card.findRenderObject() as RenderBox?;
    if (page == null || box == null) return;
    final r = page.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
    if (!r.overlaps(_fl)) return;
    final top = r.center.dy < page.size.height / 2 ? page.size.height - _fl.height - 12 : 52.0;
    setState(() => _fl = _clampWin(Rect.fromLTWH(_fl.left, top, _fl.width, _fl.height), page.size.width, page.size.height));
    _saveWin();
  }

  Widget _namesSwitch(VoidCallback after) => Material(
        color: Colors.white.withValues(alpha: .94),
        borderRadius: BorderRadius.circular(12),
        elevation: 2,
        shadowColor: Colors.black26,
        child: InkWell(
          key: const Key('lt-names'),
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            setState(() => showNames = !showNames);
            SharedPreferences.getInstance().then((p) => p.setBool('lt_show_names', showNames));
            after();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(tr('Place names'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF2B2433))),
              const SizedBox(width: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 30,
                height: 17,
                padding: const EdgeInsets.all(2),
                alignment: showNames ? Alignment.centerRight : Alignment.centerLeft,
                decoration: BoxDecoration(color: showNames ? AppColors.primary : const Color(0xFF9CA3AF), borderRadius: BorderRadius.circular(8)),
                child: Container(width: 13, height: 13, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              ),
            ]),
          ),
        ),
      );

  Widget _mapBox(List<TMark> marks, List<TLine> lines, {required bool docked, required double width}) {
    final small = width < 190;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: docked ? AppColors.border : Colors.white, width: docked ? 1 : 2),
        boxShadow: docked ? softShadow() : const [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 10))],
      ),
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
        // Bar on top: drag to move the map window, double-tap for full screen.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 28,
          child: GestureDetector(
            key: const Key('lt-map-move'),
            behavior: HitTestBehavior.opaque,
            onPanStart: _moveStart,
            onPanUpdate: _moveUpdate,
            onPanEnd: _dragEnd,
            onDoubleTap: _openFull,
            child: Container(
              alignment: Alignment.topCenter,
              padding: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [const Color(0xFF2B2433).withValues(alpha: docked ? .4 : .75), const Color(0x002B2433)])),
              child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4))),
            ),
          ),
        ),
        if (!small)
          Positioned(
            left: 8,
            top: 34,
            child: Column(children: [
              _iconBtn(Lucide.plus, 'Zoom in', () => mapCtl.zoomBy(1), key: const Key('lt-zoom-in')),
              const SizedBox(height: 6),
              _iconBtn(Lucide.minus, 'Zoom out', () => mapCtl.zoomBy(-1), key: const Key('lt-zoom-out')),
            ]),
          ),
        if (tab != 'maps' && !small) Positioned(right: 8, top: 34, child: _namesSwitch(() {})),
        if (loadingRoute) const Positioned(right: 16, top: 74, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
        Positioned(
          left: 8,
          bottom: 8,
          child: Row(children: [
            _iconBtn(Lucide.chevronDown, 'Hide map', () => setState(() => _winMin = true), key: const Key('lt-map-hide')),
            if (!docked && width >= 200) ...[
              const SizedBox(width: 6),
              Material(
                key: const Key('lt-map-dock'),
                color: Colors.white.withValues(alpha: .94),
                elevation: 2,
                shadowColor: Colors.black26,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _dock,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    child: Text('📌 ${tr('Put back')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155))),
                  ),
                ),
              ),
            ],
          ]),
        ),
        Positioned(
          right: 28,
          bottom: 8,
          child: Row(children: [
            if (width >= 150) ...[_iconBtn(Lucide.locateFixed, 'Live location', () => _recenter(), key: const Key('lt-recenter')), const SizedBox(width: 6)],
            _iconBtn(Lucide.maximize2, 'Full screen', () => _openFull(), key: const Key('lt-full')),
          ]),
        ),
        // Corner handle: drag to make the map taller/shorter (docked) or bigger/smaller (floating).
        Positioned(
          right: 0,
          bottom: 0,
          width: 26,
          height: 26,
          child: GestureDetector(
            key: const Key('lt-map-resize'),
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => _dragging = true,
            onPanUpdate: _resizeUpdate,
            onPanEnd: _dragEnd,
            child: CustomPaint(painter: _CornerPainter()),
          ),
        ),
      ]),
    );
  }

  /// Picked trips as coloured chips under the map (✕ drops one), or a hint.
  Widget _selBar() {
    if (selTrips.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 34,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        ActionChip(
          key: const Key('lt-sel-clear'),
          label: Text(tr('Clear all'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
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
                label:
                    Text('${t.n} → ${PlaceNames.instance.label(t.to.lat, t.to.lng).title}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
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
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
      );

  Widget _stat(String label, String value, {String unit = '', Color? bg}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
            color: bg ?? AppColors.soft, borderRadius: BorderRadius.circular(12), border: bg == null ? null : Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.foreground)),
              if (unit.isNotEmpty) TextSpan(text: ' $unit', style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500)),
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
          PopupMenuItem(
              value: '${e['user_id']}',
              child: Text(
                  '${e['name']}${e['user_id'] == me ? ' (${tr('You')})' : ''}${tracks['${e['user_id']}']?['tracking_enabled'] == true ? '' : ' (${tr('off')})'}')),
      ],
      child: Container(
        height: 34,
        constraints: const BoxConstraints(maxWidth: 104),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? AppColors.success : const Color(0xFF9CA3AF),
              boxShadow: on ? [BoxShadow(color: AppColors.success.withValues(alpha: .3), spreadRadius: 3)] : null,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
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
            height: 30,
            decoration:
                BoxDecoration(color: on ? AppColors.card : Colors.transparent, borderRadius: BorderRadius.circular(8), boxShadow: on ? softShadow() : null),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (on) ...[Icon(icon, size: 12, color: AppColors.primaryGlow), const SizedBox(width: 2)],
              Flexible(
                  child: Text(tr(label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? AppColors.foreground : AppColors.muted))),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        b('live', 'Live', Lucide.radio),
        b('play', 'Play', Lucide.play),
        b('report', 'Report', Lucide.chartColumn),
        b('maps', 'Places', Lucide.mapPin),
      ]),
    );
  }

  Widget _dateRow() {
    final today = _today();
    final yesterday = _dayOf(DateTime.parse('${today}T12:00:00+03:00').subtract(const Duration(days: 1)));
    final which = week
        ? 'Weekly'
        : date == today
            ? 'Today'
            : date == yesterday
                ? 'Yesterday'
                : 'Custom';
    void pick(String d, bool w) {
      setState(() {
        date = d;
        week = w;
      });
      _clearSel();
      _loadRoute();
    }

    Widget seg(String k, String label, VoidCallback tap) {
      final on = which == k;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: GestureDetector(
          key: Key('lt-range-$k'),
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
                color: on ? AppColors.primary : AppColors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: on ? AppColors.primary : AppColors.border)),
            child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? Colors.white : AppColors.muted)),
          ),
        ),
      );
    }

    final label = week ? '${_niceDay(_dayOf(DateTime.parse('${date}T12:00:00+03:00').subtract(const Duration(days: 6))))} – ${_niceDay(date)}' : _niceDay(date);
    return SizedBox(
      height: 34,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        seg('Today', tr('Today'), () => pick(today, false)),
        seg('Yesterday', tr('Yesterday'), () => pick(yesterday, false)),
        seg('Weekly', tr('Weekly'), () => pick(today, true)),
        seg('Custom', '${tr('Custom')} 📅', () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate: DateTime(2024), lastDate: DateTime.parse(today));
          if (d == null) return;
          pick('${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}', false);
        }),
        Center(
            child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)))),
      ]),
    );
  }

  // ---------------------------------------------------------------- live
  Widget _liveSheet() {
    final t = sel == null ? null : tracks[sel];
    if (t == null || t['tracking_enabled'] != true) {
      return _glass(Text(sel == null ? tr('No employee with a login yet.') : tr('Tracking is off for this person.'),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155))));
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
          if (on)
            _chip(moving ? '● ${tr('Moving')}' : '● ${tr('Stopped')}', moving ? const Color(0xFFDCFCE7) : AppColors.accent,
                moving ? AppColors.success : AppColors.accentFg),
          if (on) const SizedBox(width: 6),
          _chip(on ? tr('Online') : tr('Offline'), on ? const Color(0x1A16A34A) : const Color(0xFFF1F5F9), on ? AppColors.success : const Color(0xFF64748B)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(lat == null ? '' : _hereText(lat, lng!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500)),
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
            child: Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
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
      return _glass(Text(loadingRoute ? tr('Loading…') : tr('No route for this period.'),
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155))));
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
              style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), padding: EdgeInsets.zero),
              onPressed: _togglePlay,
              child: Icon(playing ? Lucide.pause : Lucide.play),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(fmtTime(cur.t), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                if (week) Text('  ${_niceDay(_dayOf(cur.t))}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const Spacer(),
                Text(kmh != null ? '${kmh.round()} km/h' : '—', style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
              ]),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                    trackHeight: 5, overlayShape: SliderComponentShape.noOverlay, activeTrackColor: AppColors.primaryGlow, thumbColor: AppColors.primaryGlow),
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
                Text(fmtTime(pts.first.t), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const Spacer(),
                Text(fmtTime(pts.last.t), style: TextStyle(fontSize: 12, color: AppColors.muted)),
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
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(8)),
              child: Text('$factor×', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.accentFg)),
            ),
          ),
        ]),
      ]),
    );
  }

  // ---------------------------------------------------------------- report
  Widget _legend() {
    Widget item(Widget icon, String t) =>
        Row(mainAxisSize: MainAxisSize.min, children: [SizedBox(width: 14, height: 14, child: icon), const SizedBox(width: 4), Text(tr(t))]);
    return _glass(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      DefaultTextStyle(
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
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
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
        child: Row(children: [
          Text(icon, style: const TextStyle(fontSize: 14)),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.1)),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.2))),
            ]),
          ),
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
        const SizedBox(width: 5),
        Expanded(child: _tile('⏱', 'Stopped', fmtDur(stopped))),
        const SizedBox(width: 5),
        Expanded(child: _tile('🚗', 'Driving', fmtDur(driveSec))),
        const SizedBox(width: 5),
        Expanded(child: _tile('📏', 'Distance', '${distance.toStringAsFixed(1)} km')),
      ]),
      const SizedBox(height: 6),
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
      Panel(
        padding: const EdgeInsets.fromLTRB(7, 8, 7, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(tr('Trip timeline'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(width: 6),
            Expanded(
                child: Text(tr('Tap a card: the trip to that place is drawn on the map. You can pick several.'),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
          ]),
          const SizedBox(height: 4),
          for (final d in days.reversed) ...[
            if (days.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 6),
                child: Row(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: d.color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(_niceDay(d.d), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  const Spacer(),
                  Text('${d.r.distanceKm.toStringAsFixed(1)} km · ${d.r.stops.length} ${tr('stops')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
            ..._timeline(d),
          ],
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

  /// "STOP 16:31" / "START 16:37" box inside a timeline card.
  Widget _signBox({required bool stop, required String time, bool now = false}) {
    final bg = stop ? const Color(0xFFFEE2E2) : (now ? AppColors.success : const Color(0xFFDCFCE7));
    final fg = stop ? AppColors.danger : (now ? Colors.white : AppColors.success);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (!now) ...[SizedBox(width: 10, height: 10, child: _MiniSign(stop: stop)), const SizedBox(width: 4)],
        if (now)
          Text(tr('still here'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg))
        else
          Text.rich(
              TextSpan(children: [
                TextSpan(text: stop ? 'STOP ' : 'START ', style: const TextStyle(fontSize: 12, letterSpacing: .2)),
                TextSpan(text: time, style: const TextStyle(fontSize: 12)),
              ]),
              style: TextStyle(fontWeight: FontWeight.w800, color: fg)),
      ]),
    );
  }

  Widget _stopCard(_Day day, StopEvent ev, {required bool now}) {
    final s = ev.stop;
    final l = PlaceNames.instance.label(s.lat, s.lng);
    final key = '${day.d}|${ev.n}';
    final pick = selTrips.indexOf(key);
    final pc = pick >= 0 ? _selColors[pick % _selColors.length] : null;
    final stayed = now ? DateTime.now().difference(s.start).inSeconds.toDouble() : s.seconds;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 19,
        height: 19,
        margin: const EdgeInsets.only(top: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
        child: Text('${ev.n}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(width: 5),
      Expanded(
        child: Builder(
          builder: (cardCtx) => InkWell(
            key: Key('lt-stop-${ev.n}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              if (_trips.containsKey(key)) {
                if (!selTrips.contains(key)) _mapForCard(cardCtx);
                _toggleTrip(key);
              } else {
                toast(tr('First stop of the day – no trip before it.'));
              }
            },
            child: Container(
              padding: const EdgeInsets.fromLTRB(9, 5, 6, 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: pc != null
                    ? Border(
                        left: BorderSide(color: pc, width: 5),
                        top: BorderSide(color: pc, width: 1.5),
                        right: BorderSide(color: pc, width: 1.5),
                        bottom: BorderSide(color: pc, width: 1.5))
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
                                decoration: BoxDecoration(color: pc, borderRadius: BorderRadius.circular(8)),
                                child: Text('${tr(_selColorNames[pick % _selColorNames.length])} ${tr('line')}',
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                              ),
                            ),
                        ]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, height: 1.25),
                      ),
                      Text.rich(
                        TextSpan(children: [
                          if (l.sub.isNotEmpty) TextSpan(text: l.sub),
                          if (l.place == null)
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: GestureDetector(
                                onTap: () => _editPlace(lat: s.lat, lng: s.lng, suggestion: PlaceNames.instance.nameAt(s.lat, s.lng)),
                                child: Container(
                                  margin: EdgeInsets.only(left: l.sub.isEmpty ? 0 : 5),
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(8)),
                                  child: Text('✎ ${tr('Name this place')}',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.accentFg)),
                                ),
                              ),
                            ),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.3),
                      ),
                    ]),
                  ),
                  _gmapsBtn(s.lat, s.lng, key: Key('lt-gmaps-${ev.n}')),
                ]),
                const SizedBox(height: 5),
                // STOP time ── how long it stood ── START time
                Row(children: [
                  _signBox(stop: true, time: fmtTime(s.start)),
                  Expanded(
                    child: Stack(alignment: Alignment.center, children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: now
                            ? Row(children: [
                                for (var k = 0; k < 12; k++)
                                  Expanded(
                                      child: Container(
                                          height: 2,
                                          margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                          color: k.isEven ? AppColors.success : Colors.transparent))
                              ])
                            : Container(height: 2, color: const Color(0xFFB8AFA6)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(8)),
                        child: Text('⏱ ${fmtDur(stayed)} ${tr('stopped')}',
                            maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.accentFg)),
                      ),
                    ]),
                  ),
                  _signBox(stop: false, time: fmtTime(s.end), now: now),
                ]),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _gmapsBtn(double lat, double lng, {Key? key}) => Material(
        key: key,
        color: const Color(0xFFE8F0FE),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: Color(0xFFC6D7FB))),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => openInGoogleMaps(lat, lng),
          child: Tooltip(
              message: tr('Open in Google Maps'), child: const SizedBox(width: 30, height: 30, child: Icon(Lucide.mapPin, size: 17, color: Color(0xFFEA4335)))),
        ),
      );

  Widget _connector({required String icon, required String text, required String bold, bool dashed = false, bool moving = false}) => IntrinsicHeight(
        child: Row(children: [
          SizedBox(
            width: 19,
            child: Center(
              child: dashed
                  ? Column(
                      children: [for (var k = 0; k < 3; k++) Container(width: 2, height: 4, margin: const EdgeInsets.symmetric(vertical: 2), color: _gapColor)])
                  : Container(width: 2, color: AppColors.primary.withValues(alpha: .35)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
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
      safeSet(() {
        weekVisits = visits;
        weekSpots = [
          for (final x in spots)
            if (x.$3 >= 3) x
        ]..sort((a, b) => b.$3.compareTo(a.$3));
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
        SaveButton.icon(
          key: const Key('lt-place-add'),
          onPressed: () async {
            final here = tracks[AppSession.instance.user?.id];
            final lat = (here?['last_lat'] as num?)?.toDouble(), lng = (here?['last_lng'] as num?)?.toDouble();
            await _editPlace(lat: lat ?? 21.3891, lng: lng ?? 39.8579);
          },
          icon: const Icon(Lucide.mapPinPlus, size: 18),
          label: Text(tr('Add place')),
        ),
      ]),
      const SizedBox(height: 4),
      Text(
        '${tr('Long-press on the map to add a place here.')} ${tr('Shops, warehouse and places visited often. A stop inside the circle shows its name in reports.')}${who != null ? '\n${tr('Visits')}: $who · ${tr('last 7 days')}' : ''}',
        style: TextStyle(fontSize: 12, color: AppColors.muted),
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
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(12)),
              child: Text(p.icon, style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${tr('Radius')} ${p.radius} m${weekVisits[p.id] != null ? ' · ${weekVisits[p.id]} ${tr('stops')}' : ''}',
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            _gmapsBtn(p.lat, p.lng),
            IconButton(
                tooltip: tr('Edit'),
                onPressed: () => _editPlace(lat: p.lat, lng: p.lng, place: p),
                icon: Icon(Lucide.pencil, size: 19, color: AppColors.muted)),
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
              icon: const Icon(Lucide.trash2, size: 19, color: AppColors.danger),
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
              decoration: BoxDecoration(color: const Color(0xFFFDE2E2), borderRadius: BorderRadius.circular(12)),
              child: const Text('❓', style: TextStyle(fontSize: 18)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(PlaceNames.instance.label(x.$1, x.$2).title,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${tr('No name')} · ${x.$3} ${tr('stops')}', style: TextStyle(fontSize: 12, color: AppColors.accentFg, fontWeight: FontWeight.w600)),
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
    final saved = await pushSheet<bool>(context, (_) => _PlaceEditor(lat: place?.lat ?? lat, lng: place?.lng ?? lng, place: place, suggestion: suggestion));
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
                          '${tab == 'maps' ? tr('Places') : selEmp?['name'] ?? ''} · ${tr({
                            'live': 'Live Now',
                            'play': 'Route Play',
                            'report': 'Travel Report',
                            'maps': 'Named places'
                          }[tab]!)}${tab == 'report' || tab == 'play' ? ' · ${week ? tr('7 days') : _niceDay(date)}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF1E293B)),
                        )),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => Navigator.pop(ctx),
                            child: const SizedBox(width: 44, height: 44, child: Icon(Lucide.x, color: Colors.white))),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      _iconBtn(Lucide.locateFixed, 'Live location', () => _recenter(ctl), key: const Key('lt-full-recenter')),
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
      appBar: SheetBar(title: Text(tr(widget.place == null ? 'Name this place' : 'Edit place'))),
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
            const IgnorePointer(
                child: Center(child: Padding(padding: EdgeInsets.only(bottom: 40), child: Icon(Lucide.mapPin, size: 44, color: Color(0xFFEA4335))))),
            Positioned(
              left: 10,
              right: 10,
              top: 10,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .94), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                  child: Text(tr('Move the map to put the pin on the place. Stops inside the circle get this name.'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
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
                Text(
                    addr.place == null && addr.title != tr('Unnamed place')
                        ? [addr.title, addr.sub].where((x) => x.isNotEmpty).join(' · ')
                        : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 8),
                Labeled(tr('Place name'),
                    child: TextField(
                      key: const Key('lt-place-name'),
                      controller: name,
                      maxLength: 80,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(hintText: tr('e.g. Shop 1 – Waly Al Ahd'), counterText: ''),
                    )),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in placeKinds)
                    ChoicePill(
                      label: Text('${placeKindIcon[k]} ${tr(placeKindLabel[k]!)}'),
                      selected: kind == k,
                      onSelected: (_) => setState(() => kind = k),
                    ),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  Text(tr('Radius'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Expanded(
                      child:
                          Slider(value: radius, min: 30, max: 300, divisions: 27, label: '${radius.round()} m', onChanged: (v) => setState(() => radius = v))),
                  SizedBox(width: 52, child: Text('${radius.round()} m', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
                ]),
                Text(tr('Small shop ≈ 50 m · market ≈ 150 m'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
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
                child: const Icon(Lucide.play, size: 10, color: Colors.white),
              ),
      );
}

/// Resize grip in the map's bottom-right corner.
class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xAA2B2433)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final r = size.width - 7, b = size.height - 7;
    canvas.drawPath(
        Path()
          ..moveTo(r, b - 11)
          ..lineTo(r, b)
          ..lineTo(r - 11, b),
        p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
