import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One colour set = the CSS variables of the web app (src/styles.css + src/lib/themes.ts).
class Palette {
  final Color bg, card, fg, primary, glow, accent, accentFg, soft, mutedFg, border;
  const Palette(
      {required this.bg,
      required this.card,
      required this.fg,
      required this.primary,
      required this.glow,
      required this.accent,
      required this.accentFg,
      required this.soft,
      required this.mutedFg,
      required this.border});
}

// Classic light theme (styles.css :root, oklch converted to hex).
const _classic = Palette(
  bg: Color(0xFFFBFAF6),
  card: Color(0xFFFFFFFF),
  fg: Color(0xFF0B121A),
  primary: Color(0xFF00AB92),
  glow: Color(0xFF37C695),
  accent: Color(0xFFD0F5EB),
  accentFg: Color(0xFF002A22),
  soft: Color(0xFFEDF3F7),
  mutedFg: Color(0xFF5B646F),
  border: Color(0xFFDCE2E8),
);
// "New UI" (Aurora) light vars — V2_VARS.light.
const _aurora = Palette(
  bg: Color(0xFFF3F2F9),
  card: Color(0xFFFFFFFF),
  fg: Color(0xFF15122E),
  primary: Color(0xFF6B4CFF),
  glow: Color(0xFF18C8E8),
  accent: Color(0xFFECE8FF),
  accentFg: Color(0xFF4A2FD0),
  soft: Color(0xFFEBE9F5),
  mutedFg: Color(0xFF6A6785),
  border: Color(0xFFE3E0F0),
);
// PALETTES in themes.ts.
const palettes = <String, Palette>{
  'plum': Palette(
      bg: Color(0xFFF5F0EA),
      card: Color(0xFFFFFDFA),
      fg: Color(0xFF2B2433),
      primary: Color(0xFF4A3F5C),
      glow: Color(0xFFE8913A),
      accent: Color(0xFFF6E7D3),
      accentFg: Color(0xFF7A4A12),
      soft: Color(0xFFEEE6DD),
      mutedFg: Color(0xFF675E72),
      border: Color(0xFFE3DACF)),
  'sage': Palette(
      bg: Color(0xFFF1F4EE),
      card: Color(0xFFFCFDFB),
      fg: Color(0xFF1F2A22),
      primary: Color(0xFF3F6B4F),
      glow: Color(0xFF8FB49A),
      accent: Color(0xFFDFEADB),
      accentFg: Color(0xFF254634),
      soft: Color(0xFFE8EEE4),
      mutedFg: Color(0xFF566559),
      border: Color(0xFFDDE4D8)),
  'ocean': Palette(
      bg: Color(0xFFEEF4F4),
      card: Color(0xFFFBFEFE),
      fg: Color(0xFF14292C),
      primary: Color(0xFF1F6F78),
      glow: Color(0xFF4FB3BF),
      accent: Color(0xFFD9ECEC),
      accentFg: Color(0xFF12474D),
      soft: Color(0xFFE4EEEE),
      mutedFg: Color(0xFF50656A),
      border: Color(0xFFD6E4E5)),
  'terracotta': Palette(
      bg: Color(0xFFF6EFE9),
      card: Color(0xFFFFFCF9),
      fg: Color(0xFF2E211B),
      primary: Color(0xFFB0522E),
      glow: Color(0xFFE08A5F),
      accent: Color(0xFFF5DDD0),
      accentFg: Color(0xFF7A3519),
      soft: Color(0xFFEFE5DC),
      mutedFg: Color(0xFF6F5F56),
      border: Color(0xFFE8DACD)),
  'slate': Palette(
      bg: Color(0xFFF1F3F7),
      card: Color(0xFFFBFCFE),
      fg: Color(0xFF1C2333),
      primary: Color(0xFF3D5A99),
      glow: Color(0xFF7F9BD6),
      accent: Color(0xFFDDE5F4),
      accentFg: Color(0xFF243A6B),
      soft: Color(0xFFE8ECF3),
      mutedFg: Color(0xFF566075),
      border: Color(0xFFDCE1EA)),
  'rose': Palette(
      bg: Color(0xFFF7F0F1),
      card: Color(0xFFFFFCFC),
      fg: Color(0xFF2C1D22),
      primary: Color(0xFF8A2F4D),
      glow: Color(0xFFD9758F),
      accent: Color(0xFFF3DDE3),
      accentFg: Color(0xFF6B1F38),
      soft: Color(0xFFF0E5E8),
      mutedFg: Color(0xFF6E5A63),
      border: Color(0xFFEADADD)),
};

/// Interface style + palette + text size for this login (appearance in app_user_preferences), cached on the phone.
class UiPrefs extends ChangeNotifier {
  UiPrefs._();
  static final UiPrefs instance = UiPrefs._();
  String fontSize = 'standard', ui = 'classic', palette = 'default';

