// Import from Invoice → Check prices (web components/price-compare/invoice-import-dialog.tsx), typed lines.
// Reading the photo with AI is not here yet. Every line is saved on its own, in one database transaction:
// saved lines leave the list, lines that failed stay for another try and are never saved twice.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart' show ImagePicker;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ui/lucide.dart';
import '../core/calc.dart' show fetchAllRows, rows;
import '../core/company_dir.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/pc_memos.dart';
import '../core/pc_search.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/price_compare.dart';
import '../logic/price_import.dart';
import '../logic/price_search.dart';
import '../ui/attachments.dart';
import '../ui/doc_scan.dart';
import '../ui/memo_view.dart';
import '../ui/scanner.dart';
import '../ui/widgets.dart';
import 'price_compare_screen.dart' show cleanProductPhoto, pcCompanyNames, uploadProductFile;
import 'price_compare_tools.dart' show pcThumb, pickPcProduct;
import 'purchase_tax_screen.dart' show ptEntryFromInvoice, supplierForm;
import '../core/num_input.dart';

part 'price_compare_import_view.dart';
part 'price_compare_import_history.dart';

const _green = AppColors.success, _amber = AppColors.warning, _blue = Color(0xFF0369A1);

/// A line on the screen: its data and the text boxes that edit it.
class _Card {
  final ImportLine l;
  late final name = TextEditingController(text: l.name), price = TextEditingController(text: l.price), sale = TextEditingController(text: l.sale);
  late final barcode = TextEditingController(text: l.barcode), pack = TextEditingController(text: '${l.pack ?? ''}');
  Timer? wait;
  bool ticked = false; // the person chose the tick; it is not changed automatically any more
  bool photo = false;
  Map<String, dynamic>? barcodeOwner;
  _Card(this.l);
  void dispose() {
    wait?.cancel();
    for (final c in [name, price, sale, barcode, pack]) {
      c.dispose();
    }
  }
}
