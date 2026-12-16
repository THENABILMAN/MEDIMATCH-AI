import 'package:material_ui/material_ui.dart';

/// The same palette as web/src/styles/tokens.css.
class Palette {
  static const ink = Color(0xFF14173F);
  static const muted = Color(0xFF50557F);
  static const surface = Color(0xFFFFFFFF);
  static const canvas = Color(0xFFF1F2FB);
  static const border = Color(0xFFD6D9F0);
  static const controlBorder = Color(0xFF6A70A6);

  /// Indigo cloth: selection, links and the stitched panels
  static const primary = Color(0xFF232C9C);
  static const deep = Color(0xFF181E70);
  static const primaryTint = Color(0xFFE7E9FC);

  /// Gold thread: the main action on a screen. Its text is always ink, never white
  static const action = Color(0xFFFFB21A);
  static const actionEdge = Color(0xFFC47F00);

  /// Decoration only, never text
  static const rose = Color(0xFFFF6A9A);
  static const thread = Color(0xFF9AA3FF);

  static const ai = Color(0xFF7A2E8E);
  static const aiTint = Color(0xFFF7ECF9);
  static const danger = Color(0xFFC92A2A);
  static const dangerEdge = Color(0xFF9C1C1C);
  static const dangerTint = Color(0xFFFDECEC);
  static const warning = Color(0xFF855000);
  static const warningTint = Color(0xFFFFF3DC);
  static const success = Color(0xFF0A7549);
  static const successTint = Color(0xFFE2F5EC);
}

/// Titles in the wide cut of Anek.
class Headings {
  static const _base = TextStyle(
    fontFamily: 'Anek Display',
    fontFamilyFallback: ['Anek Bangla'],
    fontWeight: FontWeight.w800,
    color: Palette.ink,
    letterSpacing: -0.3,
  );
  static final hero = _base.copyWith(fontSize: 36, height: 1.08, letterSpacing: -0.8);
  static final large = _base.copyWith(fontSize: 27, height: 1.12);
  static final medium = _base.copyWith(fontSize: 21, height: 1.2);
  static final small = _base.copyWith(fontSize: 18, height: 1.25, fontWeight: FontWeight.w700);
}

const _radius = 14.0;
const _shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(_radius)));

/// A button with a solid lower edge, like a patch sewn on. The edge goes when it is pressed.
ButtonStyle _raised(Color face, Color edge, Color text) => ButtonStyle(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? Palette.muted : text,
      ),
      backgroundBuilder: (context, states, child) {
        final off = states.contains(WidgetState.disabled);
        final flat = off || states.contains(WidgetState.pressed);
        return DecoratedBox(
          decoration: BoxDecoration(
            color: off ? Palette.border : (flat ? face : edge),
            borderRadius: BorderRadius.circular(_radius),
          ),
          child: Stack(fit: StackFit.passthrough, children: [
            if (!flat)
              Positioned.fill(
                bottom: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: face, borderRadius: BorderRadius.circular(_radius)),
                ),
              ),
            ?child,
          ]),
        );
      },
    );

/// For something that cannot be undone, and for calling 999.
final dangerButton = _raised(Palette.danger, Palette.dangerEdge, Colors.white);

/// An outlined button lying on indigo cloth.
final onClothButton = OutlinedButton.styleFrom(
  foregroundColor: Colors.white,
  side: const BorderSide(color: Palette.thread, width: 1.5),
);

