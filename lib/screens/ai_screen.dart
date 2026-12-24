// ShRiAh AI (web routes/_app/ai-insights.tsx). Claude answers on the server from the app's data, with this login's own
// permissions, so everybody hears only what the app would show them. It never saves: an entry opens in the normal shop form.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/ai.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/ai_text.dart';
import '../ui/ai_usage.dart';
import '../ui/lucide.dart';
import '../ui/voice.dart';
import '../ui/widgets.dart';
import 'monthly_screens.dart' show computeMonthSnapshot;
import 'shell.dart' show goRoute;
import 'shop/shop_data.dart';
import 'shop/shop_form.dart';

class _Turn {
  final String q;
  String? answer, error;
  Map<String, dynamic>? page, entry;
  _Turn(this.q);
}

/// The talk stays while the app is open, also when another page is visited. Cleared for the next login.
final List<_Turn> _talk = [];
String? _talkOwner;

/// Example questions, only from pages this login may open.
const _examples = [
  ('shop', "What is today's total sale?"),
  ('shop', 'Which shop sold the most this month?'),
  ('shop', "Yesterday's expenses, shop by shop"),
  ('store-admin', 'Who owes me the most?'),
  ('store-admin', 'Which products are out of stock?'),
  ('store-admin', 'Wholesale sale this month'),
  ('price-compare', 'Who sells Pepsi cheapest?'),
  ('purchase-tax', 'Total purchase VAT this month'),
  ('employees', 'Highest employee balance?'),
  ('company-vault', 'Which documents expire soon?'),
];

class AiScreen extends StatefulWidget {
  const AiScreen({super.key});
  @override
  State<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends State<AiScreen> {
  final a = AppSession.instance.access!;
  final input = TextEditingController(), scroll = ScrollController();
  String tab = 'ask';
  bool busy = false;
  List<String> recent = [];

  String get _recentKey => 'ai_recent_v1:${AppSession.instance.user?.id}';

  @override
  void initState() {
    super.initState();
    final me = AppSession.instance.user?.id;
    if (_talkOwner != me) _talk.clear();
    _talkOwner = me;
    SharedPreferences.getInstance().then((p) => safeSet(() => recent = p.getStringList(_recentKey) ?? []));
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    if (scroll.hasClients && _talk.isNotEmpty) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _saveRecent(List<String> l) async {
    safeSet(() => recent = l);
    await (await SharedPreferences.getInstance()).setStringList(_recentKey, l);
  }

  Future<void> _ask(String text) async {
    final q = text.trim();
    if (q.isEmpty || busy) return;
    if (q.length > 600) return toast('Please write a shorter question.', error: true);
    FocusScope.of(context).unfocus();
    final before = [for (final t in _talk) if (t.answer != null) t];
    final t = _Turn(q);
    setState(() {
      tab = 'ask';
      busy = true;
      input.clear();
      _talk.add(t);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
    _saveRecent(withRecent(recent, q));
    try {
      final r = await callAi('ai_ask', {
        'question': q,
        'history': [for (final x in before.skip(before.length > 4 ? before.length - 4 : 0)) {'q': x.q, 'a': x.answer!.length > 4000 ? x.answer!.substring(0, 4000) : x.answer}],
      });
      t.answer = '${r['text'] ?? ''}';
      t.page = r['page'] is Map ? Map<String, dynamic>.from(r['page'] as Map) : null;
      t.entry = r['entry'] is Map ? Map<String, dynamic>.from(r['entry'] as Map) : null;
    } catch (e, st) {
      logError('ai ask', e, st);
      t.error = friendlyError(e);
    }
    safeSet(() => busy = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  /// Opens the shop's own entry form, filled in. Its checks (duplicates, note, permissions) all still apply.
  Future<void> _openEntry(_Turn t) async {
    final e = t.entry!;
    setState(() => busy = true);
    try {
      final data = await ShopData.load();
      if (!mounted) return;
      final r = await showSheet<Map>(
        context,
        (_) => ShopEntryForm(data: data, prefill: {'kind': e['type'], 'shop_id': e['shop_id'], 'cashier_id': e['cashier_id'], 'date': e['date'], 'amount': e['amount'], 'note': e['note']}),
      );
      if (r?['saved'] == true) safeSet(() => t.entry = null);
    } catch (err) {
      toastError(err);
    }
    safeSet(() => busy = false);
  }

  Widget _rich(String text) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final line in text.trim().split('\n'))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1.5),
            child: SelectableText.rich(TextSpan(style: TextStyle(fontSize: 14.5, height: 1.4, color: AppColors.foreground), children: [
              for (final (s, b) in boldParts(line.startsWith('- ') ? '• ${line.substring(2)}' : line)) TextSpan(text: s, style: b ? const TextStyle(fontWeight: FontWeight.w800) : null),
            ])),
          ),
      ]);

  Widget _entryCard(_Turn t) {
    final e = t.entry!;
    return Panel(
      borderColor: AppColors.primary.withValues(alpha: .4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SmallCaps('Not saved yet', icon: Lucide.sparkles, color: AppColors.primary),
        KV('Entry', tr({'sale': 'Cash Sale', 'purchase': 'Purchase', 'expense': 'Expense', 'withdraw': 'Withdraw'}['${e['type']}'] ?? '${e['type']}'), bold: true),
        KV('Amount', sar(e['amount']), bold: true),
        KV('Shop', '${e['shop']}'),
        if (e['cashier'] != null) KV('Cashier', '${e['cashier']}'),
        KV('Date', fmtDate(e['date'])),
        if ('${e['note'] ?? ''}'.isNotEmpty) KV('Notes', '${e['note']}'),
        const SizedBox(height: 8),
        FilledButton(key: const Key('ai-open-entry'), onPressed: busy ? null : () => _openEntry(t), child: Text(tr('Check and save'))),
      ]),
    );
  }

