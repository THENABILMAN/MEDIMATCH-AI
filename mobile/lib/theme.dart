import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// The same palette as web/src/styles/tokens.css.
class Palette {
  static const ink = Color(0xFF000000);
  static const muted = Color(0xFF494949);
  static const surface = Color(0xFFFFFFFF);
  static const canvas = Color(0xFFEAEAEA);
  static const border = Color(0xFFD8D8D8);
  static const primary = Color(0xFF161616);
  static const primaryTint = Color(0xFFF4F4F4);
  static const ai = Color(0xFF805090);
  static const aiTint = Color(0xFFF3ECF6);
  static const danger = Color(0xFFB3261E);
  static const dangerTint = Color(0xFFFCEBEA);
  static const warning = Color(0xFF8A5300);
  static const warningTint = Color(0xFFFDF3E3);
  static const success = Color(0xFF1E7A3C);
  static const successTint = Color(0xFFE8F5EC);
}

ThemeData buildTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: Palette.primary,
    onPrimary: Colors.white,
    secondary: Palette.ai,
    onSecondary: Colors.white,
    error: Palette.danger,
    onError: Colors.white,
    surface: Palette.surface,
    onSurface: Palette.ink,
    surfaceContainerHighest: Palette.primaryTint,
    outline: Palette.border,
    outlineVariant: Palette.border,
  );
  final text = GoogleFonts.manropeTextTheme().apply(
    bodyColor: Palette.ink,
    displayColor: Palette.ink,
  );
  const pill = StadiumBorder();
  const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 14);
  final buttonText = text.labelLarge?.copyWith(fontWeight: FontWeight.w700);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: Palette.canvas,
    appBarTheme: AppBarTheme(
      backgroundColor: Palette.canvas,
      foregroundColor: Palette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: Palette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Palette.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: pill, padding: buttonPadding, textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        padding: buttonPadding,
        textStyle: buttonText,
        foregroundColor: Palette.ink,
        side: const BorderSide(color: Palette.border),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Palette.ink, textStyle: buttonText),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Palette.primary, width: 2),
      ),
    ),
    // Violet is kept for AI content, so a selected choice is black
    chipTheme: ChipThemeData(
      backgroundColor: Palette.surface,
      selectedColor: Palette.primary,
      checkmarkColor: Colors.white,
      side: const BorderSide(color: Palette.border),
      shape: const StadiumBorder(),
      // A plain style for unpicked chips and a second one for picked ones. A state-dependent
      // style came through with no colour, so unpicked labels were painted white on white.
      labelStyle: (text.labelLarge ?? const TextStyle()).copyWith(color: Palette.ink),
      secondaryLabelStyle: (text.labelLarge ?? const TextStyle()).copyWith(color: Colors.white),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: Palette.primary,
        selectedForegroundColor: Colors.white,
        side: const BorderSide(color: Palette.border),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Palette.surface,
      indicatorColor: Palette.canvas,
      // Without this the picked tab's icon is white on near white
      iconTheme: const WidgetStatePropertyAll(IconThemeData(color: Palette.ink)),
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