ThemeData buildTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: Palette.primary,
    onPrimary: Colors.white,
    primaryContainer: Palette.primaryTint,
    onPrimaryContainer: Palette.ink,
    secondary: Palette.ai,
    onSecondary: Colors.white,
    secondaryContainer: Palette.primaryTint,
    onSecondaryContainer: Palette.primary,
    error: Palette.danger,
    onError: Colors.white,
    surface: Palette.surface,
    onSurface: Palette.ink,
    onSurfaceVariant: Palette.muted,
    surfaceTint: Colors.transparent,
    surfaceContainerHighest: Palette.primaryTint,
    outline: Palette.controlBorder,
    outlineVariant: Palette.border,
  );
  // Anek draws small for its size, so the body text is a step larger than usual
  final plain = Typography.material2021().black.apply(
        fontFamily: 'Anek Latin',
        fontFamilyFallback: const ['Anek Bangla'],
        bodyColor: Palette.ink,
        displayColor: Palette.ink,
      );
  final text = plain.copyWith(
    headlineMedium: Headings.large,
    headlineSmall: Headings.large,
    titleLarge: Headings.medium,
    titleMedium: Headings.small,
    titleSmall: plain.titleSmall?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
    bodyLarge: plain.bodyLarge?.copyWith(fontSize: 17, height: 1.4, letterSpacing: 0),
    bodyMedium: plain.bodyMedium?.copyWith(fontSize: 16, height: 1.4, letterSpacing: 0),
    bodySmall: plain.bodySmall?.copyWith(fontSize: 14, height: 1.35, letterSpacing: 0),
    labelLarge: plain.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0),
    labelMedium: plain.labelMedium?.copyWith(fontSize: 13, letterSpacing: 0),
    labelSmall: plain.labelSmall?.copyWith(fontSize: 12, letterSpacing: 0),
  );
  const buttonPadding = EdgeInsets.symmetric(horizontal: 18, vertical: 14);

  OutlineInputBorder field(Color colour, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(_radius),
        borderSide: BorderSide(color: colour, width: width),
      );

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Anek Latin',
    fontFamilyFallback: const ['Anek Bangla'],
    colorScheme: scheme,
    textTheme: text,
    scaffoldBackgroundColor: Palette.canvas,
    dividerTheme: const DividerThemeData(color: Palette.border),
    appBarTheme: AppBarTheme(
      backgroundColor: Palette.canvas,
      foregroundColor: Palette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: Headings.medium,
    ),
    cardTheme: CardThemeData(
      color: Palette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Palette.border),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: Palette.primary,
      titleTextStyle: text.bodyLarge,
      subtitleTextStyle: text.bodyMedium?.copyWith(color: Palette.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: _shape, padding: buttonPadding, textStyle: text.labelLarge)
          .merge(_raised(Palette.action, Palette.actionEdge, Palette.ink)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: _shape,
        padding: buttonPadding,
        textStyle: text.labelLarge,
        foregroundColor: Palette.ink,
        side: const BorderSide(color: Palette.controlBorder),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: _shape, foregroundColor: Palette.primary, textStyle: text.labelLarge),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Palette.action,
      foregroundColor: Palette.ink,
      elevation: 2,
      shape: _shape,
      extendedTextStyle: text.labelLarge,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.surface,
      hintStyle: const TextStyle(color: Palette.muted),
      labelStyle: const TextStyle(color: Palette.muted),
      prefixIconColor: Palette.muted,
      suffixIconColor: Palette.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: field(Palette.controlBorder),
      enabledBorder: field(Palette.controlBorder),
      focusedBorder: field(Palette.primary, 2),
      errorBorder: field(Palette.danger),
      focusedErrorBorder: field(Palette.danger, 2),
    ),
    // Violet is kept for AI content, so a selected choice is indigo
    chipTheme: ChipThemeData(
      backgroundColor: Palette.surface,
      selectedColor: Palette.primary,
      checkmarkColor: Colors.white,
      side: const BorderSide(color: Palette.controlBorder),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      // A plain style for unpicked chips and a second one for picked ones. A state-dependent
      // style came through with no colour, so unpicked labels were painted white on white.
      labelStyle: (text.labelLarge ?? const TextStyle()).copyWith(color: Palette.ink, fontWeight: FontWeight.w600),
      secondaryLabelStyle:
          (text.labelLarge ?? const TextStyle()).copyWith(color: Colors.white, fontWeight: FontWeight.w600),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: _shape,
        selectedBackgroundColor: Palette.primary,
        selectedForegroundColor: Colors.white,
        side: const BorderSide(color: Palette.controlBorder),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Palette.surface,
      elevation: 0,
      indicatorColor: Palette.primary,
      indicatorShape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(color: states.contains(WidgetState.selected) ? Colors.white : Palette.muted),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? Palette.primary : Palette.muted,
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.surface,
      titleTextStyle: Headings.medium,
      contentTextStyle: text.bodyMedium,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Palette.surface),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Palette.ink,
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
      shape: _shape,
    ),
  );
}
