import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Same translation table as the web app (assets/i18n.tsv = en<TAB>ar<TAB>bn).
/// English text is the key; missing entries fall back to English.
class I18n extends ChangeNotifier {
  I18n._();
  static final I18n instance = I18n._();

  static const _prefKey = 'ui_lang';
  String _lang = 'en';
  final Map<String, List<String>> _table = {};

  String get lang => _lang;
  bool get isRtl => _lang == 'ar';

  Future<void> load() async {
    final raw = await rootBundle.loadString('assets/i18n.tsv');
    for (final line in raw.split('\n')) {
      final parts = line.split('\t');
      if (parts.length < 3 || parts[0].trim().isEmpty) continue;
      String plain(String s) => s.trim().replaceAll(r'\n', '\n');
      _table[plain(parts[0])] = [plain(parts[1]), plain(parts[2])];
    }
    final prefs = await SharedPreferences.getInstance();
    _lang = prefs.getString(_prefKey) ?? 'en';
  }

  Future<void> setLang(String lang) async {
    _lang = lang;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, lang);
    notifyListeners();
  }

  String t(String en) {
    if (_lang == 'en') return en;
    final row = _table[en];
    if (row == null) return en;
    final v = _lang == 'ar' ? row[0] : row[1];
    return v.isEmpty ? en : v;
  }
}

String tr(String en) => I18n.instance.t(en);
