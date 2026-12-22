import 'package:material_ui/material_ui.dart';

import 'models.dart';

/// Stages take the colours of competition weight plates, light to heavy:
/// 10 kg green, 15 kg yellow, 20 kg blue, 25 kg red.
extension StageColor on Stage {
  Color get color => switch (this) {
    Stage.week1 => const Color(0xFF1F9D55),
    Stage.weeks2to4 => const Color(0xFFF2B705),
    Stage.month2 => const Color(0xFF1C64D1),
    Stage.month3 => const Color(0xFFD62F2F),
  };
}

const ink = Color(0xFF17191C);
const inkSoft = Color(0xFF565C64);
const line = Color(0xFFD9DCE0);
const ground = Color(0xFFF1F2F4);
const warn = Color(0xFFA33B00);

/// Condensed numerals, sized to be read from a few steps away.
TextStyle numerals(double size, {Color color = ink}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontWeight: FontWeight.w700,
  fontSize: size,
  height: 1,
  color: color,
  fontFeatures: const [FontFeature.tabularFigures()],
);

ThemeData buildTheme() {
  const scheme = ColorScheme.light(
    primary: ink,
    onPrimary: Colors.white,
    secondary: ink,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFE2E4E8),
    onSecondaryContainer: ink,
    surface: Colors.white,
    onSurface: ink,
    onSurfaceVariant: inkSoft,
    surfaceContainerHighest: ground,
    outline: Color(0xFF8A9099),
    outlineVariant: line,
    error: Color(0xFFB3261E),
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Barlow');
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  const buttonText = TextStyle(
    fontFamily: 'Barlow',
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  return base.copyWith(
    scaffoldBackgroundColor: ground,
    textTheme: base.textTheme.copyWith(
      headlineMedium: numerals(34).copyWith(height: 1.05),
      headlineSmall: numerals(26).copyWith(height: 1.1),
      titleMedium: base.textTheme.titleMedium!.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      bodyLarge: base.textTheme.bodyLarge!.copyWith(letterSpacing: 0),
      bodyMedium: base.textTheme.bodyMedium!.copyWith(
        fontSize: 15,
        letterSpacing: 0,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: ground,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: numerals(28),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: shape,
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(
        fontFamily: 'Barlow',
        fontSize: 17,
        fontWeight: FontWeight.w500,
        color: ink,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Barlow',
        fontSize: 14.5,
        height: 1.35,
        color: inkSoft,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: buttonText.copyWith(fontSize: 15),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: ink,
      foregroundColor: Colors.white,
      elevation: 2,
      shape: shape,
      extendedTextStyle: buttonText,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF8A9099)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: 'Barlow',
          fontSize: 13,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: ink,
        ),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ground,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
  );
}
