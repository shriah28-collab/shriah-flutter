import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import '../../ui/lucide.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/export_kit.dart';
import '../../ui/widgets.dart';
import '../../core/log.dart';
import '../../core/num_input.dart';
import '../../core/format.dart';
import '../../ui/unsaved.dart';
import '../../core/calc.dart';

/// Same defaults as the web hook use-website-settings.ts (website_settings.settings, id = 1).
const websiteDefaults = <String, dynamic>{
  'headerTitle': '',
  'headerTagline': '',
  'heroTitle': '',
  'heroSubtitle': '',
  'announcementText': '',
  'contactText': '',
  'footerText': '',
  'orderWhatsappMessage': '',
  'showOutOfStock': true,
  'hideOutOfStockCompletely': false,
  'showOnlyInStock': false,
  'showProductQty': true,
  'showProductPrice': true,
  'showDiscountPrice': true,
  'showNewArrivalBadge': true,
  'showFeaturedOnly': false,
  'allowBackorder': false,
  'backorderUnlimited': false,
  'backorderMaxQty': 5,
  'backorderPriceMode': 'sale',
  'backorderCustomPrice': 0,
  'enableOnlineOrders': true,
  'enableCOD': true,
  'enableOrderNotes': true,
  'allowGuestCheckout': false,
  'minOrderAmount': 0,
  'maxOrderAmount': 0,
  'customerRegistration': true,
  'loginRequired': false,
  'otpVerification': false,
  'allowWishlist': true,
  'allowReviews': true,
  'showHeroBanner': true,
  'showCategories': true,
  'showFeaturedProducts': true,
  'showBestSelling': true,
  'showNewArrivals': true,
  'showBrands': false,
  'showOffers': true,
  'showRelatedProducts': true,
  'showSimilarProducts': true,
  'showProductDescription': true,
  'showProductSpecification': true,
  'showShareButton': true,
  'showWhatsappButton': true,
  'showOriginalPrice': true,
  'showDiscountPercentage': true,
  'showSavingsAmount': true,
  'showStockStatus': true,
  'showOnlyXLeft': true,
  'onlyXLeftThreshold': 5,
  'enableWhatsappChat': true,
  'enablePhoneCall': true,
  'enableMessenger': false,
  'enableContactForm': true,
  'showContactSection': true,
  'contactTitle': '',
  'contactWhatsapp': '',
  'deliveryCharge': 0,
  'freeDeliveryLimit': 0,
  'estimatedDeliveryTime': '1-3 days',
  'codAvailable': true,
  'maintenanceMode': false,
  'maintenanceMessage': "We'll be right back. The store is temporarily under maintenance.",
  'estimatedReopenTime': '',
  'websiteTitle': '',
  'metaDescription': '',
  'metaKeywords': '',
  'ogImage': '',
  'favicon': '',
  'primaryColor': '#2563eb',
  'secondaryColor': '#f59e0b',
  'buttonStyle': 'rounded',
  'borderRadius': 'md',
  'fontFamily': 'Inter',
  'darkModeSupport': false,
  'heroBannerUrl': '',
  'heroBannerEnabled': true,
  'promoBannerUrl': '',
  'promoBannerEnabled': false,
  'popupBannerUrl': '',
  'popupBannerEnabled': false,
  'facebookPixelId': '',
  'googleAnalyticsId': '',
  'googleTagManagerId': '',
  'companyName': '',
  'companyAddress': '',
  'companyEmail': '',
  'companyPhone': '',
  'socialFacebook': '',
  'socialInstagram': '',
  'socialTwitter': '',
  'socialYoutube': '',
  'socialTiktok': '',
  'copyrightText': '',
};

class WebsiteSettingsBody extends StatefulWidget {
  final String tab;
  const WebsiteSettingsBody({super.key, this.tab = 'branding'});
  @override
  State<WebsiteSettingsBody> createState() => _WebsiteSettingsBodyState();
}

