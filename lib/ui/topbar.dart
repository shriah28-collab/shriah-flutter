// Port of working-date-pill.tsx, notification-bell.tsx (+ use-order-notifications) and a lean global-search.tsx.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'widgets.dart';
import '../core/log.dart';
import '../core/rules.dart';
import '../screens/wholesale/wholesale_screen.dart';
import '../screens/wholesale/products_screen.dart';
import '../screens/shop/shop_screen.dart';
import '../screens/company_transactions_screen.dart';
import '../screens/employees/employees_screen.dart';
import '../screens/pages.dart';

// ---------------- Working date ----------------
class WorkingDateChip extends StatelessWidget {
  const WorkingDateChip({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: WorkingDate.instance,
      builder: (context, _) {
        final w = WorkingDate.instance;
        final d = DateTime.parse(w.date);
        return Tooltip(
          message: '${tr('Working date')}: ${DateFormat('d MMM yyyy').format(d)}',
          child: InkWell(
            key: const Key('working-date'),
            borderRadius: BorderRadius.circular(99),
            onTap: () => _open(context),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: w.isToday ? AppColors.soft.withValues(alpha: .4) : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: w.isToday ? AppColors.border.withValues(alpha: .6) : const Color(0xFFFCD34D)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: w.isToday ? AppColors.success : AppColors.warning)),
                const SizedBox(width: 6),
                Text('${d.day}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: w.isToday ? AppColors.foreground : AppColors.warning)),
              ]),
            ),
          ),
        );
      },
    );
  }

  Future<void> _open(BuildContext context) async {
    final w = WorkingDate.instance;
    final now = DateTime.parse(riyadhToday());
    await showSheet(context, (c) {
      void pick(DateTime d) {
        w.set(ymd(d));
        Navigator.pop(c);
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(tr('WORKING DATE'), style: TextStyle(fontSize: 12, letterSpacing: 1.2, color: AppColors.muted, fontWeight: FontWeight.w600)),
        Text(tr('All dashboard cards refresh for this date.')),
        if (!w.isToday) Padding(padding: const EdgeInsets.only(top: 4), child: Pill(tr('Viewing Historical Data'), color: AppColors.warning)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => pick(now), child: Text(tr('Today')))),
          const SizedBox(width: 6),
          Expanded(child: OutlinedButton(onPressed: () => pick(now.subtract(const Duration(days: 1))), child: Text(tr('Yesterday')))),
          const SizedBox(width: 6),
          Expanded(child: OutlinedButton(onPressed: () => pick(DateTime(now.year, now.month, 0)), child: Text(tr('Month end')))),
        ]),
        CalendarDatePicker(
          initialDate: DateTime.parse(w.date),
          firstDate: DateTime(2020),
          lastDate: DateTime(now.year + 1, 12, 31),
          onDateChanged: pick,
        ),
        Row(children: [
          Expanded(child: Text('${tr('Today')}: ${DateFormat('d MMM yyyy').format(now)}', style: TextStyle(fontSize: 12, color: AppColors.muted))),
          TextButton.icon(
            onPressed: w.isToday
                ? null
                : () {
                    w.resetToToday();
                    Navigator.pop(c);
                  },
            icon: const Icon(Lucide.rotateCcw, size: 16),
            label: Text(tr('Reset')),
          ),
        ]),
      ]);
    });
  }
}

// ---------------- Order notifications ----------------
class OrderNotice {
  final String id, orderId, customer, mobile, status, createdAt;
  final int orderNumber, itemCount;
  final double total;
  bool read;
  OrderNotice(
      {required this.id,
      required this.orderId,
      required this.orderNumber,
      required this.customer,
      required this.mobile,
      required this.total,
      required this.itemCount,
      required this.status,
      required this.createdAt,
      this.read = false});

  Map<String, dynamic> toJson() => {
        'id': id,
        'orderId': orderId,
        'orderNumber': orderNumber,
        'customer': customer,
        'mobile': mobile,
        'total': total,
        'itemCount': itemCount,
        'status': status,
        'createdAt': createdAt,
        'read': read
      };
  static OrderNotice fromJson(Map m) => OrderNotice(
        id: '${m['id']}',
        orderId: '${m['orderId']}',
        orderNumber: toNum(m['orderNumber']).toInt(),
        customer: '${m['customer']}',
        mobile: '${m['mobile'] ?? ''}',
        total: toNum(m['total']).toDouble(),
        itemCount: toNum(m['itemCount']).toInt(),
        status: '${m['status'] ?? 'pending'}',
        createdAt: '${m['createdAt']}',
        read: m['read'] == true,
      );
}

