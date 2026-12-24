// Port of src/routes/_app/activity.tsx (business activity feed from entity_history).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show CountOption;

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import '../core/log.dart';

part 'activity_view.dart';

const _entityLabel = {
  'rba_user_roles': 'Employee Role Access',
  'employee_login': 'Employee Login Account',
  'vault_documents': 'Vault Document',
  'vault_transactions': 'Vault Transaction',
  'transactions': 'Transaction',
  'shop_entries': 'Shop Entry',
  'shop_sales': 'Sale',
  'shop_purchases': 'Purchase',
  'shop_products': 'Product',
  'warehouse_ledger': 'Warehouse Entry',
  'warehouse_items': 'Stock Item',
  'employee_entries': 'Employee Payment',
  'employees': 'Employee',
  'shops': 'Shop',
  'cashiers': 'Cashier',
  'categories': 'Category',
  'sub_categories': 'Sub-category',
  'parties': 'Party',
  'daily_closings': 'Daily Closing',
  'monthly_closings': 'Monthly Closing',
  'company_transactions': 'Company Transaction',
  'pos_payments': 'Customer Payment',
  'pos_customers': 'Customer',
};

const _fieldLabel = {
  'amount': 'Amount',
  'type': 'Type',
  'category': 'Category',
  'subcategory': 'Sub-category',
  'notes': 'Notes',
  'note': 'Note',
  'txn_date': 'Date',
  'payment_method': 'Payment',
  'shop_id': 'Shop',
  'cashier_id': 'Cashier',
  'attachment_url': 'Attachment',
  'name': 'Name',
  'phone': 'Phone',
  'entry_type': 'Entry type',
  'cash_sale': 'Cash sale',
  'pos_sale': 'POS sale',
  'bank_sale': 'Bank sale',
  'credit_sale': 'Credit sale',
  'purchase_amount': 'Purchase amount',
  'withdraw_amount': 'Withdraw amount',
  'expense_amount': 'Expense amount',
  'paid_amount': 'Paid',
  'due_amount': 'Due',
  'price': 'Price',
  'stock': 'Stock',
  'status': 'Status',
  'is_deleted': 'Deleted',
  'customer_name': 'Customer',
  'supplier_name': 'Supplier',
  'invoice_number': 'Invoice',
  'total': 'Total',
  'discount': 'Discount',
  'tax': 'Tax',
  'items': 'Products',
  'salary': 'Salary',
  'kind': 'Kind',
  'method': 'Method',
};

String businessName(String entity, Map? snap) {
  dynamic get(String k) {
    final v = snap?[k];
    if (v is Map && v.containsKey('to')) return v['to'] ?? v['from'];
    return v;
  }

  String t(String k) => '${get(k) ?? ''}'.toLowerCase();
  switch (entity) {
    case 'transactions':
      return const {
            'cash_in': 'Cash In',
            'cash_out': 'Cash Out',
            'bank_withdraw': 'Bank Withdraw',
            'purchase': 'Warehouse Purchase',
            'expense': 'Expense',
            'supervisor_payment': 'Supervisor Payment',
            'adjustment': 'Adjustment'
          }[t('type')] ??
          'Transaction';
    case 'shop_entries':
      return const {'sale': 'Shop Sale', 'purchase': 'Shop Purchase', 'withdraw': 'Bank Withdraw', 'expense': 'Shop Expense'}[t('entry_type')] ?? 'Shop Entry';
    case 'warehouse_ledger':
      return const {
            'warehouse_sale': 'Warehouse Sale',
            'warehouse_purchase': 'Warehouse Purchase',
            'payment_received': 'Payment Received',
            'supplier_payment': 'Supplier Payment'
          }[t('entry_type')] ??
          'Warehouse Entry';
    case 'employee_entries':
      return t('entry_type') == 'given'
          ? 'Employee Payment Given'
          : t('entry_type') == 'received'
              ? 'Employee Payment Received'
              : 'Employee Payment';
    case 'company_transactions':
      return t('type') == 'income'
          ? 'Company Income'
          : t('type') == 'expense'
              ? 'Company Expense'
              : 'Company Transaction';
    case 'pos_payments':
      return t('kind') == 'payment_in'
          ? 'Payment In'
          : t('kind') == 'payment_out'
              ? 'Payment Out'
              : 'Customer Payment';
  }
  return _entityLabel[entity] ?? entity;
}