  List<Widget> _turn(_Turn t) => [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Container(
            margin: const EdgeInsets.only(top: 12, left: 40),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(18)),
            child: Text(t.q, style: const TextStyle(color: Colors.white, fontSize: 14.5)),
          ),
        ),
        const SizedBox(height: 6),
        if (t.answer != null)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _rich(t.answer!),
              if (t.page != null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(onPressed: () => goRoute(context, '${t.page!['route']}'), icon: const Icon(Lucide.arrowUpRight, size: 16), label: Text('${tr('Open')} ${tr('${t.page!['label']}')}')),
                ),
            ]),
          ),
        if (t.entry != null) _entryCard(t),
        if (t.error != null)
          Panel(
            borderColor: AppColors.danger.withValues(alpha: .4),
            child: Row(children: [
              Expanded(child: Text(t.error!, style: const TextStyle(color: AppColors.danger))),
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        setState(() => _talk.remove(t));
                        _ask(t.q);
                      },
                child: Text(tr('Retry')),
              ),
            ]),
          ),
      ];

  Widget _askTab() => ListView(key: const Key('ai-talk'), controller: scroll, padding: const EdgeInsets.fromLTRB(14, 6, 14, 14), children: [
        if (_talk.isEmpty) ...[
          if (a.isAdmin) const _Analysis(),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Ask anything about your business'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(tr('In Bangla, English or Arabic. Type it or tap the microphone.'), style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (page, q) in _examples)
                  if (a.hasPage(page)) ActionChip(label: Text(tr(q), style: const TextStyle(fontSize: 12.5)), onPressed: busy ? null : () => _ask(tr(q))),
              ]),
            ]),
          ),
        ],
        for (final t in _talk) ..._turn(t),
        if (busy) Padding(padding: const EdgeInsets.all(14), child: Row(children: [const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 10), Text(tr('Thinking…'), style: TextStyle(color: AppColors.muted))])),
        if (_talk.isNotEmpty && !busy) ...[
          const SizedBox(height: 8),
          if (_talk.any((t) => t.answer != null)) Text(tr('AI can make mistakes. Check important numbers on the page itself.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.muted)),
          TextButton(onPressed: () => setState(_talk.clear), child: Text(tr('Clear conversation'))),
        ],
      ]);

  Widget _recentTab() => ListView(padding: const EdgeInsets.all(14), children: [
        if (recent.isEmpty) EmptyState(tr('No questions yet.'), icon: Lucide.history),
        for (final q in recent)
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            onTap: () => _ask(q),
            child: Row(children: [
              Expanded(child: Text(q, maxLines: 2, overflow: TextOverflow.ellipsis)),
              IconButton(tooltip: tr('Remove'), icon: const Icon(Lucide.x, size: 17), onPressed: () => _saveRecent([...recent]..remove(q))),
            ]),
          ),
        if (recent.isNotEmpty) Text(tr('Kept only on this phone.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.muted)),
      ]);

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: SegmentTabs(
            items: [['ask', 'Ask'], ['recent', 'Recent'], if (a.isAdmin) ...[['teach', 'Teach'], ['credit', 'Credit']]],
            value: tab,
            onChanged: (v) => setState(() => tab = v),
            keyPrefix: 'ai-tab-',
          ),
        ),
        Expanded(
          child: switch (tab) {
            'recent' => _recentTab(),
            'teach' => const _Teach(),
            'credit' => ListView(padding: const EdgeInsets.all(14), children: const [AiUsageCard()]),
            _ => _askTab(),
          },
        ),
        if (tab == 'ask')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: TextField(
              key: const Key('ai-input'),
              controller: input,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: _ask,
              decoration: InputDecoration(
                hintText: tr('Ask ShRiAh AI'),
                suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                  MicButton(onPartial: (s) => input.text = s, onHeard: (l) => _ask(l.first)),
                  IconButton(key: const Key('ai-send'), tooltip: tr('Send'), onPressed: busy ? null : () => _ask(input.text), icon: Icon(Lucide.send, size: 20, color: AppColors.primary)),
                ]),
              ),
            ),
          ),
      ]);
}

