import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pickapp/shared/theme/app_colors.dart';

abstract final class AppTheme {
  static const _fontFallback = <String>['sans-serif'];

  static final ThemeData light = _buildTheme(dark: false);
  static final ThemeData dark = _buildTheme(dark: true);

  static TextStyle? _sora(TextStyle? style, FontWeight weight, {Color? color}) {
    if (style == null) return null;
    return GoogleFonts.sora(
      textStyle: style,
      fontWeight: weight,
    ).copyWith(color: color, fontFamilyFallback: _fontFallback);
  }

  static TextStyle? _manrope(
    TextStyle? style,
    FontWeight weight, {
    Color? color,
  }) {
    if (style == null) return null;
    return GoogleFonts.manrope(
      textStyle: style,
      fontWeight: weight,
    ).copyWith(color: color, fontFamilyFallback: _fontFallback);
  }

  static TextTheme _buildTextTheme({
    required Brightness brightness,
    required Color primaryText,
  }) {
    final base = ThemeData(
      brightness: brightness,
      useMaterial3: true,
    ).textTheme;
    return TextTheme(
      displayLarge: _sora(
        base.displayLarge,
        FontWeight.w600,
        color: primaryText,
      ),
      displayMedium: _sora(
        base.displayMedium,
        FontWeight.w600,
        color: primaryText,
      ),
      displaySmall: _sora(
        base.displaySmall,
        FontWeight.w600,
        color: primaryText,
      ),
      headlineLarge: _sora(
        base.headlineLarge,
        FontWeight.w600,
        color: primaryText,
      ),
      headlineMedium: _sora(
        base.headlineMedium,
        FontWeight.w600,
        color: primaryText,
      ),
      headlineSmall: _sora(
        base.headlineSmall,
        FontWeight.w600,
        color: primaryText,
      ),
      titleLarge: _sora(base.titleLarge, FontWeight.w600, color: primaryText),
      titleMedium: _sora(base.titleMedium, FontWeight.w600, color: primaryText),
      titleSmall: _sora(base.titleSmall, FontWeight.w600, color: primaryText),
      bodyLarge: _manrope(base.bodyLarge, FontWeight.w400, color: primaryText),
      bodyMedium: _manrope(
        base.bodyMedium,
        FontWeight.w400,
        color: primaryText,
      ),
      bodySmall: _manrope(base.bodySmall, FontWeight.w400, color: primaryText),
      labelLarge: _manrope(
        base.labelLarge,
        FontWeight.w600,
        color: primaryText,
      ),
      labelMedium: _manrope(
        base.labelMedium,
        FontWeight.w500,
        color: primaryText,
      ),
      labelSmall: _manrope(
        base.labelSmall,
        FontWeight.w500,
        color: primaryText,
      ),
    );
  }

  static TextStyle _buttonTextStyle(FontWeight weight) => GoogleFonts.sora(
    fontSize: 14,
    fontWeight: weight,
  ).copyWith(fontFamilyFallback: _fontFallback);

