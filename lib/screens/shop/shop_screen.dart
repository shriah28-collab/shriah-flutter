// Port of src/routes/_app/shop.tsx (list, summary cards, filters, detail).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/share_card.dart';
import '../../ui/widgets.dart';
import '../shell.dart';
import 'shop_data.dart';
import 'shop_export.dart';
import 'shop_form.dart';
import 'shop_report.dart';
import 'shop_import.dart';
import '../../core/offline_query.dart';
import '../../ui/offline_bar.dart';
import '../../logic/shop_totals.dart';
import '../../ui/load_state.dart';
import '../../ui/kept_pages.dart';
import '../../data/books.dart';

part 'shop_view.dart';
part 'shop_dashed_edge.dart';

const _shopTones = [
  Color(0xFFC026D3),
  Color(0xFF0891B2),
  Color(0xFF65A30D),
  Color(0xFF7C3AED),
  Color(0xFFEAB308),
  Color(0xFF0F766E),
  Color(0xFFDB2777),
  Color(0xFF475569),
];