class OrderNotifications extends ChangeNotifier {
  OrderNotifications._();
  static final OrderNotifications instance = OrderNotifications._();
  static const _key = 'erp_order_notifications_v1';
  static const _muteKey = 'erp_order_notifications_muted';
  static const _max = 50;

  List<OrderNotice> items = [];
  bool muted = false;
  String whatsapp = '0553687388';
  String? _user;
  RealtimeChannel? _ch;
  final _seen = <String>{};

  int get unread => items.where((n) => !n.read).length;

  Future<void> start() async {
    final uid = AppSession.instance.access?.userId;
    if (uid == null || uid == _user) return;
    await stop();
    _user = uid;
    final p = await SharedPreferences.getInstance();
    muted = p.getString(_muteKey) == '1';
    try {
      final raw = jsonDecode(p.getString('$_key:$uid') ?? '[]') as List;
      items = raw.take(_max).map((e) => OrderNotice.fromJson(e as Map)).toList();
    } catch (_) {
      items = [];
    }
    _seen
      ..clear()
      ..addAll(items.map((n) => n.orderId));
    notifyListeners();
    try {
      final s = await db.from('app_settings').select('store_whatsapp').eq('id', 1).maybeSingle();
      if ('${s?['store_whatsapp'] ?? ''}'.isNotEmpty) whatsapp = '${s!['store_whatsapp']}';
    } catch (e, st) {
      logError('topbar:146', e, st);
    }
    _ch = db
        .channel('shop_orders_alerts')
        .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'shop_orders',
            callback: (payload) {
              final row = payload.newRecord;
              if (row.isEmpty || row['is_deleted'] == true) return;
              try {
                _push(row);
              } catch (e, st) {
                logError('topbar:154', e, st);
              }
            })
        .subscribe();
  }

  Future<void> stop() async {
    if (_ch != null) await db.removeChannel(_ch!);
    _ch = null;
    _user = null;
    items = [];
  }

  void _push(Map<String, dynamic> row) {
    final orderId = '${row['id']}';
    if (_seen.contains(orderId)) return;
    _seen.add(orderId);
    final its = (row['items'] as List?) ?? [];
    var count = its.fold<num>(0, (s, it) => s + (toNum((it as Map?)?['qty']) == 0 ? 1 : toNum(it?['qty']))).toInt();
    if (count == 0) count = its.length;
    final n = OrderNotice(
      id: '$orderId-${DateTime.now().millisecondsSinceEpoch}',
      orderId: orderId,
      orderNumber: toNum(row['order_number']).toInt(),
      customer: '${row['customer_name'] ?? 'Customer'}',
      mobile: '${row['customer_mobile'] ?? ''}',
      total: toNum(row['total']).toDouble(),
      itemCount: count,
      status: '${row['status'] ?? 'pending'}',
      createdAt: '${row['created_at'] ?? DateTime.now().toUtc().toIso8601String()}',
    );
    items = [n, ...items].take(_max).toList();
    _save();
    notifyListeners();
    toast('🛒 ${tr('New Wholesale Order')} #${n.orderNumber} · ${n.customer} — SAR ${n.total.toStringAsFixed(2)}');
  }

  Future<void> _save() async {
    if (_user == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setString('$_key:$_user', jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<void> setMuted(bool v) async {
    muted = v;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_muteKey, v ? '1' : '0');
  }

  void markAllRead() {
    for (final n in items) {
      n.read = true;
    }
    _save();
    notifyListeners();
  }

  void markRead(String id) {
    for (final n in items.where((n) => n.id == id)) {
      n.read = true;
    }
    _save();
    notifyListeners();
  }

  void clear() {
    items = [];
    _save();
    notifyListeners();
  }

  static String normalizeWA(String num) {
    final d = num.replaceAll(RegExp(r'\D'), '');
    if (d.isEmpty) return '';
    if (d.startsWith('00')) return d.substring(2);
    if (d.startsWith('0')) return '966${d.substring(1)}';
    return d;
  }

  Future<void> openWhatsApp(OrderNotice n) async {
    final msg =
        '🛒 New Order Received\n\nCustomer: ${n.customer}\nOrder ID: #${n.orderNumber}\nItems: ${n.itemCount}\nTotal: SAR ${n.total.toStringAsFixed(2)}\n\nOpen ERP to review order.';
    await launchUrl(Uri.parse('https://wa.me/${normalizeWA(whatsapp)}?text=${Uri.encodeComponent(msg)}'), mode: LaunchMode.externalApplication);
  }
}

String timeAgo(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return '';
  final s = DateTime.now().difference(t).inSeconds;
  if (s < 60) return tr('just now');
  if (s < 3600) return '${s ~/ 60}m';
  if (s < 86400) return '${s ~/ 3600}h';
  return '${s ~/ 86400}d';
}

class NotificationBell extends StatelessWidget {
  final void Function(String route) onGo;
  const NotificationBell({super.key, required this.onGo});

  @override
  Widget build(BuildContext context) {
    final o = OrderNotifications.instance;
    return ListenableBuilder(
      listenable: o,
      builder: (context, _) => _BellButton(
        key: const Key('bell'),
        unread: o.unread,
        onTap: () => showSheet(context, (c) => ListenableBuilder(listenable: o, builder: (c, _) => _panel(c))),
      ),
    );
  }

  Widget _panel(BuildContext c) {
    final o = OrderNotifications.instance;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const SizedBox(width: 20),
        Text(tr('Notifications'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(width: 6),
        if (o.unread > 0) Pill('${o.unread} ${tr('new')}', color: AppColors.primary),
        const Spacer(),
        IconButton(
            tooltip: tr(o.muted ? 'Unmute' : 'Mute'), icon: Icon(o.muted ? Lucide.volumeX : Lucide.volume2, size: 20), onPressed: () => o.setMuted(!o.muted)),
        if (o.items.isNotEmpty) ...[
          IconButton(tooltip: tr('Mark all read'), icon: const Icon(Lucide.checkCheck, size: 20), onPressed: o.markAllRead),
          IconButton(tooltip: tr('Clear'), icon: const Icon(Lucide.trash2, size: 20), onPressed: o.clear),
        ],
        const SizedBox(width: 10),
      ]),
      const Divider(),
      if (o.items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Column(children: [
            Icon(Lucide.bell, size: 34, color: AppColors.muted),
            Text(tr('No notifications yet'), style: TextStyle(color: AppColors.muted)),
            Text(tr('New orders will appear here instantly.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        )
      else
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .6),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: o.items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final n = o.items[i];
              return Container(
                color: n.read ? null : AppColors.primary.withValues(alpha: .04),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (!n.read)
                      Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(color: AppColors.primary, shape: BoxShape.circle)),
                    Expanded(child: Text('🛒 ${tr('Order')} #${n.orderNumber}', style: const TextStyle(fontWeight: FontWeight.w600))),
                    Text(timeAgo(n.createdAt), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                  Text('${n.customer} — ${n.itemCount} ${tr('items')} · SAR ${n.total.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 12, color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, children: [
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () {
                        o.markRead(n.id);
                        Navigator.pop(c);
                        onGo('store-admin:orders');
                      },
                      icon: const Icon(Lucide.eye, size: 16),
                      label: Text(tr('View')),
                    ),
                    FilledButton.icon(
                      style: solidButton(AppColors.success).copyWith(visualDensity: VisualDensity.compact),
                      onPressed: () => o.openWhatsApp(n),
                      icon: const Icon(Lucide.messageCircle, size: 16),
                      label: const Text('WhatsApp'),
                    ),
                    if (!n.read)
                      IconButton(
                          tooltip: tr('Mark as read'),
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Lucide.check, size: 18),
                          onPressed: () => o.markRead(n.id)),
                  ]),
                ]),
              );
            },
          ),
        ),
    ]);
  }
}

