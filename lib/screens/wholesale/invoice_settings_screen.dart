// Port of src/routes/_app/invoice-settings.tsx. ZATCA device onboarding (private keys, CSID) stays on the
// server/web; everything stored in invoice_settings and zatca_seller_profile is editable here.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/lucide.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../shell.dart';
import '../../ui/unsaved.dart';

part 'invoice_settings_view.dart';

const _sellerReq = [
  ['legal_name', 'Legal business name'],
  ['vat_number', 'VAT registration number'],
  ['cr_number', 'CR / registration number'],
  ['building_no', 'Building number (4 digits)'],
  ['street', 'Street'],
  ['district', 'District'],
  ['city', 'City'],
  ['postal_code', 'Postal code (5 digits)'],
  ['country', 'Country code'],
];
const _sellerOpt = [
  ['legal_name_ar', 'Arabic business name'],
  ['additional_address', 'Additional address'],
  ['phone', 'Phone'],
  ['email', 'Email'],
  ['website', 'Website'],
  ['logo_url', 'Logo image link']
];
const _a4Cols = [
  ('no', '#', false),
  ('name', 'Product / Service', true),
  ('sku', 'SKU', false),
  ('description', 'Description', false),
  ('qty', 'Quantity', true),
  ('unit', 'Unit', false),
  ('unit_price', 'Unit Price', false),
  ('discount', 'Discount', false),
  ('taxable', 'Taxable Amount', false),
  ('vat_pct', 'VAT %', false),
  ('vat', 'VAT Amount', false),
  ('total', 'Line Total', true),
];
const _am80Fields = [
  ('name', 'Product', true),
  ('sku', 'SKU', false),
  ('qty', 'Quantity', true),
  ('unit_price', 'Unit Price', false),
  ('vat', 'VAT', false),
  ('total', 'Line Total', true)
];

List<Map<String, dynamic>> _normCols(dynamic saved, List<(String, String, bool)> cat) {
  final list = <Map<String, dynamic>>[
    for (final c in (saved is List ? saved : const []))
      if (c is Map && cat.any((k) => k.$1 == c['key'])) {'key': c['key'], 'on': c['on'] == true},
  ];
  for (final k in cat) {
    if (!list.any((c) => c['key'] == k.$1)) list.add({'key': k.$1, 'on': true});
  }
  return [
    for (final c in list) {'key': c['key'], 'on': cat.firstWhere((k) => k.$1 == c['key']).$3 ? true : c['on'] == true}
  ];
}

bool isValidVat(String? v) => RegExp(r'^3\d{13}3$').hasMatch(v ?? '');

const _sections = [
  ('overview', 'Overview'),
  ('business', 'Business Information'),
  ('footer', 'Footer & Terms'),
  ('balance', 'Customer Balance'),
  ('columns', 'Invoice Columns'),
  ('numbering', 'Invoice Numbering'),
  ('tax', 'VAT & Tax'),
  ('a4', 'A4 Invoice Design'),
  ('am80', '88mm Invoice'),
  ('notes', 'Credit & Debit Notes'),
  ('payments', 'Payments & Terms'),
  ('zatca', 'ZATCA / FATOORA'),
  ('automation', 'Automation'),
  ('permissions', 'Permissions & Security'),
  ('validation', 'Validation & Readiness'),
  ('history', 'Settings History'),
];
