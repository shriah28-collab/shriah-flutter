import 'dart:math' as math;

/// One location fix from emp_locations.
class Pt {
  final double lat, lng;
  final DateTime t;
  final double? speed; // m/s
  final double? acc; // metres
  Pt(this.lat, this.lng, this.t, this.speed, [this.acc]);
}

/// A place where the phone stayed (STOP sign). [from]..[to] are indexes into the route.
class Stop {
  final double lat, lng, seconds;
  final DateTime start, end;
  final int from, to;
  Stop(this.lat, this.lng, this.start, this.end, this.seconds, this.from, this.to);
}

sealed class TrackEvent {
  DateTime get start;
  DateTime get end;
}

class StopEvent extends TrackEvent {
  final Stop stop;
  final int n; // 1-based stop number
  StopEvent(this.stop, this.n);
  @override
  DateTime get start => stop.start;
  @override
  DateTime get end => stop.end;
}

/// Moving between two stops. [startLat]/[startLng] = where the START sign goes.
class DriveEvent extends TrackEvent {
  @override
  final DateTime start, end;
  final double km, startLat, startLng;
  final int from, to;
  DriveEvent(this.start, this.end, this.km, this.startLat, this.startLng, this.from, this.to);
}

/// No points arrived (phone off, no internet, GPS off).
class GapEvent extends TrackEvent {
  @override
  final DateTime start, end;
  final int before, after;
  GapEvent(this.start, this.end, this.before, this.after);
}

class TrackReport {
  final double distanceKm, maxKmh, avgKmh, movingSec, stoppedSec;
  final int points;
  final List<Stop> stops;
  final List<TrackEvent> events;
  final List<Pt> pts; // cleaned, time-ordered fixes; event indexes point into this list
  TrackReport(this.distanceKm, this.maxKmh, this.avgKmh, this.movingSec, this.stoppedSec, this.points, this.stops, this.events, this.pts);
}

/// Stay radius: GPS drifts 10-15 m (sometimes more) while the phone lies still.
const stopRadiusM = 35.0;

/// Minimum stay that counts as a stop (shorter = traffic light or jam).
const minStopSec = 180;

/// No point for this long = "no signal".
const gapSec = 600;

/// Fixes worse than this are ignored.
const maxAccuracyM = 100.0;

double meters(double aLat, double aLng, double bLat, double bLng) {
  const r = math.pi / 180, R = 6371000.0;
  final h = math.pow(math.sin((bLat - aLat) * r / 2), 2) + math.cos(aLat * r) * math.cos(bLat * r) * math.pow(math.sin((bLng - aLng) * r / 2), 2);
  return 2 * R * math.asin(math.sqrt(h));
}

double _m(Pt a, Pt b) => meters(a.lat, a.lng, b.lat, b.lng);
double _sec(Pt a, Pt b) => b.t.difference(a.t).inMilliseconds / 1000;

/// Drops fixes with a poor accuracy and keeps time order.
List<Pt> cleanPoints(List<Pt> pts) {
  final out = [
    for (final p in pts)
      if (p.acc == null || p.acc! <= maxAccuracyM) p
  ];
  out.sort((a, b) => a.t.compareTo(b.t));
  return out;
}

double? pointKmh(List<Pt> pts, int i) {
  final p = pts[i];
  if (p.speed != null && p.speed! > 0 && p.speed! < 56) return p.speed! * 3.6;
  if (i == 0) return null;
  final dt = _sec(pts[i - 1], p);
  if (dt < 2) return null;
  return _m(pts[i - 1], p) / dt * 3.6;
}

