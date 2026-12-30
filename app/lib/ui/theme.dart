/// Tema de mymo según el sistema de diseño (stitch_minimalist_expense_tracker/
/// mymo_design_system.md): Material 3 minimalista con verde azulado #00695C.
library;

import 'package:material_ui/material_ui.dart';

const _display = 'Alata';
const _text = 'Instrument Sans';
const _mono = 'Red Hat Mono';

const _light = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF004F45),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFF00695C),
  onPrimaryContainer: Color(0xFFFFFFFF),
  secondary: Color(0xFF47645E),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFC6E6DE),
  onSecondaryContainer: Color(0xFF183530),
  tertiary: Color(0xFF703321),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFF8D4A36),
  onTertiaryContainer: Color(0xFFFFFFFF),
  error: Color(0xFFBA1A1A),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFFFDAD6),
  onErrorContainer: Color(0xFF93000A),
  surface: Color(0xFFF7FAF8),
  onSurface: Color(0xFF181C1B),
  surfaceDim: Color(0xFFD7DBD8),
  surfaceBright: Color(0xFFF7FAF8),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFF1F4F2),
  surfaceContainer: Color(0xFFEBEFEC),
  surfaceContainerHigh: Color(0xFFE5E9E6),
  surfaceContainerHighest: Color(0xFFE0E3E1),
  onSurfaceVariant: Color(0xFF3E4946),
  outline: Color(0xFF6E7976),
  outlineVariant: Color(0xFFBEC9C5),
  inverseSurface: Color(0xFF2D3130),
  onInverseSurface: Color(0xFFEEF1EF),
  inversePrimary: Color(0xFF84D5C5),
  surfaceTint: Color(0xFF004F45),
);

const _dark = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFF84D5C5),
  onPrimary: Color(0xFF003730),
  primaryContainer: Color(0xFF00695C),
  onPrimaryContainer: Color(0xFF94E5D5),
  secondary: Color(0xFFAECDC5),
  onSecondary: Color(0xFF183530),
  secondaryContainer: Color(0xFF2F4C46),
  onSecondaryContainer: Color(0xFFC9E9E1),
  tertiary: Color(0xFFFFB59F),
  onTertiary: Color(0xFF561F0F),
  tertiaryContainer: Color(0xFF8D4A36),
  onTertiaryContainer: Color(0xFFFFCABB),
  error: Color(0xFFFFB4AB),
  onError: Color(0xFF690005),
  errorContainer: Color(0xFF93000A),
  onErrorContainer: Color(0xFFFFDAD6),
  surface: Color(0xFF101413),
  onSurface: Color(0xFFE0E3E1),
  surfaceDim: Color(0xFF101413),
  surfaceBright: Color(0xFF363A39),
  surfaceContainerLowest: Color(0xFF0B0F0E),
  surfaceContainerLow: Color(0xFF181C1B),
  surfaceContainer: Color(0xFF1C201F),
  surfaceContainerHigh: Color(0xFF272B2A),
  surfaceContainerHighest: Color(0xFF313634),
  onSurfaceVariant: Color(0xFFBEC9C5),
  outline: Color(0xFF889390),
  outlineVariant: Color(0xFF3E4946),
  inverseSurface: Color(0xFFE0E3E1),
  onInverseSurface: Color(0xFF2D3130),
  inversePrimary: Color(0xFF046B5E),
  surfaceTint: Color(0xFF84D5C5),
);

/// Colores semánticos que Material no trae: ingreso y aviso. El gasto usa
/// `colorScheme.error`.
@immutable
class MymoColors extends ThemeExtension<MymoColors> {
  const MymoColors({
    required this.income,
    required this.incomeContainer,
    required this.onIncomeContainer,
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
  });

  final Color income;
  final Color incomeContainer;
  final Color onIncomeContainer;
  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;

  static const light = MymoColors(
    income: Color(0xFF146C43),
    incomeContainer: Color(0xFFD1F2E1),
    onIncomeContainer: Color(0xFF0B462B),
    warning: Color(0xFF8A5300),
    warningContainer: Color(0xFFFFECD1),
    onWarningContainer: Color(0xFF5C3600),
  );

  /// La guía no define variantes oscuras: se aclaran para tener contraste.
  static const dark = MymoColors(
    income: Color(0xFF8BD8AE),
    incomeContainer: Color(0xFF0B462B),
    onIncomeContainer: Color(0xFFD1F2E1),
    warning: Color(0xFFFFB960),
    warningContainer: Color(0xFF5C3600),
    onWarningContainer: Color(0xFFFFECD1),
  );

