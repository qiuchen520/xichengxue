import 'package:flutter/material.dart';

/// 应用配色（支持浅色 / 深色 / 高对比）。
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final Color bg;
  final Color card;
  final Color cardAlt;
  final Color text;
  final Color muted;
  final Color line;
  final Color ink;
  final Color onInk;
  final Color accent;
  final Color accentDeep;
  final Color accentSoft;
  final Color good;
  final Color bad;
  final Color warn;
  final Color gold;

  const AppPalette({
    required this.bg,
    required this.card,
    required this.cardAlt,
    required this.text,
    required this.muted,
    required this.line,
    required this.ink,
    required this.onInk,
    required this.accent,
    required this.accentDeep,
    required this.accentSoft,
    required this.good,
    required this.bad,
    required this.warn,
    required this.gold,
  });

  static const light = AppPalette(
    bg: Color(0xFFF7F1E4),
    card: Color(0xFFFFFDF8),
    cardAlt: Color(0xFFF1E8D6),
    text: Color(0xFF22333A),
    muted: Color(0xFF64757B),
    line: Color(0xFFE2D8C4),
    ink: Color(0xFF20363C),
    onInk: Color(0xFFFAF4E5),
    accent: Color(0xFFE06A44),
    accentDeep: Color(0xFFC85530),
    accentSoft: Color(0xFFFBE6DC),
    good: Color(0xFF3E8E6E),
    bad: Color(0xFFC44536),
    warn: Color(0xFFB0772B),
    gold: Color(0xFFE4BE7E),
  );

  static const dark = AppPalette(
    bg: Color(0xFF0F1B1F),
    card: Color(0xFF192A30),
    cardAlt: Color(0xFF21363D),
    text: Color(0xFFF1EADA),
    muted: Color(0xFF9DB0B4),
    line: Color(0xFF2D454C),
    ink: Color(0xFF0C171A),
    onInk: Color(0xFFFAF4E5),
    accent: Color(0xFFF08A64),
    accentDeep: Color(0xFFE07A54),
    accentSoft: Color(0xFF3A2A23),
    good: Color(0xFF6FBF9A),
    bad: Color(0xFFF08A80),
    warn: Color(0xFFE4BE7E),
    gold: Color(0xFFE4BE7E),
  );

  static const lightHigh = AppPalette(
    bg: Color(0xFFFFFDF7),
    card: Color(0xFFFFFFFF),
    cardAlt: Color(0xFFF4EEDF),
    text: Color(0xFF0A1215),
    muted: Color(0xFF3E4C51),
    line: Color(0xFF9AA6A9),
    ink: Color(0xFF0E1D21),
    onInk: Color(0xFFFFFFFF),
    accent: Color(0xFFC9451B),
    accentDeep: Color(0xFFA93712),
    accentSoft: Color(0xFFFFE9DE),
    good: Color(0xFF1E6B4F),
    bad: Color(0xFFA32618),
    warn: Color(0xFF7A4F11),
    gold: Color(0xFFB98A3E),
  );

  static const darkHigh = AppPalette(
    bg: Color(0xFF050B0D),
    card: Color(0xFF0E1A1E),
    cardAlt: Color(0xFF172A30),
    text: Color(0xFFFFFFFF),
    muted: Color(0xFFD0DCDE),
    line: Color(0xFF6A878E),
    ink: Color(0xFF020708),
    onInk: Color(0xFFFFFFFF),
    accent: Color(0xFFFFA07A),
    accentDeep: Color(0xFFFF8A5E),
    accentSoft: Color(0xFF3B241B),
    good: Color(0xFF8FE0B8),
    bad: Color(0xFFFFA198),
    warn: Color(0xFFFFD68A),
    gold: Color(0xFFFFD68A),
  );

  @override
  AppPalette copyWith({
    Color? bg,
    Color? card,
    Color? cardAlt,
    Color? text,
    Color? muted,
    Color? line,
    Color? ink,
    Color? onInk,
    Color? accent,
    Color? accentDeep,
    Color? accentSoft,
    Color? good,
    Color? bad,
    Color? warn,
    Color? gold,
  }) {
    return AppPalette(
      bg: bg ?? this.bg,
      card: card ?? this.card,
      cardAlt: cardAlt ?? this.cardAlt,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      line: line ?? this.line,
      ink: ink ?? this.ink,
      onInk: onInk ?? this.onInk,
      accent: accent ?? this.accent,
      accentDeep: accentDeep ?? this.accentDeep,
      accentSoft: accentSoft ?? this.accentSoft,
      good: good ?? this.good,
      bad: bad ?? this.bad,
      warn: warn ?? this.warn,
      gold: gold ?? this.gold,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      bg: Color.lerp(bg, other.bg, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardAlt: Color.lerp(cardAlt, other.cardAlt, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      line: Color.lerp(line, other.line, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentDeep: Color.lerp(accentDeep, other.accentDeep, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      good: Color.lerp(good, other.good, t)!,
      bad: Color.lerp(bad, other.bad, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
    );
  }
}

/// 标题/古诗用的宋体（Noto Serif SC 子集，随包内置，离线可用）。
const String kSerifFont = 'NotoSerifSC';

extension PaletteX on BuildContext {
  AppPalette get pal =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}

/// 配色方案定义：只给出浅色模式的种子色，深色 / 高对比自动推导。
class PaletteSpec {
  final String id;
  final String name;
  final String description;
  final Color accent;
  final Color accentDeep;
  final Color accentSoft;
  final Color ink;
  final Color bg;
  final Color card;
  final Color cardAlt;
  final Color gold;

  const PaletteSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.accent,
    required this.accentDeep,
    required this.accentSoft,
    required this.ink,
    required this.bg,
    required this.card,
    required this.cardAlt,
    required this.gold,
  });
}

const List<PaletteSpec> palettePresets = [
  PaletteSpec(
    id: 'ink',
    name: '墨青',
    description: '默认 · 暖纸墨青',
    accent: Color(0xFFE06A44),
    accentDeep: Color(0xFFC85530),
    accentSoft: Color(0xFFFBE6DC),
    ink: Color(0xFF20363C),
    bg: Color(0xFFF7F1E4),
    card: Color(0xFFFFFDF8),
    cardAlt: Color(0xFFF1E8D6),
    gold: Color(0xFFE4BE7E),
  ),
  PaletteSpec(
    id: 'blue',
    name: '黛蓝',
    description: '清冷 · 青灰纸面',
    accent: Color(0xFF4F80A8),
    accentDeep: Color(0xFF3A6588),
    accentSoft: Color(0xFFE3EEF6),
    ink: Color(0xFF1E3346),
    bg: Color(0xFFF2F6FA),
    card: Color(0xFFFFFFFF),
    cardAlt: Color(0xFFE7EFF6),
    gold: Color(0xFFDDB878),
  ),
  PaletteSpec(
    id: 'cinnabar',
    name: '朱砂',
    description: '温润 · 红笺素纸',
    accent: Color(0xFFC94F38),
    accentDeep: Color(0xFFA83B26),
    accentSoft: Color(0xFFFBE4DB),
    ink: Color(0xFF3A2420),
    bg: Color(0xFFFAF3EC),
    card: Color(0xFFFFFDF9),
    cardAlt: Color(0xFFF3E6DA),
    gold: Color(0xFFDDB26A),
  ),
  PaletteSpec(
    id: 'bamboo',
    name: '竹青',
    description: '清新 · 草木纸色',
    accent: Color(0xFF4C8B6B),
    accentDeep: Color(0xFF3A7055),
    accentSoft: Color(0xFFE0F0E7),
    ink: Color(0xFF22382F),
    bg: Color(0xFFF3F7F1),
    card: Color(0xFFFDFEFA),
    cardAlt: Color(0xFFE6EFE4),
    gold: Color(0xFFD9BE7A),
  ),
  PaletteSpec(
    id: 'violet',
    name: '紫檀',
    description: '雅致 · 淡紫书卷',
    accent: Color(0xFF8A63B0),
    accentDeep: Color(0xFF6F4B93),
    accentSoft: Color(0xFFF0E7F8),
    ink: Color(0xFF2E2638),
    bg: Color(0xFFF7F3FA),
    card: Color(0xFFFFFDFF),
    cardAlt: Color(0xFFEDE4F0),
    gold: Color(0xFFDDBE8E),
  ),
  PaletteSpec(
    id: 'amber',
    name: '秋杏',
    description: '温暖 · 杏黄信笺',
    accent: Color(0xFFC98A3E),
    accentDeep: Color(0xFFA96F28),
    accentSoft: Color(0xFFF9EDD9),
    ink: Color(0xFF3A2E1E),
    bg: Color(0xFFFAF5EA),
    card: Color(0xFFFFFDF7),
    cardAlt: Color(0xFFF1E7D2),
    gold: Color(0xFFDFC084),
  ),
];

PaletteSpec paletteSpecById(String id) {
  for (final p in palettePresets) {
    if (p.id == id) return p;
  }
  return palettePresets.first;
}

/// 根据配色 id + 明暗 + 高对比生成完整调色板。
AppPalette buildPalette(
  String paletteId, {
  required bool dark,
  required bool highContrast,
}) {
  final spec = paletteSpecById(paletteId);
  Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
  if (!dark) {
    final light = AppPalette(
      bg: spec.bg,
      card: spec.card,
      cardAlt: spec.cardAlt,
      text: const Color(0xFF22333A),
      muted: const Color(0xFF64757B),
      line: const Color(0xFFE2D8C4),
      ink: spec.ink,
      onInk: const Color(0xFFFAF4E5),
      accent: spec.accent,
      accentDeep: spec.accentDeep,
      accentSoft: spec.accentSoft,
      good: const Color(0xFF3E8E6E),
      bad: const Color(0xFFC44536),
      warn: const Color(0xFFB0772B),
      gold: spec.gold,
    );
    if (!highContrast) return light;
    return light.copyWith(
      bg: const Color(0xFFFFFDF7),
      card: Colors.white,
      cardAlt: mix(spec.cardAlt, Colors.black, .04),
      text: const Color(0xFF0A1215),
      muted: const Color(0xFF3E4C51),
      line: const Color(0xFF9AA6A9),
      ink: mix(spec.ink, Colors.black, .3),
      accent: mix(spec.accent, Colors.black, .18),
      accentDeep: mix(spec.accentDeep, Colors.black, .18),
      accentSoft: spec.accentSoft,
      good: const Color(0xFF1E6B4F),
      bad: const Color(0xFFA32618),
      warn: const Color(0xFF7A4F11),
      gold: mix(spec.gold, Colors.black, .25),
    );
  }
  final darkPal = AppPalette(
    bg: mix(spec.ink, Colors.black, .58),
    card: mix(spec.ink, Colors.black, .38),
    cardAlt: mix(spec.ink, Colors.black, .22),
    text: const Color(0xFFF1EADA),
    muted: const Color(0xFF9DB0B4),
    line: mix(spec.ink, Colors.white, .26),
    ink: mix(spec.ink, Colors.black, .55),
    onInk: const Color(0xFFFAF4E5),
    accent: mix(spec.accent, Colors.white, .18),
    accentDeep: mix(spec.accent, Colors.white, .1),
    accentSoft: mix(spec.accent, spec.ink, .72),
    good: const Color(0xFF6FBF9A),
    bad: const Color(0xFFF08A80),
    warn: const Color(0xFFE4BE7E),
    gold: mix(spec.gold, Colors.white, .1),
  );
  if (!highContrast) return darkPal;
  return darkPal.copyWith(
    bg: const Color(0xFF050B0D),
    card: mix(spec.ink, Colors.black, .72),
    cardAlt: mix(spec.ink, Colors.black, .6),
    text: Colors.white,
    muted: const Color(0xFFD0DCDE),
    line: const Color(0xFF6A878E),
    ink: const Color(0xFF020708),
    accent: mix(spec.accent, Colors.white, .4),
    accentDeep: mix(spec.accent, Colors.white, .3),
    accentSoft: mix(spec.accent, spec.ink, .75),
    good: const Color(0xFF8FE0B8),
    bad: const Color(0xFFFFA198),
    warn: const Color(0xFFFFD68A),
    gold: const Color(0xFFFFD68A),
  );
}

ThemeData buildAppTheme({
  required bool dark,
  required bool highContrast,
  String paletteId = 'ink',
}) {
  final pal = buildPalette(paletteId, dark: dark, highContrast: highContrast);
  final scheme = ColorScheme.fromSeed(
    seedColor: pal.ink,
    brightness: dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: pal.accent,
    onPrimary: Colors.white,
    secondary: pal.ink,
    onSecondary: pal.onInk,
    surface: pal.card,
    onSurface: pal.text,
    error: pal.bad,
    outline: pal.line,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    fontFamily: 'NotoSansSC',
    scaffoldBackgroundColor: pal.bg,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    extensions: [pal],
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: pal.text,
      displayColor: pal.text,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: pal.bg,
      foregroundColor: pal.text,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: pal.text,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: .3,
      ),
      iconTheme: IconThemeData(color: pal.text),
    ),
    cardTheme: CardThemeData(
      color: pal.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: pal.line),
      ),
    ),
    dividerTheme: DividerThemeData(color: pal.line, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: pal.card,
      hintStyle: TextStyle(color: pal.muted, fontSize: 14),
      labelStyle: TextStyle(color: pal.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: pal.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: pal.accent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: pal.bad),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: pal.bad, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: pal.accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: pal.text,
        side: BorderSide(color: pal.line),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: pal.accentDeep,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: pal.card,
      selectedColor: pal.accentSoft,
      side: BorderSide(color: pal.line),
      labelStyle: TextStyle(color: pal.text, fontSize: 12.5),
      secondaryLabelStyle: TextStyle(color: pal.accentDeep, fontSize: 12.5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: pal.card,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: pal.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titleTextStyle: TextStyle(
        color: pal.text,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: TextStyle(color: pal.text, fontSize: 14, height: 1.55),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: pal.ink,
      contentTextStyle: TextStyle(color: pal.onInk, fontSize: 13.5),
      actionTextColor: pal.gold,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: pal.accentDeep,
      unselectedLabelColor: pal.muted,
      indicatorColor: pal.accent,
      dividerColor: Colors.transparent,
      labelStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
      unselectedLabelStyle:
          const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: pal.card,
      indicatorColor: pal.accentSoft,
      surfaceTintColor: Colors.transparent,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? pal.accentDeep : pal.muted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 23,
          color: selected ? pal.accentDeep : pal.muted,
        );
      }),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? Colors.white : pal.card),
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? pal.accent : pal.line),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: pal.accent,
      inactiveTrackColor: pal.line,
      thumbColor: pal.accent,
      overlayColor: pal.accent.withValues(alpha: .14),
      trackHeight: 3,
    ),
  );
}
