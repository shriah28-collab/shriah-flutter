// New / edit shop entry + delivery entry (the bottom sheet form of src/routes/_app/shop.tsx).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/widgets.dart';
import 'shop_data.dart';
import '../../core/log.dart';
import '../../core/num_input.dart';
import '../../logic/shop_totals.dart';
import '../../data/books.dart';

part 'shop_form_entry_form.dart';

const _draftKey = 'shop_entry_draft_v1';
const lastShopKey = 'shop_last_shop_v1';