  static MymoColors of(BuildContext context) =>
      Theme.of(context).extension<MymoColors>()!;

  @override
  MymoColors copyWith() => this;

  @override
  MymoColors lerp(MymoColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

const _tabular = [FontFeature.tabularFigures()];

/// Cifra principal: "$ 18.420.500".
const amountStyle = TextStyle(
  fontFamily: _display,
  fontSize: 32,
  height: 38 / 32,
  letterSpacing: -0.5,
  fontFeatures: _tabular,
);

/// Montos dentro de listas y tarjetas.
const figureStyle = TextStyle(
  fontFamily: _text,
  fontSize: 15,
  height: 20 / 15,
  fontWeight: FontWeight.w600,
  fontFeatures: _tabular,
);

/// Tasas y códigos de moneda: "10,8 % EA", "USD 20,00".
const monoStyle = TextStyle(
  fontFamily: _mono,
  fontSize: 12,
  height: 16 / 12,
  fontWeight: FontWeight.w500,
  fontFeatures: _tabular,
);

const _textTheme = TextTheme(
  displayMedium: TextStyle(
    fontFamily: _display,
    fontSize: 36,
    height: 42 / 36,
    letterSpacing: -0.5,
  ),
  displaySmall: amountStyle,
  headlineMedium: amountStyle,
  headlineSmall: TextStyle(
    fontFamily: _display,
    fontSize: 22,
    height: 28 / 22,
    letterSpacing: -0.2,
  ),
  titleLarge: TextStyle(
    fontFamily: _display,
    fontSize: 22,
    height: 28 / 22,
    letterSpacing: -0.2,
  ),
  titleMedium: TextStyle(
    fontFamily: _text,
    fontSize: 15,
    height: 20 / 15,
    fontWeight: FontWeight.w600,
  ),
  titleSmall: TextStyle(
    fontFamily: _text,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  ),
  bodyLarge: TextStyle(fontFamily: _text, fontSize: 15, height: 20 / 15),
  bodyMedium: TextStyle(fontFamily: _text, fontSize: 14, height: 20 / 14),
  bodySmall: TextStyle(
    fontFamily: _text,
    fontSize: 12,
    height: 16 / 12,
    letterSpacing: 0.1,
  ),
  labelLarge: TextStyle(
    fontFamily: _text,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  ),
  labelMedium: TextStyle(
    fontFamily: _text,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.3,
  ),
  labelSmall: TextStyle(
    fontFamily: _text,
    fontSize: 11,
    height: 16 / 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.3,
  ),
);

ThemeData mymoTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final c = isDark ? _dark : _light;
  final cardColor = isDark ? c.surfaceContainerLow : c.surfaceContainerLowest;
  final radius12 = BorderRadius.circular(12);
  final border = OutlineInputBorder(
    borderRadius: radius12,
    borderSide: BorderSide(color: c.outlineVariant),
  );
  return ThemeData(
    colorScheme: c,
    fontFamily: _text,
    textTheme: _textTheme,
    scaffoldBackgroundColor: c.surface,
    extensions: [isDark ? MymoColors.dark : MymoColors.light],
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.onSurface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: _textTheme.titleLarge!.copyWith(color: c.onSurface),
      shape: Border(
        bottom: BorderSide(color: c.outlineVariant.withValues(alpha: 0.5)),
      ),
    ),
    cardTheme: CardThemeData(
      color: cardColor,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.outlineVariant.withValues(alpha: 0.6)),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: c.outlineVariant.withValues(alpha: 0.6),
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cardColor,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: c.primary, width: 2),
      ),
      errorBorder: border.copyWith(borderSide: BorderSide(color: c.error)),
      focusedErrorBorder: border.copyWith(
        borderSide: BorderSide(color: c.error, width: 2),
      ),
      hintStyle: TextStyle(color: c.onSurfaceVariant.withValues(alpha: 0.7)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primaryContainer,
        foregroundColor: c.onPrimaryContainer,
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
        textStyle: _textTheme.labelLarge!.copyWith(fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius12),
        side: BorderSide(color: c.outlineVariant),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primaryContainer,
      foregroundColor: isDark ? Colors.white : c.onPrimaryContainer,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      extendedTextStyle: _textTheme.labelLarge!.copyWith(fontSize: 15),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cardColor,
      indicatorColor: c.secondaryContainer,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(_textTheme.labelMedium),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: c.outlineVariant),
      backgroundColor: cardColor,
      labelStyle: _textTheme.bodySmall!.copyWith(color: c.onSurface),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainerLow,
      titleTextStyle: _textTheme.headlineSmall!.copyWith(color: c.onSurface),
    ),
  );
}
