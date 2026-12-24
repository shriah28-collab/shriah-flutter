import 'dart:convert';
// Port of src/components/transaction-dialog.tsx (New sale / New purchase / Edit purchase).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/scanner.dart';
import '../../logic/money.dart';
import '../../ui/widgets.dart';
import 'invoice.dart';
import 'wh_data.dart';
import '../../core/num_input.dart';
import '../../logic/sale_math.dart';
import '../../ui/unsaved.dart';
import '../../core/log.dart';
import '../../data/books.dart';

part 'pos_view.dart';
part 'pos_cart_line.dart';

class PosLine {
  String productId, name;
  double qty, price, cost;
  double freeQty;
  String? imageUrl;
  double? stock;
  PosLine(this.productId, this.name, this.qty, this.price, {this.cost = 0, this.freeQty = 0, this.imageUrl, this.stock});
  double get paidQty => (qty - freeQty) < 0 ? 0 : qty - freeQty;
  Map<String, dynamic> toJson() => {
        'product_id': productId,
        'name': name,
        'qty': qty,
        if (freeQty > 0) 'free_qty': freeQty,
        'price': price,
        'cost': cost,
        'image_url': imageUrl,
        if (stock != null) 'stock': stock,
      };
}

Future<bool> openPos(BuildContext context, String kind, {String? editId, Map<String, dynamic>? initial}) async =>
    await pushSheet<bool>(context, (_) => PosScreen(kind: kind, editId: editId, initial: initial)) == true;