/// Monthly summary and "find unusual" from the Monthly Snapshot numbers (web ai-analysis-card.tsx).
class _Analysis extends StatefulWidget {
  const _Analysis();
  @override
  State<_Analysis> createState() => _AnalysisState();
}

class _AnalysisState extends State<_Analysis> {
  String? busy, text;

  Future<void> _run(String kind) async {
    setState(() {
      busy = kind;
      text = null;
    });
    try {
      final month = '${riyadhToday().substring(0, 7)}-01';
      final json = jsonEncode(await computeMonthSnapshot(month));
      final r = await callAi('ai_analyze', {'kind': kind, 'title': 'ShRiAh Group - ${month.substring(0, 7)} (month to date, today is ${riyadhToday()})', 'dataJson': json, 'lang': I18n.instance.lang});
      safeSet(() => text = '${r['text']}');
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = null);
  }

  Widget _button(String kind, String label, IconData icon) => Expanded(
        child: OutlinedButton.icon(
          onPressed: busy != null ? null : () => _run(kind),
          icon: busy == kind ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(icon, size: 16),
          label: Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SmallCaps('AI Analysis (this month)'),
          const SizedBox(height: 8),
          Row(children: [_button('monthly', 'Monthly summary', Lucide.wand2), const SizedBox(width: 8), _button('anomaly', 'Find unusual', Lucide.shieldAlert)]),
          if (text != null) ...[
            const SizedBox(height: 10),
            for (final line in text!.split('\n'))
              if (line.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text.rich(TextSpan(children: [for (final (s, b) in boldParts(line.startsWith('- ') ? '• ${line.substring(2)}' : line)) TextSpan(text: s, style: b ? const TextStyle(fontWeight: FontWeight.w800) : null)]), style: const TextStyle(fontSize: 14, height: 1.4)),
                ),
          ],
        ]),
      );
}

/// What the AI should always know: word meanings and facts (ai_memory, shared with the web app). Admins only.
class _Teach extends StatefulWidget {
  const _Teach();
  @override
  State<_Teach> createState() => _TeachState();
}

class _TeachState extends State<_Teach> {
  final _k = GlobalKey<AsyncBodyState>();
  final note = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() f) async {
    setState(() => busy = true);
    try {
      await f();
      await _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _add() async {
    final text = note.text.trim();
    if (text.length < 2) return;
    await _do(() async {
      await db.from('ai_memory').insert({'note': text});
      note.clear();
    });
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Write what the AI should always know. Example: “Azzouz fuel is always Expense” or “today sale = Today Azzouz total sale”.'), style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: TextField(key: const Key('ai-note'), controller: note, maxLength: 300, decoration: const InputDecoration(counterText: ''), onSubmitted: (_) => _add())),
              const SizedBox(width: 8),
              IconButton.filled(key: const Key('ai-note-add'), tooltip: tr('Add'), onPressed: busy ? null : _add, icon: const Icon(Lucide.plus, size: 20)),
            ]),
          ]),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            key: _k,
            load: () async => rows(await db.from('ai_memory').select('id,note').order('created_at')),
            builder: (context, l, _) => ListView(padding: const EdgeInsets.all(14), children: [
              if (l.isEmpty) EmptyState(tr('Nothing remembered yet.'), icon: Lucide.sparkles),
              for (final n in l)
                Panel(
                  padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                  child: Row(children: [
                    Expanded(child: Text('${n['note']}')),
                    IconButton(tooltip: tr('Remove'), icon: const Icon(Lucide.trash2, size: 18, color: AppColors.danger), onPressed: busy ? null : () => _do(() => db.from('ai_memory').delete().eq('id', n['id']))),
                  ]),
                ),
            ]),
          ),
        ),
      ]);
}