  double get scale => fontSize == 'small'
      ? .92
      : fontSize == 'large'
          ? 1.12
          : 1;
  bool get aurora => ui == 'new';
  Palette get colors => palettes[palette] ?? (aurora ? _aurora : _classic);
  double get radius => aurora ? 20 : 24;
  String get font => aurora ? 'PlusJakartaSans' : 'Inter';
  String get displayFont => aurora ? 'PlusJakartaSans' : 'Manrope';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    fontSize = p.getString('ui_font_size') ?? 'standard';
    ui = p.getString('ui_style') ?? 'classic';
    palette = p.getString('ui_palette') ?? 'default';
  }

  Future<void> apply({String? fontSize, String? ui, String? palette}) async {
    if (fontSize != null) this.fontSize = fontSize;
    if (ui != null) this.ui = ui;
    if (palette != null) this.palette = palette;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('ui_font_size', this.fontSize);
    await p.setString('ui_style', this.ui);
    await p.setString('ui_palette', this.palette);
  }

  Future<void> setFont(String v) => apply(fontSize: v);
}

/// Colours used across the screens. Brand colours follow the user's palette; status colours are fixed.
class AppColors {
  static Palette get _p => UiPrefs.instance.colors;
  static Color get primary => _p.primary;
  static Color get primaryGlow => _p.glow;
  static Color get background => _p.bg;
  static Color get card => _p.card;
  static Color get foreground => _p.fg;
  static Color get muted => _p.mutedFg;
  static Color get soft => _p.soft;
  static Color get accent => _p.accent;
  static Color get accentFg => _p.accentFg;
  static Color get border => _p.border;
  static const danger = Color(0xFFDC2626); // 4.8:1 on white, as text and as a filled button
  static const success = Color(0xFF15803D); // 5.0:1
  static const warning = Color(0xFFB45309); // 5.0:1
}

/// --shadow-soft
List<BoxShadow> softShadow() => UiPrefs.instance.aurora
    ? const [
        BoxShadow(color: Color(0x0F140A3C), blurRadius: 2, offset: Offset(0, 1)),
        BoxShadow(color: Color(0x2E3C1EA0), blurRadius: 24, spreadRadius: -10, offset: Offset(0, 8))
      ]
    : const [
        BoxShadow(color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
        BoxShadow(color: Color(0x14000000), blurRadius: 18, spreadRadius: -8, offset: Offset(0, 6))
      ];

/// --v2-grad / bg-gradient primary → glow
LinearGradient primaryGradient() => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [AppColors.primary, AppColors.primaryGlow]);

/// Gradient fill for a FilledButton (the web's bg-primary buttons).
ButtonLayerBuilder gradientLayer(Gradient Function() g, {double radius = 14}) => (context, states, child) => states.contains(WidgetState.disabled)
    ? (child ?? const SizedBox.shrink())
    : Ink(decoration: BoxDecoration(gradient: g(), borderRadius: BorderRadius.circular(radius)), child: child);

/// One-colour FilledButton (Delete, warnings): without the primary gradient of the theme.
ButtonStyle solidButton(Color color) => FilledButton.styleFrom(backgroundColor: color, shadowColor: color)
    .copyWith(backgroundBuilder: (context, states, child) => child ?? const SizedBox.shrink());