/// A stop = the phone stayed within [stopRadiusM] of the stay's centre for [minStopSec] or more.
/// One stray fix (GPS jump) does not end a stop: it ends only when two fixes in a row are outside,
/// so a single jump never creates a fake START/STOP pair.
List<Stop> findStops(List<Pt> pts) {
  final raw = <Stop>[];
  var i = 0;
  while (i < pts.length) {
    var la = pts[i].lat, ln = pts[i].lng, c = 1, j = i;
    while (j + 1 < pts.length) {
      final cl = la / c, cn = ln / c;
      final next = pts[j + 1];
      if (meters(cl, cn, next.lat, next.lng) < stopRadiusM) {
        j++;
        la += next.lat;
        ln += next.lng;
        c++;
        continue;
      }
      if (j + 2 < pts.length) {
        final after = pts[j + 2];
        if (meters(cl, cn, after.lat, after.lng) < stopRadiusM && _sec(pts[j], after) < gapSec * 2) {
          j += 2;
          la += after.lat;
          ln += after.lng;
          c++;
          continue;
        }
      }
      break;
    }
    final sec = _sec(pts[i], pts[j]);
    if (j > i && sec >= minStopSec) {
      raw.add(Stop(la / c, ln / c, pts[i].t, pts[j].t, sec, i, j));
      i = j + 1;
    } else {
      i++;
    }
  }
  // Two stays a few metres apart with only a short break between them are one stop.
  final out = <Stop>[];
  for (final s in raw) {
    final l = out.isEmpty ? null : out.last;
    if (l != null && meters(l.lat, l.lng, s.lat, s.lng) < stopRadiusM * 2.3 && s.start.difference(l.end).inSeconds < gapSec) {
      final sec = s.end.difference(l.start).inMilliseconds / 1000;
      out[out.length - 1] = Stop(l.lat, l.lng, l.start, s.end, sec, l.from, s.to);
    } else {
      out.add(s);
    }
  }
  return out;
}

TrackReport analyze(List<Pt> input) {
  final pts = cleanPoints(input);
  final stops = findStops(pts);
  final inStop = List<int>.filled(pts.length, -1);
  for (var si = 0; si < stops.length; si++) {
    for (var k = stops[si].from; k <= stops[si].to; k++) {
      inStop[k] = si;
    }
  }

  // Distance, speed and moving time: only between fixes that are not inside the same stop.
  final segKm = List<double>.filled(pts.length, 0);
  var dist = 0.0, moving = 0.0, max = 0.0;
  for (var i = 1; i < pts.length; i++) {
    if (inStop[i] != -1 && inStop[i] == inStop[i - 1]) continue;
    final dt = _sec(pts[i - 1], pts[i]);
    if (dt <= 0 || dt > gapSec) continue;
    final d = _m(pts[i - 1], pts[i]);
    if (d / dt * 3.6 > 200) continue;
    segKm[i] = d / 1000;
    dist += d;
    moving += dt;
    final v = pointKmh(pts, i);
    if (v != null && v <= 200 && v > max) max = v;
  }

  // Timeline: STOP, then (START + drive) or a no-signal gap, then the next STOP ...
  final events = <TrackEvent>[];
  void movement(int a, int b) {
    // Points a..b are outside stops (a = last point of the previous stop, b = first of the next).
    if (b <= a) return;
    var segStart = a;
    for (var k = a + 1; k <= b; k++) {
      final dt = _sec(pts[k - 1], pts[k]);
      if (dt > gapSec) {
        if (k - 1 > segStart) _addDrive(events, pts, segKm, segStart, k - 1);
        events.add(GapEvent(pts[k - 1].t, pts[k].t, k - 1, k));
        segStart = k;
      }
    }
    if (b > segStart) _addDrive(events, pts, segKm, segStart, b);
  }

  if (pts.isNotEmpty) {
    var prevEnd = 0;
    for (var si = 0; si < stops.length; si++) {
      final s = stops[si];
      movement(prevEnd, s.from);
      events.add(StopEvent(s, si + 1));
      prevEnd = s.to;
    }
    movement(prevEnd, pts.length - 1);
  }

  final stopped = stops.fold<double>(0, (a, s) => a + s.seconds);
  return TrackReport(dist / 1000, max, moving > 0 ? dist / moving * 3.6 : 0, moving, stopped, pts.length, stops, events, pts);
}

void _addDrive(List<TrackEvent> events, List<Pt> pts, List<double> segKm, int a, int b) {
  var km = 0.0;
  for (var k = a + 1; k <= b; k++) {
    km += segKm[k];
  }
  if (km < 0.05 && _sec(pts[a], pts[b]) < minStopSec) return; // tiny wobble between two stops
  events.add(DriveEvent(pts[a].t, pts[b].t, km, pts[a].lat, pts[a].lng, a, b));
}

String fmtDur(double sec) {
  final m = (sec / 60).round();
  if (m < 60) return '$m min';
  return '${m ~/ 60}h ${'${m % 60}'.padLeft(2, '0')}m';
}