// ---------------- Global search ----------------
class SearchHit {
  final String title, subtitle, route;
  final num? amount;
  final String? date;
  final IconData icon;

  /// Told to the page before it opens (which record to show), and what to open on top of it.
  final VoidCallback? before;
  final Future<void> Function(BuildContext page)? open;
  SearchHit(this.title, this.subtitle, this.route, this.icon, {this.amount, this.date, this.before, this.open});
}

class GlobalSearch extends StatefulWidget {
  final List<({String route, String label, IconData icon})> pages;
  final void Function(String route) onGo;
  const GlobalSearch({super.key, required this.pages, required this.onGo});

  static Future<void> open(BuildContext context, List<({String route, String label, IconData icon})> pages, void Function(String) onGo) =>
      Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => GlobalSearch(pages: pages, onGo: onGo)));

  @override
  State<GlobalSearch> createState() => _GlobalSearchState();
}

class _GlobalSearchState extends State<GlobalSearch> {
  final _q = TextEditingController();
  Timer? _debounce;
  bool loading = false;
  List<SearchHit> hits = [];
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(v.trim()));
  }

  Future<List<SearchHit>> _safe(Future<List<SearchHit>> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return [];
    }
  }

  Future<void> _run(String q) async {
    final seq = ++_seq;
    if (q.length < 2) {
      setState(() {
        hits = [];
        loading = false;
      });
      return;
    }
    setState(() => loading = true);
    final a = AppSession.instance.access!;
    final like = '%${searchTerm(q)}%';
    final n = num.tryParse(q.replaceAll(',', ''));
    final pages = [
      for (final p in widget.pages)
        if (tr(p.label).toLowerCase().contains(q.toLowerCase()) || p.label.toLowerCase().contains(q.toLowerCase()))
          SearchHit(tr(p.label), tr('Page'), p.route, p.icon),
    ];
    final tasks = <Future<List<SearchHit>>>[
      if (a.hasPage('store-admin'))
        _safe(() async => [
              for (final r in rows(await db
                  .from('pos_customers')
                  .select('id,name,phone')
                  .eq('is_deleted', false)
                  .or('name.ilike.$like,name_ar.ilike.$like,phone.ilike.$like,alias.ilike.$like')
                  .order('name')
                  .limit(8)))
                SearchHit(
                    '${r['name']}', [tr('Customer'), r['phone']].where((x) => x != null && '$x'.isNotEmpty).join(' · '), 'store-admin:customers', Lucide.user,
                    open: (c) async {
                  final sd = await salesDeliveryPerms();
                  if (c.mounted) await openCustomer(c, r, sd);
                }),
            ]),
      if (a.hasPage('store-admin'))
        _safe(() async => [
              for (final r in rows(await db
                  .from('shop_products')
                  .select('id,name,item_code,price,stock')
                  .eq('is_deleted', false)
                  .neq('is_active', false)
                  .or('name.ilike.$like,name_bn.ilike.$like,name_ar.ilike.$like,item_code.ilike.$like,barcode.ilike.$like,search_keywords.ilike.$like')
                  .order('name')
                  .limit(8)))
                SearchHit('${r['name']}', [tr('Product'), r['item_code'], '${tr('Stock')} ${num2(r['stock'])}'].where((x) => x != null).join(' · '), 'products',
                    Lucide.package,
                    amount: toNum(r['price']), before: () => ProductsScreen.openSearch = '${r['item_code'] ?? r['name']}'),
            ]),
      if (a.hasPage('employees'))
        _safe(() async => [
              for (final r in rows(await db.from('employees').select('id,name,shop_name').eq('is_deleted', false).ilike('name', like).order('name').limit(8)))
                SearchHit('${r['name']}', [tr('Employee'), r['shop_name']].where((x) => x != null).join(' · '), 'employees', Lucide.idCard,
                    open: (c) => openPage(c, '${r['name']}', (_) => EmployeeProfile(employeeId: '${r['id']}'))),
            ]),
      if (a.hasPage('shop'))
        _safe(() async {
          var qb = db
              .from('shop_entries')
              .select('id,entry_type,notes,txn_date,cash_sale,pos_sale,bank_sale,credit_sale,purchase_amount,withdraw_amount,expense_amount,shops(name)')
              .eq('is_deleted', false);
          final cols = ['cash_sale', 'pos_sale', 'bank_sale', 'credit_sale', 'purchase_amount', 'withdraw_amount', 'expense_amount'];
          final r = await (n != null ? qb.or(cols.map((c) => '$c.eq.$n').join(',')) : qb.ilike('notes', like)).order('txn_date', ascending: false).limit(10);
          return [
            for (final e in rows(r))
              SearchHit('${(e['shops'] as Map?)?['name'] ?? tr('Shop')} · ${tr('${e['entry_type'] ?? 'entry'}')}',
                  '${fmtDate(e['txn_date'])}${'${e['notes'] ?? ''}'.isNotEmpty ? ' · ${e['notes']}' : ''}', 'shop', Lucide.store,
                  amount: cols.map((c) => toNum(e[c])).fold<num>(0, (s, v) => s + v),
                  date: '${e['txn_date']}',
                  before: () => ShopScreen.openEntry = '${e['id']}'),
          ];
        }),
      if (a.hasPage('company-transactions'))
        _safe(() async {
          final qb = db.from('company_transactions').select('id,txn_type,category,amount,txn_date,notes').eq('is_deleted', false);
          final r = await (n != null ? qb.eq('amount', n) : qb.or('notes.ilike.$like,category.ilike.$like')).order('txn_date', ascending: false).limit(8);
          return [
            for (final e in rows(r))
              SearchHit(tr(e['txn_type'] == 'income' ? 'Company Income' : 'Company Expense'), '${e['category'] ?? ''} · ${fmtDate(e['txn_date'])}',
                  'company-transactions', Lucide.building2,
                  amount: toNum(e['amount']), before: () => CompanyTransactionsScreen.openDay = '${e['txn_date']}'),
          ];
        }),
      if (a.hasPage('employees'))
        _safe(() async {
          final qb = db.from('employee_entries').select('id,employee_id,entry_type,amount,notes,created_at,employees(name)').eq('is_deleted', false);
          final r = await (n != null ? qb.eq('amount', n) : qb.ilike('notes', like)).order('created_at', ascending: false).limit(8);
          return [
            for (final e in rows(r))
              SearchHit('${(e['employees'] as Map?)?['name'] ?? tr('Employee')} · ${tr(e['entry_type'] == 'given' ? 'Money Given' : 'Money Received')}',
                  '${'${e['created_at']}'.substring(0, 10)}${'${e['notes'] ?? ''}'.isNotEmpty ? ' · ${e['notes']}' : ''}', 'employees', Lucide.users,
                  amount: toNum(e['amount']),
                  open: (c) =>
                      openPage(c, '${(e['employees'] as Map?)?['name'] ?? tr('Employee')}', (_) => EmployeeProfile(employeeId: '${e['employee_id']}'))),
          ];
        }),
    ];
    final res = (await Future.wait(tasks)).expand((e) => e).toList();
    if (!mounted || seq != _seq) return;
    setState(() {
      hits = [...pages, ...res];
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const Key('global-search'),
          controller: _q,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('Search anything...'), border: InputBorder.none, filled: false),
          onChanged: _changed,
          onSubmitted: (v) => _run(v.trim()),
        ),
        actions: [
          if (_q.text.isNotEmpty)
            IconButton(
                tooltip: tr('Close'),
                icon: const Icon(Lucide.x),
                onPressed: () {
                  _q.clear();
                  _run('');
                })
        ],
      ),
      body: loading
          ? const Loading()
          : hits.isEmpty
              ? EmptyState(_q.text.trim().length < 2 ? 'Type a name, amount, note, product or page.' : 'No results', icon: Lucide.search)
              : ListView.separated(
                  itemCount: hits.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final h = hits[i];
                    return ListTile(
                      leading: Icon(h.icon, color: AppColors.primary),
                      title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(h.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: h.amount == null ? const Icon(Lucide.chevronRight) : Text(sar(h.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                      onTap: () {
                        final page = Navigator.of(context, rootNavigator: true).context; // this search is gone by then
                        Navigator.pop(context);
                        h.before?.call();
                        widget.onGo(h.route);
                        h.open?.call(page);
                      },
                    );
                  },
                ),
    );
  }
}

class _BellButton extends StatelessWidget {
  final int unread;
  final VoidCallback onTap;
  const _BellButton({super.key, required this.unread, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tr('Notifications'),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 41,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              Icon(Lucide.bell, size: 21, color: AppColors.foreground),
              if (unread > 0)
                Positioned(
                  right: 3,
                  top: 4,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration:
                        BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.card, width: 1.5)),
                    child: Text(unread > 99 ? '99+' : '$unread', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ),
            ]),
          ),
        ),
      );
}