ThemeData buildTheme() {
  final u = UiPrefs.instance;
  final c = u.colors;
  final scheme = ColorScheme.fromSeed(seedColor: c.primary, brightness: Brightness.light).copyWith(
    primary: c.primary,
    onPrimary: Colors.white,
    secondary: c.glow,
    surface: c.card,
    onSurface: c.fg,
    onSurfaceVariant: c.mutedFg,
    surfaceContainerHighest: c.soft,
    surfaceContainerHigh: c.soft,
    surfaceContainer: c.card,
    surfaceContainerLow: c.card,
    surfaceContainerLowest: c.card,
    primaryContainer: c.accent,
    onPrimaryContainer: c.accentFg,
    secondaryContainer: c.accent,
    onSecondaryContainer: c.accentFg,
    outline: c.border,
    outlineVariant: c.border,
    error: AppColors.danger,
  );
  final r = BorderRadius.circular(14); // inputs & buttons (rounded-xl / 0.875rem)
  final cardR = BorderRadius.circular(u.radius - 4); // rounded-2xl
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: u.font, fontFamilyFallback: const ['NotoSansBengali', 'NotoSansArabic']);
  final text = base.textTheme.apply(bodyColor: c.fg, displayColor: c.fg);
  TextStyle disp(TextStyle? s) => (s ?? const TextStyle()).copyWith(fontFamily: u.displayFont, fontWeight: FontWeight.w700, letterSpacing: -0.3);
  return base.copyWith(
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    textTheme: text.copyWith(
      headlineSmall: disp(text.headlineSmall),
      titleLarge: disp(text.titleLarge),
      titleMedium: text.titleMedium?.copyWith(fontSize: 14.5, letterSpacing: 0, fontWeight: FontWeight.w500), // drop-down fields
      bodyLarge: text.bodyLarge?.copyWith(letterSpacing: 0), // text fields
      bodyMedium: text.bodyMedium?.copyWith(letterSpacing: 0),
      bodySmall: text.bodySmall?.copyWith(letterSpacing: 0),
      labelLarge: text.labelLarge?.copyWith(letterSpacing: 0),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: c.fg,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: u.displayFont, fontSize: 18, fontWeight: FontWeight.w700, color: c.fg, letterSpacing: -0.3),
    ),
    cardTheme: CardThemeData(
      color: c.card,
      surfaceTintColor: Colors.transparent,
      elevation: 1.5,
      shadowColor: u.aurora ? const Color(0x553C1EA0) : const Color(0x33000000),
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: cardR, side: BorderSide(color: c.border.withValues(alpha: .6))),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.mutedFg,
      textColor: c.fg,
      shape: RoundedRectangleBorder(borderRadius: cardR),
      horizontalTitleGap: 12,
      minLeadingWidth: 0,
      minVerticalPadding: 9,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      titleTextStyle: TextStyle(fontFamily: u.font, fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: c.fg),
      subtitleTextStyle: TextStyle(fontFamily: u.font, fontSize: 12, height: 1.35, color: c.mutedFg),
      leadingAndTrailingTextStyle: TextStyle(fontFamily: u.font, fontSize: 13.5, color: c.fg),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: u.aurora ? c.soft.withValues(alpha: .7) : c.card,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: c.mutedFg, fontSize: 13),
      hintStyle: TextStyle(color: c.mutedFg.withValues(alpha: .8)),
      prefixIconColor: c.mutedFg,
      border: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c.border)),
      enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c.border)),
      focusedBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c.primary, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 46),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        backgroundColor: c.primary,
        foregroundColor: Colors.white,
        elevation: u.aurora ? 3 : null,
        shadowColor: c.primary.withValues(alpha: .5),
        backgroundBuilder: u.aurora ? gradientLayer(primaryGradient) : null,
        textStyle: TextStyle(fontFamily: u.font, fontWeight: FontWeight.w600, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: r),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 46),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        foregroundColor: c.fg,
        backgroundColor: c.card,
        side: BorderSide(color: c.border),
        textStyle: TextStyle(fontFamily: u.font, fontWeight: FontWeight.w600, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: r),
      ),
    ),
    textButtonTheme:
        TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: c.primary, textStyle: TextStyle(fontFamily: u.font, fontWeight: FontWeight.w600))),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: Colors.white,
      elevation: 4,
      shape: const StadiumBorder(),
      extendedTextStyle: TextStyle(fontFamily: u.font, fontWeight: FontWeight.w700),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.card,
      selectedColor: c.primary,
      checkmarkColor: Colors.white,
      side: BorderSide(color: c.border),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
          fontFamily: u.font,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: WidgetStateColor.resolveWith((st) => st.contains(WidgetState.selected) ? Colors.white : c.fg)),
      secondaryLabelStyle: TextStyle(fontFamily: u.font, fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      showCheckmark: false,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.primary,
      unselectedLabelColor: c.mutedFg,
      indicatorColor: c.primary,
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(color: c.primary.withValues(alpha: .12), borderRadius: BorderRadius.circular(999)),
      dividerHeight: 0,
      labelPadding: const EdgeInsets.symmetric(horizontal: 14),
      splashBorderRadius: BorderRadius.circular(999),
      dividerColor: Colors.transparent,
      labelStyle: TextStyle(fontFamily: u.font, fontWeight: FontWeight.w700, fontSize: 13.5),
      unselectedLabelStyle: TextStyle(fontFamily: u.font, fontWeight: FontWeight.w500, fontSize: 13.5),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.card : c.soft),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.mutedFg),
        side: WidgetStatePropertyAll(BorderSide(color: c.border.withValues(alpha: .6))),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : null),
    ),
    bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24)))),
    dialogTheme:
        DialogThemeData(backgroundColor: c.card, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
    popupMenuTheme:
        PopupMenuThemeData(color: c.card, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    drawerTheme: DrawerThemeData(backgroundColor: c.card, surfaceTintColor: Colors.transparent),
    dividerTheme: DividerThemeData(color: c.border.withValues(alpha: .6), space: 1),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
