// Port of src/routes/_app/daily-closing.tsx
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/share_card.dart';
import '../ui/widgets.dart';
import 'closing_assistant.dart';
import '../logic/daily_closing.dart';
import '../logic/money.dart';
import '../core/num_input.dart';
import '../ui/load_state.dart';
import '../ui/unsaved.dart';
import '../data/books.dart';

part 'daily_closing_view.dart';

const _warehouseTarget = 'Wholesale';

const _amber = AppColors.warning;

class DailyClosingScreen extends StatefulWidget {
  const DailyClosingScreen({super.key});
  @override
  State<DailyClosingScreen> createState() => _DailyClosingScreenState();
}

class _Holder {
  String name;
  double amount;
  _Holder(this.name, this.amount);
}

class _Day {
  late List<Map<String, dynamic>> shopEntries, whEntries, empEntries, tomorrowPurchases, txns, shops, closings;
  Map<String, dynamic>? prev, existing;
}
