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

part 'live_tracking_view.dart';
part 'live_tracking_place_editor.dart';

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
