import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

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

/// One trip played from the report table: Start (left the previous stop) -> STOP.
class _Clip {
  final String id;
  final List<Pt> pts;
  final int a, b; // indexes into pts
  final String from, to;
  final int n;
  _Clip(this.id, this.pts, this.a, this.b, this.from, this.to, this.n);
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  final mapCtl = TrackMapController();
  final _scroll = ScrollController();
  _Clip? clip;
  double clipPos = 0; // fractional index between clip.a and clip.b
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
    _scroll.dispose();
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
    clip = null;
    setState(() {
      tab = t;
      idx = 0;
    });
    mapCtl.select(null);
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

  /// Plays one trip of the report on the map (about 8 seconds, whatever its length).
  void _playClip(_Clip c) {
    _stopPlay();
    setState(() {
      clip = c;
      clipPos = c.a.toDouble();
      playing = true;
    });
    mapCtl.select(null);
    mapCtl.fit([for (final p in c.pts.sublist(c.a, c.b + 1)) (p.lat, p.lng)]);
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    final step = math.max(0.02, (c.b - c.a) / 80);
    Future.delayed(const Duration(milliseconds: 600), () {
      if (!mounted || clip != c || !playing) return;
      _play = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) return;
        setState(() {
          clipPos += step;
          if (clipPos >= c.b) {
            clipPos = c.b.toDouble();
            _stopPlay();
          }
        });
      });
    });
  }

  void _toggleClip() {
    final c = clip;
    if (c == null) return;
    if (playing) {
      setState(_stopPlay);
    } else if (clipPos >= c.b) {
      _playClip(c);
    } else {
      final step = math.max(0.02, (c.b - c.a) / 80);
      setState(() => playing = true);
      _play = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) return;
        setState(() {
          clipPos += step;
          if (clipPos >= c.b) {
            clipPos = c.b.toDouble();
            _stopPlay();
          }
        });
      });
    }
  }

  void _resetClip() {
    _stopPlay();
    clip = null;
  }

  void _closeClip() {
    setState(() {
      _stopPlay();
      clip = null;
    });
    _fit(force: true);
  }

  /// Position and time between two fixes, so the car moves smoothly even with sparse fixes.
  (double, double, DateTime) _at(List<Pt> pts, double pos) {
    final i = pos.floor().clamp(0, pts.length - 1);
    final j = math.min(i + 1, pts.length - 1);
    final f = (pos - i).clamp(0.0, 1.0);
    final a = pts[i], b = pts[j];
    final ms = a.t.millisecondsSinceEpoch + ((b.t.millisecondsSinceEpoch - a.t.millisecondsSinceEpoch) * f).round();
    return (a.lat + (b.lat - a.lat) * f, a.lng + (b.lng - a.lng) * f, DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true));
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
    if (!mapReady || (clip != null && !force)) return;
    _analyze();
    final key = '$tab|$sel|$date|$week|${route.length}';
    if (!force && _fitKey == key) return;
    final pts = _boundsPoints();
    if (pts.isEmpty) return;
    _fitKey = key;
    mapCtl.fit(pts);
  }

  bool _online(Map? t) => t?['tracking_enabled'] == true && t?['last_at'] != null && DateTime.now().difference(DateTime.parse('${t!['last_at']}')).inMilliseconds < _onlineMs;

  String _placeName(double lat, double lng) => PlaceNames.instance.nameAt(lat, lng) ?? tr('Unnamed place');

  // ---------------------------------------------------------------- map data
  (List<TMark>, List<TLine>) _mapData() {
    final marks = <TMark>[];
    final lines = <TLine>[];
    final me = AppSession.instance.user?.id;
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
          body: '${on ? (kmh != null && kmh > 3 ? '${tr('Moving')} · ${kmh.round()} km/h' : tr('Stopped')) : '${tr('Offline')} · ${_ago(t['last_at']?.toString())}'}\n${_placeName(lat, lng)}',
        ));
      }
      return (marks, lines);
    }
    if (tab == 'maps') {
      for (final p in PlaceNames.instance.places) {
        marks.add(TMark('pl-${p.id}', p.lat, p.lng, MarkKind.end, label: p.name, title: p.name, body: '${tr('Radius')} ${p.radius} m', color: _routeColor));
      }
      return (marks, lines);
    }

    final multi = _days.length > 1;
    for (final day in _days) {
      final r = day.r;
      final col = multi ? day.color : _driveColor;
      final prefix = multi ? '${_niceDay(day.d)} · ' : '';
      for (final ev in r.events) {
        if (ev is DriveEvent) {
          lines.add(TLine('d-${day.d}-${ev.from}', [for (final p in r.pts.sublist(ev.from, ev.to + 1)) (p.lat, p.lng)], tab == 'play' ? _gapColor : col, width: 5));
        } else if (ev is GapEvent) {
          final a = r.pts[ev.before], b = r.pts[ev.after];
          lines.add(TLine('g-${day.d}-${ev.before}', [(a.lat, a.lng), (b.lat, b.lng)], _gapColor, width: 3, dashed: true));
        }
      }
      for (final (i, ev) in r.events.indexed) {
        if (ev is StopEvent) {
          final s = ev.stop;
          final name = _placeName(s.lat, s.lng);
          final now = day.d == _today() && i == r.events.length - 1 && DateTime.now().difference(s.end).inMinutes < 5;
          marks.add(TMark('s-${day.d}-${ev.n}', s.lat, s.lng, MarkKind.stop, n: ev.n,
              title: '$prefix${tr('Stop')} ${ev.n} · $name',
              body: now
                  ? '${tr('Stopped at')} ${fmtTime(s.start)} · ${tr('still here')} (${fmtDur(DateTime.now().difference(s.start).inSeconds.toDouble())})'
                  : '${tr('Stopped at')} ${fmtTime(s.start)} → ${tr('left at')} ${fmtTime(s.end)}\n${tr('Stayed')} ${fmtDur(s.seconds)}'));
        } else if (ev is DriveEvent) {
          final prev = i > 0 ? r.events[i - 1] : null;
          final from = prev is StopEvent ? prev.stop : null;
          final name = from != null ? _placeName(from.lat, from.lng) : _placeName(ev.startLat, ev.startLng);
          final next = i + 1 < r.events.length ? r.events[i + 1] : null;
          final toName = next is StopEvent ? _placeName(next.stop.lat, next.stop.lng) : null;
          marks.add(TMark('st-${day.d}-${ev.from}', from?.lat ?? ev.startLat, from?.lng ?? ev.startLng, MarkKind.start, beside: from != null,
              title: '$prefix${tr('Start')} · $name',
              body: '${tr('Started at')} ${fmtTime(ev.start)}${from != null ? ' · ${tr('after')} ${fmtDur(from.seconds)} ${tr('stop')}' : ''}\n'
                  '${tr('Drove')} ${ev.km.toStringAsFixed(1)} km · ${fmtDur(ev.end.difference(ev.start).inSeconds.toDouble())}${toName != null ? ' → $toName' : ''}'));
        }
      }
    }
    final c = clip;
    if (tab == 'report' && c != null) {
      final (lat, lng, _) = _at(c.pts, clipPos);
      final i = clipPos.floor();
      lines.add(TLine('clip-all', [for (final p in c.pts.sublist(c.a, c.b + 1)) (p.lat, p.lng)], _routeColor.withValues(alpha: .35), width: 7));
      lines.add(TLine('clip', [for (final p in c.pts.sublist(c.a, i + 1)) (p.lat, p.lng), (lat, lng)], _routeColor, width: 7));
      marks.add(TMark('playhead', lat, lng, MarkKind.playhead));
    }
    final pts = _all?.pts ?? const <Pt>[];
    if (tab == 'play' && pts.isNotEmpty) {
      final i = math.min(idx.floor(), pts.length - 1);
      lines.add(TLine('played', [for (final p in pts.take(i + 1)) (p.lat, p.lng)], _routeColor, width: 6));
      marks.add(TMark('playhead', pts[i].lat, pts[i].lng, MarkKind.playhead));
    }
    return (marks, lines);
  }

  // ---------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Admin only.');
    if (err != null && people.isEmpty) return ErrorView(err!, onRetry: _loadPeople);
    _analyze();
    final (marks, lines) = _mapData();

    // Person, tabs and dates stay at the top; the map and lists scroll below them.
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
      Expanded(child: _body(marks, lines)),
    ]);
  }

  Widget _body(List<TMark> marks, List<TLine> lines) {
    return ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(14, 10, 14, 28), children: [
      Container(
        height: tab == 'live' ? 430 : 380,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: AppColors.border), boxShadow: softShadow()),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned.fill(
            child: TrackMap(
              marks: marks,
              lines: lines,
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
              _iconBtn(Icons.my_location, 'Recenter', () => _fit(force: true)),
            ]),
          ),
          if (loadingRoute) const Positioned(right: 12, top: 12, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          if (tab == 'live') Positioned(left: 10, right: 10, bottom: 10, child: _liveSheet()),
          if (tab == 'report' && clip == null) Positioned(left: 10, bottom: 10, child: _legend()),
          if (tab == 'report' && clip != null) Positioned(left: 10, right: 10, bottom: 10, child: _clipBar()),
          if (tab == 'play') Positioned(left: 10, right: 10, bottom: 10, child: _playCard()),
          if (tab == 'maps')
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: _glass(Text(tr('Long-press on the map to add a place here.'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF334155)))),
            ),
        ]),
      ),
      if (tab == 'live') ..._liveBelow(),
      if (tab == 'report') ..._reportBelow(),
      if (tab == 'maps') ..._placesBelow(),
    ]);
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
        _resetClip();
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
        _resetClip();
        _loadRoute();
      }),
      const SizedBox(width: 6),
      seg('7 days', week, () {
        setState(() => week = true);
        _resetClip();
        _loadRoute();
      }),
      const Spacer(),
      InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate: DateTime(2024), lastDate: DateTime.parse(_today()));
          if (d == null) return;
          setState(() => date = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
          _resetClip();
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
            child: Text(lat == null ? '' : _placeName(lat, lng!), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w500)),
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
          item(const MarkWidget(kind: MarkKind.start, small: true), 'Start'),
          const SizedBox(width: 10),
          item(const MarkWidget(kind: MarkKind.stop, small: true), 'Stop'),
          const SizedBox(width: 10),
          item(const Center(child: Text('···', style: TextStyle(color: _gapColor, fontWeight: FontWeight.w900, fontSize: 14, height: .8))), 'No signal'),
        ]),
      ),
    );
  }

  Widget _clipBar() {
    final c = clip!;
    final (_, _, t) = _at(c.pts, clipPos);
    final done = (clipPos - c.a) / math.max(1, c.b - c.a);
    return _glass(
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
      Row(children: [
        SizedBox(
          width: 40,
          height: 40,
          child: FilledButton(
            key: const Key('lt-clip-play'),
            style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), padding: EdgeInsets.zero),
            onPressed: _toggleClip,
            child: Icon(playing ? Icons.pause_rounded : (clipPos >= c.b ? Icons.replay_rounded : Icons.play_arrow_rounded)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const MarkWidget(kind: MarkKind.start, small: true),
              const SizedBox(width: 4),
              Flexible(child: Text(c.from, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700))),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.arrow_forward_rounded, size: 13, color: AppColors.muted)),
              const MarkWidget(kind: MarkKind.stop, small: true),
              const SizedBox(width: 4),
              Flexible(child: Text('${c.n}. ${c.to}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 5),
            ClipRRect(borderRadius: BorderRadius.circular(9), child: LinearProgressIndicator(value: done.clamp(0.0, 1.0), minHeight: 5, color: AppColors.primaryGlow, backgroundColor: AppColors.soft)),
            const SizedBox(height: 4),
            Row(children: [
              Text(fmtTime(c.pts[c.a].t), style: TextStyle(fontSize: 10, color: AppColors.muted)),
              const Spacer(),
              Text(fmtTime(t), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
              const Spacer(),
              Text(fmtTime(c.pts[c.b].t), style: TextStyle(fontSize: 10, color: AppColors.muted)),
            ]),
          ]),
        ),
        IconButton(visualDensity: VisualDensity.compact, tooltip: tr('Close'), onPressed: _closeClip, icon: Icon(Icons.close_rounded, size: 19, color: AppColors.muted)),
      ]),
    );
  }

  /// Stop table: one row per STOP. Tap a row to play the trip that ended there.
  Widget _stopTable() {
    final days = _days;
    TextStyle h() => TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.muted);
    final rows = <Widget>[];
    for (final d in days.reversed) {
      final r = d.r;
      if (days.length > 1) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
          child: Text(_niceDay(d.d), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
        ));
      }
      final evs = r.events;
      var prevStopEnd = -1; // index of the point where the previous stop ended
      var any = false;
      for (var i = 0; i < evs.length; i++) {
        final ev = evs[i];
        if (ev is! StopEvent) continue;
        any = true;
        final s = ev.stop;
        final now = d.d == _today() && i == evs.length - 1 && DateTime.now().difference(s.end).inMinutes < 5;
        // Trip into this stop: from where the previous stop ended (or the day's first fix) to arrival.
        final a = prevStopEnd >= 0 ? prevStopEnd : 0;
        final b = s.from;
        final drives = evs.take(i).whereType<DriveEvent>().where((e) => e.from >= a && e.to <= b).toList();
        final km = drives.fold<double>(0, (x, e) => x + e.km);
        final driveSec = drives.fold<double>(0, (x, e) => x + e.end.difference(e.start).inSeconds);
        final canPlay = b > a;
        final fromName = prevStopEnd >= 0 ? _placeName(r.pts[a].lat, r.pts[a].lng) : tr('Day start');
        final toName = _placeName(s.lat, s.lng);
        final id = 's-${d.d}-${ev.n}';
        final active = clip?.id == id;
        prevStopEnd = s.to;
        rows.add(InkWell(
          key: Key('lt-row-${ev.n}'),
          borderRadius: BorderRadius.circular(10),
          onTap: canPlay ? () => _playClip(_Clip(id, r.pts, a, b, fromName, toName, ev.n)) : () => mapCtl.select(id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            decoration: BoxDecoration(
              color: active ? AppColors.accent.withValues(alpha: .6) : null,
              borderRadius: BorderRadius.circular(10),
              border: Border(bottom: BorderSide(color: AppColors.soft)),
            ),
            child: Row(children: [
              SizedBox(width: 30, height: 30, child: MarkWidget(kind: MarkKind.stop, n: ev.n)),
              const SizedBox(width: 6),
              Expanded(
                flex: 5,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(toName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  if (canPlay && km > 0)
                    Text('🚗 ${fmtDur(driveSec)} · ${km.toStringAsFixed(1)} km', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                ]),
              ),
              SizedBox(width: 44, child: Text(fmtTime(s.start), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              SizedBox(width: 44, child: Text(now ? tr('now') : fmtTime(s.end), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: now ? AppColors.success : null))),
              SizedBox(
                width: 52,
                child: Text(fmtDur(now ? DateTime.now().difference(s.start).inSeconds.toDouble() : s.seconds), textAlign: TextAlign.end, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              ),
              SizedBox(
                width: 28,
                child: canPlay ? Icon(active && playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, size: 22, color: AppColors.primaryGlow) : null,
              ),
            ]),
          ),
        ));
      }
      if (!any) rows.add(Padding(padding: const EdgeInsets.all(8), child: Text(tr('No stops yet.'), style: TextStyle(color: AppColors.muted))));
    }
    return Panel(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Row(children: [
            const SizedBox(width: 36),
            Expanded(flex: 5, child: Text(tr('Place'), style: h())),
            SizedBox(width: 44, child: Text(tr('Arrived'), textAlign: TextAlign.center, style: h())),
            SizedBox(width: 44, child: Text(tr('Left'), textAlign: TextAlign.center, style: h())),
            SizedBox(width: 52, child: Text(tr('Stayed'), textAlign: TextAlign.end, style: h())),
            const SizedBox(width: 28),
          ]),
        ),
        ...rows,
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(tr('Tap a row to play the trip to that stop on the map.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.muted)),
        ),
      ]),
    );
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
      const SizedBox(height: 10),
      _stopTable(),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _stat('Distance', distance.toStringAsFixed(1), unit: 'km', bg: AppColors.card)),
        const SizedBox(width: 7),
        Expanded(child: _stat('Driving', fmtDur(driveSec), bg: AppColors.card)),
        const SizedBox(width: 7),
        Expanded(child: _stat('Stopped', fmtDur(stopped), bg: AppColors.card)),
        const SizedBox(width: 7),
        Expanded(child: _stat('Stops', '$stopCount', bg: AppColors.card)),
      ]),
      const SizedBox(height: 7),
      Row(children: [
        Expanded(child: _stat('Max speed', '${r.maxKmh.round()}', unit: 'km/h', bg: AppColors.card)),
        const SizedBox(width: 7),
        Expanded(child: _stat('Average speed', '${r.avgKmh.round()}', unit: 'km/h', bg: AppColors.card)),
      ]),
      const SizedBox(height: 10),
      Panel(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final d in days.reversed) ...[
            if (days.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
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
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(tr('Tap a row to see it on the map. Tap ✎ to name a place.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.muted)),
          ),
        ]),
      ),
    ];
  }

  List<Widget> _timeline(_Day day) {
    final r = day.r;
    final out = <Widget>[];
    final evs = r.events;
    for (var i = 0; i < evs.length; i++) {
      final ev = evs[i];
      final last = i == evs.length - 1;
      switch (ev) {
        case StopEvent e:
          final s = e.stop;
          final place = PlaceNames.instance.placeAt(s.lat, s.lng);
          final name = _placeName(s.lat, s.lng);
          final now = day.d == _today() && last && DateTime.now().difference(s.end).inMinutes < 5;
          out.add(_evRow(
            id: 's-${day.d}-${e.n}',
            icon: const MarkWidget(kind: MarkKind.stop),
            title: name,
            sub: now ? '${fmtTime(s.start)} → ${tr('now')}' : '${fmtTime(s.start)} → ${fmtTime(s.end)}',
            right: now ? tr('here now') : fmtDur(s.seconds),
            rightSub: now ? fmtDur(DateTime.now().difference(s.start).inSeconds.toDouble()) : tr('stopped'),
            rightColor: now ? AppColors.success : null,
            line: !last,
            onName: () => _editPlace(lat: s.lat, lng: s.lng, place: place, suggestion: place == null ? PlaceNames.instance.nameAt(s.lat, s.lng) : null),
            named: place != null,
          ));
        case DriveEvent d:
          final prev = i > 0 ? evs[i - 1] : null;
          final from = prev is StopEvent ? prev.stop : null;
          out.add(_evRow(
            id: 'st-${day.d}-${d.from}',
            icon: const MarkWidget(kind: MarkKind.start),
            title: '${tr('Start')} · ${from != null ? _placeName(from.lat, from.lng) : _placeName(d.startLat, d.startLng)}',
            sub: fmtTime(d.start),
            line: true,
          ));
          out.add(_note(Icons.directions_car_filled_outlined, '${fmtDur(d.end.difference(d.start).inSeconds.toDouble())} · ${d.km.toStringAsFixed(1)} km'));
        case GapEvent g:
          out.add(_note(Icons.signal_cellular_off_outlined, '${tr('No signal')} · ${fmtTime(g.start)} → ${fmtTime(g.end)}', dashed: true));
      }
    }
    if (out.isEmpty) out.add(Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(tr('No stops yet.'), style: TextStyle(color: AppColors.muted))));
    return out;
  }

  Widget _evRow({required String id, required Widget icon, required String title, required String sub, String? right, String? rightSub, Color? rightColor, bool line = true, VoidCallback? onName, bool named = false}) =>
      InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          mapCtl.select(id);
        },
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 28,
              child: Column(children: [
                SizedBox(width: 28, height: 28, child: icon),
                if (line) Expanded(child: Container(width: 2, margin: const EdgeInsets.only(top: 2), color: AppColors.soft)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12, top: 2),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                    if (onName != null)
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: onName,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Icon(named ? Icons.edit_outlined : Icons.edit_location_alt_outlined, size: 16, color: AppColors.primary),
                        ),
                      ),
                  ]),
                  Text(sub, style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
            ),
            if (right != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(right, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: rightColor)),
                  if (rightSub != null) Text(rightSub, style: TextStyle(fontSize: 10, color: AppColors.muted)),
                ]),
              ),
          ]),
        ),
      );

  Widget _note(IconData i, String t, {bool dashed = false}) => Padding(
        padding: const EdgeInsets.only(left: 38, bottom: 10),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: dashed ? null : AppColors.soft,
              borderRadius: BorderRadius.circular(8),
              border: dashed ? Border.all(color: _gapColor) : null,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(i, size: 14, color: AppColors.muted),
              const SizedBox(width: 5),
              Text(t, style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );

  // ---------------------------------------------------------------- places
  List<Widget> _placesBelow() {
    final places = PlaceNames.instance.places;
    return [
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: Text(tr('Named places'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        FilledButton.icon(
          key: const Key('lt-place-add'),
          onPressed: () async {
            final here = (tracks[AppSession.instance.user?.id]);
            final lat = (here?['last_lat'] as num?)?.toDouble(), lng = (here?['last_lng'] as num?)?.toDouble();
            if (lat == null || lng == null) {
              toast(tr('Long-press on the map to add a place here.'));
              return;
            }
            await _editPlace(lat: lat, lng: lng);
          },
          icon: const Icon(Icons.add_location_alt_outlined, size: 18),
          label: Text(tr('Add my location')),
        ),
      ]),
      const SizedBox(height: 4),
      Text(tr('Shops, warehouse and places visited often. A stop inside a place shows its name in reports.'), style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
      const SizedBox(height: 8),
      if (places.isEmpty) Panel(child: Text(tr('No places yet.'), style: TextStyle(color: AppColors.muted))),
      for (final p in places)
        Panel(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          onTap: () => mapCtl.select('pl-${p.id}'),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(10)),
              child: Icon(Icons.storefront_outlined, size: 18, color: AppColors.accentFg),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${tr('Radius')} ${p.radius} m · ${p.lat.toStringAsFixed(5)}, ${p.lng.toStringAsFixed(5)}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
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
    ];
  }

  Future<void> _editPlace({required double lat, required double lng, TrackPlace? place, String? suggestion}) async {
    final name = TextEditingController(text: place?.name ?? suggestion ?? '');
    var radius = (place?.radius ?? 80).toDouble();
    final saved = await showSheet<bool>(
      context,
      (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr(place == null ? 'Name this place' : 'Edit place'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 4),
            Text('${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('lt-place-name'),
              controller: name,
              autofocus: true,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: tr('Place name'), hintText: tr('e.g. Shop 1 – Waly Al Ahd')),
            ),
            Row(children: [
              Text(tr('Radius'), style: const TextStyle(fontWeight: FontWeight.w600)),
              Expanded(child: Slider(value: radius, min: 30, max: 300, divisions: 27, label: '${radius.round()} m', onChanged: (v) => set(() => radius = v))),
              SizedBox(width: 52, child: Text('${radius.round()} m', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
            Text(tr('Stops within this distance get this name.'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('lt-place-save'),
              onPressed: () async {
                if (name.text.trim().isEmpty) {
                  toast(tr('Enter a name'), error: true);
                  return;
                }
                try {
                  await PlaceNames.instance.save(id: place?.id, name: name.text, lat: place?.lat ?? lat, lng: place?.lng ?? lng, radius: radius.round());
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  toastError(e);
                }
              },
              child: Text(tr('Save')),
            ),
          ]),
        ),
      ),
    );
    if (saved == true) toast(tr('Place saved'));
  }

  // ---------------------------------------------------------------- full screen
  Future<void> _openFull() async {
    final ctl = TrackMapController();
    final selEmp = people.where((e) => e['user_id'] == sel).firstOrNull;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) {
        final (marks, lines) = _mapData();
        return Scaffold(
          body: Stack(children: [
            Positioned.fill(child: TrackMap(marks: marks, lines: lines, controller: ctl, onReady: () => ctl.fit(_boundsPoints()))),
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
                  const Spacer(),
                  Align(alignment: Alignment.centerLeft, child: _iconBtn(Icons.my_location, 'Recenter', () => ctl.fit(_boundsPoints()))),
                  if (tab == 'report') ...[const SizedBox(height: 10), Align(alignment: Alignment.centerLeft, child: _legend())],
                ]),
              ),
            ),
          ]),
        );
      },
    ));
    if (mounted) setState(() {});
  }
}
