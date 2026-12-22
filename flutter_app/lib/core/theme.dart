import 'package:flutter/services.dart';
import 'ui.dart';

/// Colours come from Arabic astronomical manuscripts: lapis for structure, vermilion for rubrication.
class Kawn {
  static const lapis = Color(0xFF24409A);
  static const lapisDeep = Color(0xFF14245C);
  static const lapisLight = Color(0xFFA9BBFF);
  static const vermilion = Color(0xFFC2412A);
  static const vermilionLight = Color(0xFFFFB4A3);
  static const radius = 14.0;
  static const gap = 16.0;
}

ThemeData kawnTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: Kawn.lapis, brightness: b).copyWith(
    primary: dark ? Kawn.lapisLight : Kawn.lapis,
    onPrimary: dark ? Kawn.lapisDeep : Colors.white,
    secondary: dark ? Kawn.vermilionLight : Kawn.vermilion,
    onSecondary: dark ? const Color(0xFF4A1308) : Colors.white,
    surface: dark ? const Color(0xFF10131C) : const Color(0xFFFBFBFD),
    onSurface: dark ? const Color(0xFFE6E8F0) : const Color(0xFF171A24),
    onSurfaceVariant: dark ? const Color(0xFFB4B9C9) : const Color(0xFF515769),
    surfaceContainerLowest: dark ? const Color(0xFF0B0E15) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF161A25) : const Color(0xFFF4F5F9),
    surfaceContainer: dark ? const Color(0xFF1B202D) : const Color(0xFFEDEFF6),
    surfaceContainerHigh: dark ? const Color(0xFF232938) : const Color(0xFFE6E9F2),
    surfaceContainerHighest: dark ? const Color(0xFF2B3244) : const Color(0xFFDFE3EE),
    outlineVariant: dark ? const Color(0xFF333A4D) : const Color(0xFFD5D9E5),
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'Plex', scaffoldBackgroundColor: scheme.surface);
  TextStyle kufi(TextStyle? s, double size) => s!.copyWith(fontFamily: 'Kufi', fontSize: size, fontWeight: FontWeight.w600, height: 1.35, letterSpacing: 0, wordSpacing: size * .12); // Reem Kufi's own word space is too tight for Latin
  final t = base.textTheme;
  final text = t.copyWith(
    displaySmall: kufi(t.displaySmall, 34), headlineMedium: kufi(t.headlineMedium, 28), headlineSmall: kufi(t.headlineSmall, 23), titleLarge: kufi(t.titleLarge, 20),
    titleMedium: t.titleMedium!.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0), titleSmall: t.titleSmall!.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0, height: 1.4),
    bodyLarge: t.bodyLarge!.copyWith(height: 1.65, letterSpacing: 0), bodyMedium: t.bodyMedium!.copyWith(height: 1.6, letterSpacing: 0), bodySmall: t.bodySmall!.copyWith(height: 1.5, letterSpacing: 0),
    labelLarge: t.labelLarge!.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0), labelMedium: t.labelMedium!.copyWith(letterSpacing: 0), labelSmall: t.labelSmall!.copyWith(letterSpacing: 0),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Kawn.radius));
  const button = Size(48, 50);
  return base.copyWith(
    textTheme: text,
    appBarTheme: AppBarTheme(backgroundColor: scheme.surface, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 1, centerTitle: false, titleTextStyle: text.titleLarge!.copyWith(color: scheme.onSurface),
        systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark),
    cardTheme: CardThemeData(elevation: 0, margin: EdgeInsets.zero, color: scheme.surfaceContainerLow, shape: shape, clipBehavior: Clip.antiAlias),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: button, shape: shape, textStyle: text.labelLarge)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: button, shape: shape, side: BorderSide(color: scheme.outlineVariant), textStyle: text.labelLarge)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48), textStyle: text.labelLarge)),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: scheme.surfaceContainerLow, border: OutlineInputBorder(borderRadius: BorderRadius.circular(Kawn.radius), borderSide: BorderSide(color: scheme.outlineVariant)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Kawn.radius), borderSide: BorderSide(color: scheme.outlineVariant))),
    chipTheme: base.chipTheme.copyWith(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), side: BorderSide(color: scheme.outlineVariant), labelStyle: text.labelMedium!.copyWith(color: scheme.onSurface), backgroundColor: scheme.surface),
    navigationBarTheme: NavigationBarThemeData(height: 68, backgroundColor: scheme.surfaceContainerLowest, indicatorColor: scheme.primary.withValues(alpha: .14), labelTextStyle: WidgetStatePropertyAll(text.labelSmall), surfaceTintColor: Colors.transparent),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: scheme.surfaceContainerLowest, indicatorColor: scheme.primary.withValues(alpha: .14)),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1, thickness: 1),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: shape),
    bottomSheetTheme: BottomSheetThemeData(showDragHandle: true, backgroundColor: scheme.surface, surfaceTintColor: Colors.transparent),
    listTileTheme: ListTileThemeData(iconColor: scheme.onSurfaceVariant, shape: shape),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary, linearTrackColor: scheme.surfaceContainerHigh),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: PredictiveBackPageTransitionsBuilder()}),
  );
}