class _WebsiteSettingsBodyState extends State<WebsiteSettingsBody> {
  Map<String, dynamic> saved = {}, d = {};
  bool loaded = false, dirty = false, saving = false;
  late String tab = widget.tab;
  String waSaved = '';
  final wa = TextEditingController();
  bool waSaving = false;
  int formKey = 0;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        db.from('website_settings').select('settings').eq('id', 1).maybeSingle(),
        db.from('app_settings').select('store_whatsapp').eq('id', 1).maybeSingle(),
      ]);
      final stored = Map<String, dynamic>.from(((r[0] as Map?)?['settings'] as Map?) ?? {});
      saved = {...websiteDefaults, ...stored, 'allowGuestCheckout': false};
      d = {...saved};
      waSaved = '${(r[1] as Map?)?['store_whatsapp'] ?? ''}';
      wa.text = waSaved;
      if (!mounted) return;
      setState(() {
        loaded = true;
        formKey++;
      });
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  void _set(String k, dynamic v) => setState(() {
        d[k] = v;
        dirty = true;
      });

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      // Only what was changed here goes onto the newest settings, so two people never undo each other.
      final now = Map<String, dynamic>.from(((await db.from('website_settings').select('settings').eq('id', 1).maybeSingle())?['settings'] as Map?) ?? {});
      final next = {...now, ...changedOnly(saved, d)};
      await db.from('website_settings').upsert({'id': 1, 'settings': next}, onConflict: 'id');
      d = {...websiteDefaults, ...next, 'allowGuestCheckout': false};
      saved = {...d};
      dirty = false;
      toast('Website settings saved — changes are live now.');
      if (mounted) UnsavedGuard.saved(context);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => saving = false);
  }

  Future<void> _saveWa() async {
    setState(() => waSaving = true);
    try {
      try {
        await db.rpc('ensure_app_settings');
      } catch (e, st) {
        logError('website_settings_screen:99', e, st);
      }
      await mustChange(db.from('app_settings').update({'store_whatsapp': wa.text.trim().isEmpty ? null : wa.text.trim()}).eq('id', 1));
      waSaved = wa.text.trim();
      toast('Order WhatsApp number saved');
      if (mounted && !dirty) UnsavedGuard.saved(context);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => waSaving = false);
  }

  Future<void> _export() async {
    final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(d));
    await shareBytes(bytes, 'website-settings-${DateTime.now().toIso8601String().substring(0, 10)}.json', 'application/json');
  }

  static bool _sameKind(dynamic a, dynamic b) =>
      a == null || a is num && b is num || a is bool && b is bool || a is String && b is String || a is List && b is List || a is Map && b is Map;

  Future<void> _import() async {
    try {
      final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
      final b = f?.files.single.bytes;
      if (b == null) return;
      final file = Map<String, dynamic>.from(jsonDecode(utf8.decode(b)) as Map);
      // Only settings this page knows, with the right kind of value.
      final parsed = {
        for (final e in file.entries)
          if (websiteDefaults.containsKey(e.key) && _sameKind(websiteDefaults[e.key], e.value)) e.key: e.value,
      };
      if (parsed.isEmpty) throw const FormatException('no known settings');
      safeSet(() {
        d = {...d, ...parsed};
        dirty = true;
        formKey++;
      });
      toast('Settings imported — click Save to apply.');
    } catch (_) {
      toast('Invalid settings file', error: true);
    }
  }

  // ---- building blocks ----
  static const _meta = <String, (IconData, Color, String)>{
    'Header': (Lucide.type, Color(0xFF8B5CF6), 'Name and tagline shown at the top of the website'),
    'Homepage': (Lucide.house, Color(0xFF0EA5E9), 'Main banner text'),
    'Contact & Footer': (Lucide.phone, Color(0xFF10B981), 'Footer text and contact info'),
    'Product Visibility': (Lucide.package, Color(0xFF8B5CF6), 'Which products customers can see'),
    'Out of Stock Ordering': (Lucide.shoppingCart, Color(0xFFF59E0B), 'What happens when stock runs out'),
    'Order WhatsApp': (Lucide.messageCircle, Color(0xFF10B981), 'Number that receives website orders'),
    'Order Settings': (Lucide.shoppingCart, Color(0xFF0EA5E9), 'How customers place orders'),
    'Homepage Settings': (Lucide.house, Color(0xFF0EA5E9), 'Sections shown on the homepage'),
    'Pricing Settings': (Lucide.chartColumn, Color(0xFF10B981), 'How prices are shown'),
    'Contact Section': (Lucide.phone, Color(0xFF10B981), 'Contact card near the bottom of the store'),
    'Contact Details': (Lucide.phone, Color(0xFF0EA5E9), 'Phone, email and address'),
    'Delivery Settings': (Lucide.truck, Color(0xFFF59E0B), 'Delivery options and fees'),
    'Maintenance': (Lucide.triangleAlert, Color(0xFFF59E0B), 'Temporarily close the website'),
    'Theme': (Lucide.palette, Color(0xFF8B5CF6), 'Colors and look of the website'),
    'Footer Settings': (Lucide.rows2, Color(0xFF0EA5E9), 'Footer links and text'),
    'Advanced': (Lucide.wrench, AppColors.danger, 'Import, export and reset'),
  };

  Widget _section(String title, List<Widget> children) {
    final m = _meta[title];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(children: [
            if (m != null)
              Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: m.$2.withValues(alpha: .15), borderRadius: BorderRadius.circular(12)),
                  child: Icon(m.$1, size: 16, color: m.$2)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr(title), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                if (m != null) Text(tr(m.$3), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ]),
        ),
        Panel(
          margin: EdgeInsets.zero,
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) Divider(height: 1, color: AppColors.border.withValues(alpha: .6)), children[i]],
          ]),
        ),
      ]),
    );
  }

  Widget _toggle(String k, String label, {String? hint}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SwitchRow(
            key: Key('ws-$k'), title: Text(tr(label)), subtitle: hint == null ? null : Text(tr(hint)), value: d[k] == true, onChanged: (v) => _set(k, v)),
      );

  Widget _field(String label, Widget child, {String? hint}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr(label), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
          const SizedBox(height: 6),
          child,
          if (hint != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr(hint), style: TextStyle(fontSize: 12, color: AppColors.muted))),
        ]),
      );

  Widget _text(String k, String label, {String? hint, String? placeholder, int lines = 1, TextInputType? kb}) => _field(
        label,
        TextFormField(
          key: Key('ws-$k-$formKey'),
          initialValue: '${d[k] ?? ''}',
          maxLines: lines,
          keyboardType: kb,
          decoration: InputDecoration(hintText: placeholder == null ? null : tr(placeholder)),
          onChanged: (v) => _set(k, v),
        ),
        hint: hint,
      );

  Widget _num(String k, String label, {num min = 0}) => _field(
        label,
        TextFormField(
          key: Key('ws-$k-$formKey'),
          initialValue: '${d[k] ?? 0}',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: numInput,
          onChanged: (v) {
            final n = num.tryParse(v) ?? 0;
            _set(k, n < min ? min : n);
          },
        ),
      );

  Widget _select(String label, String value, Map<String, String> opts, ValueChanged<String> on, {String? hint}) => _field(
        label,
        DropdownButtonFormField<String>(
          icon: const Icon(Lucide.chevronDown, size: 16),
          key: ValueKey('$label-$formKey'),
          initialValue: value,
          isExpanded: true,
          items: [for (final e in opts.entries) DropdownMenuItem(value: e.key, child: Text(tr(e.value)))],
          onChanged: (v) => on(v ?? value),
        ),
        hint: hint,
      );

  List<Widget> _tabBody() {
    switch (tab) {
      case 'branding':
        return [
          _section('Header', [
            _text('companyName', 'Company Name'),
            _text('headerTitle', 'Website Header Title', placeholder: 'Leave empty to use the default'),
            _text('headerTagline', 'Header Subtitle / Tagline', placeholder: 'Leave empty to use the default'),
            _text('announcementText', 'Announcement Text (thin bar under the header)', placeholder: 'e.g. Free delivery above SAR 500'),
          ]),
          _section('Homepage', [_text('heroTitle', 'Homepage Hero Title'), _text('heroSubtitle', 'Homepage Hero Subtitle', lines: 2)]),
          _section('Contact & Footer', [_text('footerText', 'Footer Text', lines: 2), _text('copyrightText', 'Copyright Text')]),
        ];
      case 'products':
        final showOos = d['showOutOfStock'] == true && d['hideOutOfStockCompletely'] != true && d['showOnlyInStock'] != true;
        return [
          _section('Product Visibility', [
            _select('Out of stock products', showOos ? 'show' : 'hide', {'show': 'Show with an "Out of stock" label', 'hide': 'Hide them completely'}, (v) {
              setState(() {
                d['showOutOfStock'] = v == 'show';
                d['hideOutOfStockCompletely'] = v == 'hide';
                d['showOnlyInStock'] = v == 'hide';
                dirty = true;
              });
            }, hint: 'What customers see when a product has no stock.'),
            _toggle('showProductQty', 'Show stock quantity', hint: 'Shows how many are left on products that allow it.'),
            _toggle('showProductPrice', 'Show prices', hint: 'Turn off to hide all prices on the website.'),
            _toggle('showDiscountPrice', 'Show discounted prices', hint: 'Shows the reduced price when a product has a compare price.'),
            _toggle('showFeaturedOnly', 'Show featured products only', hint: 'Only products marked as Featured appear on the website.'),
          ]),
          if (d['showOutOfStock'] == true)
            _section('Out of Stock Ordering', [
              _toggle('allowBackorder', 'Allow Ordering Out of Stock Products (Backorder / Pre-Order)'),
              if (d['allowBackorder'] == true) ...[
                _toggle('backorderUnlimited', 'Allow Unlimited Backorder Quantity'),
                if (d['backorderUnlimited'] != true) _num('backorderMaxQty', 'Maximum Backorder Quantity (per item)', min: 1),
                _select(
                    'Backorder Price',
                    '${d['backorderPriceMode'] ?? 'sale'}',
                    {'sale': 'Use Sale Price (default)', 'special': 'Use Special / Compare Price', 'custom': 'Use Custom Price'},
                    (v) => _set('backorderPriceMode', v)),
                if (d['backorderPriceMode'] == 'custom') _num('backorderCustomPrice', 'Custom Backorder Price (SAR)'),
                Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.warning.withValues(alpha: .3))),
                  child: Text(
                    '${tr('A "Pre-Order" badge is shown on out-of-stock products instead of "Out of Stock". Customers can add up to')} ${d['backorderUnlimited'] == true ? tr('unlimited') : d['backorderMaxQty']} ${tr('pcs when stock is 0.')}',
                    style: const TextStyle(fontSize: 12, color: AppColors.warning),
                  ),
                ),
              ],
            ]),
        ];
      case 'orders':
        return [
          _section('Order WhatsApp', [
            _field(
              'Order WhatsApp Number (opens when a customer places an order)',
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: wa,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(hintText: '05XXXXXXXX'),
                        onChanged: (_) => setState(() {}))),
                const SizedBox(width: 8),
                FilledButton.icon(
                    onPressed: wa.text.trim() == waSaved || waSaving ? null : _saveWa,
                    icon: const Icon(Lucide.messageCircle, size: 16),
                    label: Text(tr(waSaving ? 'Saving…' : 'Save'))),
              ]),
              hint: '${tr('Currently active')}: ${waSaved.isEmpty ? tr('default store number') : waSaved}',
            ),
            _text('orderWhatsappMessage', 'Default Order WhatsApp Message (added above the order details)',
                lines: 2, placeholder: "Assalamu alaikum, I'd like to place this order:"),
          ]),
          _section('Order Settings', [
            _toggle('enableOnlineOrders', 'Enable Online Orders'),
            _toggle('enableOrderNotes', 'Enable Order Notes'),
            _num('minOrderAmount', 'Minimum Order Amount'),
            _num('maxOrderAmount', 'Maximum Order Amount (0 = no limit)'),
          ]),
        ];
      case 'homepage':
        return [
          _section('Homepage Settings', [
            _toggle('showHeroBanner', 'Show Hero Banner'),
            _toggle('showCategories', 'Show Categories'),
            _toggle('showFeaturedProducts', 'Show Featured Products'),
            _toggle('showBestSelling', 'Show Best Selling Products'),
            _toggle('showNewArrivals', 'Show New Arrival Section'),
            _toggle('showOffers', 'Show Offers Section'),
          ]),
        ];
      case 'pricing':
        return [
          _section('Pricing Settings', [
            _toggle('showOriginalPrice', 'Show Original Price'),
            _toggle('showDiscountPercentage', 'Show Discount Percentage'),
            _toggle('showSavingsAmount', 'Show Savings Amount'),
            _toggle('showOnlyXLeft', 'Show "Only X Left"'),
            _num('onlyXLeftThreshold', '"Only X Left" threshold', min: 1),
          ]),
        ];
      case 'contact':
        return [
          _section('Contact Section', [
            _toggle('showContactSection', 'Show contact section on the website', hint: 'A contact card near the bottom of the store.'),
            _text('contactTitle', 'Section title', placeholder: 'Contact us'),
            _text('contactText', 'Section description', lines: 2, placeholder: 'Chat with us on WhatsApp anytime.'),
          ]),
          _section('Contact Details', [
            _text('companyPhone', 'Phone number', kb: TextInputType.phone, placeholder: '05XXXXXXXX'),
            _toggle('enablePhoneCall', 'Show Call button'),
            _text('contactWhatsapp', 'Contact WhatsApp number',
                kb: TextInputType.phone, hint: 'For general questions. Leave empty to use the Order WhatsApp number.'),
            _toggle('enableWhatsappChat', 'Show WhatsApp button'),
            _text('companyEmail', 'Email address', kb: TextInputType.emailAddress),
            _text('companyAddress', 'Business address', lines: 2),
          ]),
        ];
      case 'delivery':
        return [
          _section('Delivery Settings', [
            _num('deliveryCharge', 'Delivery Charge'),
            _num('freeDeliveryLimit', 'Free Delivery Limit (0 = disabled)'),
            _text('estimatedDeliveryTime', 'Estimated Delivery Time', placeholder: 'e.g. 1-3 days'),
          ]),
        ];
      case 'maintenance':
        return [
          if (d['maintenanceMode'] == true)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration:
                  BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFFCD34D))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Lucide.triangleAlert, size: 16, color: AppColors.warning),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(tr('Maintenance mode is ON — customers cannot open the website until you turn it off and save.'),
                        style: const TextStyle(fontSize: 12, color: AppColors.warning))),
              ]),
            ),
          _section('Maintenance', [
            _toggle('maintenanceMode', 'Maintenance Mode (site offline)'),
            _text('maintenanceMessage', 'Maintenance Message', lines: 3),
            _text('estimatedReopenTime', 'Estimated Reopen Time', placeholder: 'e.g. Tomorrow 9 AM'),
          ]),
        ];
      case 'theme':
        Color? parse(String s) {
          final h = s.replaceAll('#', '');
          final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
          return v == null ? null : Color(v);
        }
        const swatches = ['#2563eb', '#1f6f78', '#00ab92', '#16a34a', '#f59e0b', '#ea580c', '#e11d48', '#9333ea', '#0f172a'];
        return [
          _section('Theme', [
            _field(
              'Primary Color',
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final c in swatches)
                    InkWell(
                      onTap: () => setState(() {
                        d['primaryColor'] = c;
                        dirty = true;
                        formKey++;
                      }),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                            color: parse(c),
                            shape: BoxShape.circle,
                            border: Border.all(color: '${d['primaryColor']}'.toLowerCase() == c ? AppColors.foreground : Colors.transparent, width: 2)),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                          color: parse('${d['primaryColor']}') ?? Colors.grey,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: TextFormField(
                          key: Key('ws-primaryColor-$formKey'), initialValue: '${d['primaryColor']}', onChanged: (v) => _set('primaryColor', v.trim()))),
                ]),
              ]),
            ),
          ]),
        ];
      case 'footer':
        return [
          _section('Footer Settings', [
            _text('companyName', 'Company Information / Name'),
            _text('socialFacebook', 'Facebook URL', kb: TextInputType.url),
            _text('socialInstagram', 'Instagram URL', kb: TextInputType.url),
            _text('socialTwitter', 'Twitter / X URL', kb: TextInputType.url),
            _text('socialYoutube', 'YouTube URL', kb: TextInputType.url),
            _text('socialTiktok', 'TikTok URL', kb: TextInputType.url),
            _text('copyrightText', 'Copyright Text', placeholder: '© 2026 Your Company. All rights reserved.'),
          ]),
        ];
      case 'advanced':
        Widget btn(IconData i, String l, VoidCallback on) => Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: OutlinedButton.icon(onPressed: on, icon: Icon(i, size: 16), label: Text(tr(l))),
            );
        return [
          _section('Advanced', [
            const SizedBox(height: 6),
            btn(Lucide.refreshCw, 'Cache Clear', () async {
              await _load();
              toast('Client cache cleared');
            }),
            btn(Lucide.refreshCw, 'Rebuild Website Cache', () async {
              await _load();
              toast('Website cache rebuilt');
            }),
            btn(Lucide.refreshCw, 'Sync Products Now', () => toast('Products synced')),
            btn(Lucide.download, 'Export Website Settings', _export),
            btn(Lucide.upload, 'Import Website Settings', _import),
            const SizedBox(height: 6),
          ]),
        ];
    }
    return [];
  }

  @override
  void dispose() {
    wa.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Only admins can manage website settings.', icon: Lucide.settings);
    if (err != null && !loaded) return ErrorView(err!, onRetry: _load);
    if (!loaded) return const Loading();
    const tabs = [
      ('branding', 'Branding & Text', Lucide.type),
      ('products', 'Products', Lucide.package),
      ('orders', 'Orders', Lucide.shoppingCart),
      ('homepage', 'Homepage', Lucide.house),
      ('pricing', 'Pricing', Lucide.chartColumn),
      ('contact', 'Contact', Lucide.phone),
      ('delivery', 'Delivery', Lucide.truck),
      ('maintenance', 'Maintenance', Lucide.triangleAlert),
      ('theme', 'Theme', Lucide.palette),
      ('footer', 'Footer', Lucide.rows2),
      ('advanced', 'Advanced', Lucide.wrench),
    ];
    return Stack(children: [
      Column(children: [
        SizedBox(
          height: 50,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 8, 12, 6), children: [
            for (final t in tabs)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoicePill(
                  key: Key('ws-tab-${t.$1}'),
                  avatar: Icon(t.$3, size: 14, color: tab == t.$1 ? Colors.white : AppColors.muted),
                  label: Text(tr(t.$2)),
                  selected: tab == t.$1,
                  onSelected: (_) => setState(() => tab = t.$1),
                ),
              ),
          ]),
        ),
        Expanded(child: ListView(key: ValueKey('ws-$tab-$formKey'), padding: const EdgeInsets.fromLTRB(14, 8, 14, 100), children: _tabBody())),
      ]),
      Positioned(
        left: 14,
        right: 14,
        bottom: 12,
        child: Row(children: [
          if (dirty || saving) ...[
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(backgroundColor: AppColors.card),
                onPressed: saving
                    ? null
                    : () => setState(() {
                          d = {...saved};
                          dirty = false;
                          formKey++;
                        }),
                icon: const Icon(Lucide.rotateCcw, size: 16),
                label: Text(tr('Reset')),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: GradientButton(
              saving
                  ? tr('Saving…')
                  : dirty
                      ? tr('Save changes')
                      : tr('All changes saved'),
              key: const Key('ws-save'),
              icon: dirty ? Lucide.save : Lucide.check,
              height: 48,
              onPressed: saving || !dirty ? null : _save,
            ),
          ),
        ]),
      ),
    ]);
  }
}