  static ThemeData _buildTheme({required bool dark}) {
    final background = dark
        ? AppColors.darkBackground
        : AppColors.lightBackground;
    final surface = dark ? AppColors.darkSurface : AppColors.lightSurface;
    final elevatedSurface = dark
        ? AppColors.darkElevatedSurface
        : AppColors.lightElevatedSurface;
    final primaryText = dark ? AppColors.darkInk : AppColors.lightInk;
    final secondaryText = dark ? AppColors.darkCaption : AppColors.lightCaption;
    final border = dark ? AppColors.darkBorder : AppColors.lightBorder;
    final brightness = dark ? Brightness.dark : Brightness.light;
    final textTheme = _buildTextTheme(
      brightness: brightness,
      primaryText: primaryText,
    );
    final colorScheme =
        (dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
          primary: AppColors.primaryEmerald,
          onPrimary: AppColors.darkButtonText,
          secondary: AppColors.warmAmber,
          onSecondary: AppColors.darkButtonText,
          surface: surface,
          surfaceContainerLowest: background,
          surfaceContainerLow: surface,
          surfaceContainer: surface,
          surfaceContainerHigh: elevatedSurface,
          surfaceContainerHighest: elevatedSurface,
          onSurface: primaryText,
          onSurfaceVariant: secondaryText,
          error: dark ? AppColors.darkError : AppColors.lightError,
          onError: dark ? AppColors.canvas : AppColors.primaryText,
          primaryContainer: dark
              ? AppColors.elevatedSurface
              : AppColors.lightPrimaryContainer,
          onPrimaryContainer: dark
              ? AppColors.primaryText
              : AppColors.deepEmerald,
          secondaryContainer: dark
              ? AppColors.darkSecondaryContainer
              : AppColors.lightSecondaryContainer,
          onSecondaryContainer: dark
              ? AppColors.primaryText
              : AppColors.deepEmerald,
          outline: border,
          outlineVariant: dark
              ? AppColors.darkOutlineVariant
              : AppColors.lightOutlineVariant,
        );

    return ThemeData(brightness: brightness, useMaterial3: true).copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      dividerColor: border,
      textTheme: textTheme,
      hintColor: secondaryText,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: primaryText,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? AppColors.darkInput : AppColors.lightInput,
        hintStyle: textTheme.bodyMedium?.copyWith(color: secondaryText),
        labelStyle: textTheme.bodyMedium?.copyWith(color: secondaryText),
        floatingLabelStyle: textTheme.bodyMedium?.copyWith(
          color: AppColors.primaryEmerald,
          fontWeight: FontWeight.w500,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          foregroundColor: AppColors.darkButtonText,
          backgroundColor: AppColors.primaryEmerald,
          disabledForegroundColor: secondaryText,
          disabledBackgroundColor: elevatedSurface,
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: _buttonTextStyle(FontWeight.w700),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          foregroundColor: AppColors.darkButtonText,
          backgroundColor: AppColors.primaryEmerald,
          disabledForegroundColor: secondaryText,
          disabledBackgroundColor: elevatedSurface,
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: _buttonTextStyle(FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryText,
          backgroundColor: elevatedSurface,
          disabledForegroundColor: secondaryText,
          disabledBackgroundColor: surface,
          minimumSize: const Size.fromHeight(52),
          textStyle: _buttonTextStyle(FontWeight.w600),
          side: BorderSide(color: border, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: dark ? AppColors.accent : AppColors.primaryEmerald,
          textStyle: _buttonTextStyle(FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: elevatedSurface,
        selectedColor: dark
            ? AppColors.deepEmerald
            : AppColors.lightPrimaryContainer,
        disabledColor: surface,
        labelStyle: textTheme.labelLarge,
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(
          color: dark ? AppColors.canvas : AppColors.deepEmerald,
        ),
        checkmarkColor: dark ? AppColors.primaryText : AppColors.deepEmerald,
        side: BorderSide(color: border, width: 1),
        shape: const StadiumBorder(),
      ),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(elevatedSurface),
        elevation: const WidgetStatePropertyAll(0),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(BorderSide(color: border)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        textStyle: WidgetStatePropertyAll(textTheme.bodyLarge),
        hintStyle: WidgetStatePropertyAll(
          textTheme.bodyMedium?.copyWith(color: secondaryText),
        ),
        constraints: const BoxConstraints(minHeight: 56),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: elevatedSurface,
        contentTextStyle: textTheme.bodyMedium,
        actionTextColor: dark ? AppColors.accent : AppColors.primaryEmerald,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: border),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: dark ? AppColors.accent : AppColors.primaryEmerald,
        linearTrackColor: border,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primaryEmerald,
        foregroundColor: AppColors.darkButtonText,
        disabledElevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: elevatedSurface,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall!.copyWith(
            color: selected ? AppColors.accent : secondaryText,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? AppColors.accent : secondaryText,
          );
        }),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(elevatedSurface),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: EditorialPageTransitionsBuilder(),
          TargetPlatform.iOS: EditorialPageTransitionsBuilder(),
          TargetPlatform.linux: EditorialPageTransitionsBuilder(),
          TargetPlatform.macOS: EditorialPageTransitionsBuilder(),
          TargetPlatform.windows: EditorialPageTransitionsBuilder(),
        },
      ),
    );
  }
}

class EditorialPageTransitionsBuilder extends PageTransitionsBuilder {
  const EditorialPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final entrance = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final exit = Tween<double>(begin: 1, end: 0.96).animate(
      CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeInOutCubic),
    );
    final slide = Tween<Offset>(
      begin: const Offset(0.035, 0),
      end: Offset.zero,
    ).animate(entrance);

    return FadeTransition(
      opacity: entrance,
      child: SlideTransition(
        position: slide,
        child: FadeTransition(opacity: exit, child: child),
      ),
    );
  }
}
