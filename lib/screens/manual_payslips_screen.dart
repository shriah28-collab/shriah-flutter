// Port of src/components/manual-payslips.tsx — slips typed by hand, kept on the device, saved lists in manual_payslip_batches.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/share_card.dart';
import '../ui/widgets.dart';
import 'payslip_pdf.dart';
import '../core/log.dart';
import '../core/num_input.dart';
import '../ui/unsaved.dart';

part 'manual_payslips_view.dart';
part 'manual_payslips_slip_editor.dart';

const _key = 'manual-payslips-v1';
const _fields = ['id', 'name', 'shopId', 'iqama', 'salary', 'ot', 'bonus', 'thisDue', 'prev', 'advance', 'phone'];

String _uid() => '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
Map<String, String> _blank() => {for (final f in _fields) f: '', 'id': _uid()};
double _n(String? v) => parseNum(v ?? '') ?? 0;
double _r2(num v) => (v * 100).round() / 100;
String _m(num v) => num2(v);
