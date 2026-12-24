// Port of src/routes/_app/price-compare.tsx + components/price-compare/* + lib/price-compare/queries.ts (web 2026-12-13: cleaner list and
// product page, Company wording, companies from Purchase Tax, Add Another Company Price, editor + time, Back closes the product).
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/company_dir.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/pc_memos.dart';
import '../core/pc_search.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/log.dart';
import '../core/theme.dart';
import '../logic/price_compare.dart';
import '../logic/price_search.dart';
import '../ui/attachments.dart';
import '../ui/memo_view.dart';
import '../ui/scanner.dart';
import '../ui/share_card.dart';
import '../ui/tutorial.dart';
import '../ui/voice.dart';
import '../ui/widgets.dart';
import 'purchase_tax_screen.dart' show supplierForm;
import '../ui/offline_bar.dart';
import 'price_compare_import.dart';
import 'price_compare_invoice_rules.dart';
import 'price_compare_tools.dart';
import '../core/image_store.dart';
import '../core/num_input.dart';

part 'price_compare_view.dart';
part 'price_compare_record_form.dart';
part 'price_compare_product_form.dart';

const productImagesBucket = 'shop-product-images';

/// uploadProductImage / uploadAttachmentFile (public bucket shop-product-images).
Future<String> uploadProductFile(PickedFile f, {String prefix = ''}) async {
  final ext = f.ext == 'pdf' ? 'pdf' : 'jpg';
  final path = '$prefix${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30).toRadixString(36)}.$ext';
  await db.storage
      .from(productImagesBucket)
      .uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: ext == 'pdf' ? 'application/pdf' : 'image/jpeg', cacheControl: '31536000'));
  final url = db.storage.from(productImagesBucket).getPublicUrl(path);
  if (ext != 'pdf') await ImageStore.remember(url, f.bytes); // the photo shows at once, also offline
  return url;
}

/// White background instead of the shelf behind the product (same service as the web cleanProductImage).
/// When it does not work the original photo is kept.
Future<String> cleanProductPhoto(String url, {bool quiet = false}) async {
  try {
    final r = await http
        .get(Uri.parse('https://shriah.shop/cdn-cgi/image/segment=foreground,background=white,fit=pad,width=1000,height=1000,quality=88,format=jpeg/$url'))
        .timeout(const Duration(seconds: 25));
    if (r.statusCode != 200 || !(r.headers['content-type'] ?? '').startsWith('image/')) throw Exception('clean photo ${r.statusCode}');
    return await uploadProductFile(PickedFile('clean.jpg', r.bodyBytes), prefix: 'clean-');
  } catch (e, st) {
    logError('clean photo', e, st);
    if (!quiet) toast('Kept the original photo (background could not be removed)');
    return url;
  }
}

class PriceCompareScreen extends StatefulWidget {
  const PriceCompareScreen({super.key});
  @override
  State<PriceCompareScreen> createState() => _PriceCompareScreenState();
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2026-12-12" → "12 Dec".
String _shortDate(dynamic ymdv) {
  final v = '${ymdv ?? ''}';
  if (v.length < 10) return v.isEmpty ? '—' : v;
  final m = int.tryParse(v.substring(5, 7)) ?? 0;
  return '${v.substring(8, 10)} ${m >= 1 && m <= 12 ? _months[m - 1] : v.substring(5, 7)}';
}

/// ISO time → "11 Dec 4:20 PM" in Saudi time.
String _riyadhClock(dynamic iso) {
  final t = DateTime.tryParse('${iso ?? ''}')?.toUtc().add(const Duration(hours: 3));
  if (t == null) return '';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '${t.day.toString().padLeft(2, '0')} ${_months[t.month - 1]} $h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

const _orange = Color(0xFFC2410C);

/// Price Compare company names (old records) + Purchase Tax companies (listSuppliers).
Future<List<String>> pcCompanyNames() async {
  final set = <String>{};
  for (final r in await fetchAllRows(() => db.from('price_compare_records').select('supplier_name').not('supplier_name', 'is', null).order('id'))) {
    if ('${r['supplier_name'] ?? ''}'.isNotEmpty) set.add('${r['supplier_name']}');
  }
  try {
    for (final n in (await db.rpc('price_compare_company_names') as List? ?? [])) {
      final name = n is String ? n : (n is Map ? n['price_compare_company_names'] : null);
      if (name != null && '$name'.isNotEmpty) set.add('$name');
    }
  } catch (e, st) {
    logError('price compare company names', e, st);
  }
  return set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}
