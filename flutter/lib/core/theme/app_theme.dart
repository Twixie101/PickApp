import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';

abstract final class AppTheme {
  static const _fontFallback = <String>['sans-serif'];

  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 16;
  static const double radiusXl = 20;

  static final ThemeData light = _buildTheme(dark: false);
  static final ThemeData dark = _buildTheme(dark: true);

  static TextStyle? _sora(
    TextStyle? style,
    FontWeight weight, {
    Color? color,
    double? height,
  }) {
    if (style == null) return null;
    return GoogleFonts.sora(
      textStyle: style,
      fontWeight: weight,
    ).copyWith(color: color, height: height, fontFamilyFallback: _fontFallback);
  }

  static TextStyle? _manrope(
    TextStyle? style,
    FontWeight weight, {
    Color? color,
    double? height,
  }) {
    if (style == null) return null;
    return GoogleFonts.manrope(
      textStyle: style,
      fontWeight: weight,
    ).copyWith(color: color, height: height, fontFamilyFallback: _fontFallback);
  }

  static TextTheme _buildTextTheme({
    required Brightness brightness,
    required Color primaryText,
    required Color secondaryText,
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
        height: 1.25,
      ),
      titleLarge: _sora(
        base.titleLarge,
        FontWeight.w600,
        color: primaryText,
        height: 1.25,
      ),
      titleMedium: _sora(
        base.titleMedium,
        FontWeight.w600,
        color: primaryText,
        height: 1.3,
      ),
      titleSmall: _sora(
        base.titleSmall,
        FontWeight.w600,
        color: primaryText,
        height: 1.3,
      ),
      bodyLarge: _manrope(
        base.bodyLarge,
        FontWeight.w400,
        color: primaryText,
        height: 1.45,
      ),
      bodyMedium: _manrope(
        base.bodyMedium,
        FontWeight.w400,
        color: primaryText,
        height: 1.45,
      ),
      bodySmall: _manrope(
        base.bodySmall,
        FontWeight.w400,
        color: secondaryText,
        height: 1.4,
      ),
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
        color: secondaryText,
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
    const primaryColor = AppColors.forestEmerald;
    const onPrimaryColor = AppColors.paleHoneydew;
    final accentColor = dark ? AppColors.sageMint : AppColors.forestEmerald;
    final borderSubtle = dark
        ? border.withValues(alpha: 0.25)
        : border.withValues(alpha: 0.85);
    final outlineSubtle = dark
        ? AppColors.sageMint.withValues(alpha: 0.18)
        : AppColors.lightOutlineVariant;
    final textTheme = _buildTextTheme(
      brightness: brightness,
      primaryText: primaryText,
      secondaryText: secondaryText,
    );
    final colorScheme =
        (dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
          primary: primaryColor,
          onPrimary: onPrimaryColor,
          primaryFixed: AppColors.forestEmerald,
          primaryFixedDim: AppColors.forestEmerald,
          onPrimaryFixed: AppColors.paleHoneydew,
          onPrimaryFixedVariant: AppColors.paleHoneydew,
          secondary: dark ? AppColors.sageMint : AppColors.forestEmerald,
          onSecondary: dark ? AppColors.obsidianGreen : AppColors.paleHoneydew,
          secondaryFixed: AppColors.sageMint,
          secondaryFixedDim: AppColors.sageMint,
          onSecondaryFixed: AppColors.obsidianGreen,
          onSecondaryFixedVariant: AppColors.obsidianGreen,
          surface: surface,
          surfaceDim: dark
              ? AppColors.obsidianGreen
              : AppColors.lightElevatedSurface,
          surfaceBright: dark
              ? AppColors.evergreenSlate
              : AppColors.lightSurface,
          surfaceContainerLowest: background,
          surfaceContainerLow: surface,
          surfaceContainer: surface,
          surfaceContainerHigh: elevatedSurface,
          surfaceContainerHighest: elevatedSurface,
          onSurface: primaryText,
          onSurfaceVariant: secondaryText,
          error: dark ? AppColors.darkError : AppColors.lightError,
          onError: dark ? AppColors.darkErrorContainer : AppColors.lightSurface,
          errorContainer: dark
              ? AppColors.darkErrorContainer
              : AppColors.lightErrorContainer,
          onErrorContainer: dark
              ? AppColors.darkOnErrorContainer
              : AppColors.lightOnErrorContainer,
          primaryContainer: dark
              ? AppColors.evergreenSlate
              : AppColors.lightPrimaryContainer,
          onPrimaryContainer: dark
              ? AppColors.paleHoneydew
              : AppColors.obsidianGreen,
          secondaryContainer: dark
              ? AppColors.evergreenSlate
              : AppColors.lightSecondaryContainer,
          onSecondaryContainer: dark
              ? AppColors.paleHoneydew
              : AppColors.obsidianGreen,
          outline: borderSubtle,
          outlineVariant: outlineSubtle,
          tertiary: dark ? AppColors.sageMint : AppColors.forestEmerald,
          onTertiary: dark ? AppColors.obsidianGreen : AppColors.paleHoneydew,
          tertiaryFixed: AppColors.forestEmerald,
          tertiaryFixedDim: AppColors.forestEmerald,
          onTertiaryFixed: AppColors.paleHoneydew,
          onTertiaryFixedVariant: AppColors.paleHoneydew,
          tertiaryContainer: dark
              ? AppColors.evergreenSlate
              : AppColors.lightSecondaryContainer,
          onTertiaryContainer: dark
              ? AppColors.paleHoneydew
              : AppColors.obsidianGreen,
          shadow: AppColors.obsidianGreen,
          scrim: AppColors.obsidianGreen,
          inverseSurface: dark ? AppColors.evergreenSlate : AppColors.darkPine,
          onInverseSurface: AppColors.paleHoneydew,
          inversePrimary: AppColors.sageMint,
          surfaceTint: Colors.transparent,
        );

    final baseTheme = dark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true);
    return baseTheme.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      dividerColor: borderSubtle,
      textTheme: textTheme,
      hintColor: secondaryText,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: primaryText,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: dark ? 0 : 1,
        shadowColor: AppColors.obsidianGreen.withValues(alpha: 0.08),
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: accentColor,
        unselectedLabelColor: secondaryText,
        indicatorColor: accentColor,
        dividerColor: borderSubtle,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.labelMedium,
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: AppColors.obsidianGreen.withValues(alpha: 0.08),
        elevation: dark ? 0 : 0.75,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: BorderSide(
            color: dark
                ? AppColors.sageMint.withValues(alpha: 0.14)
                : borderSubtle,
            width: 1,
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        iconColor: secondaryText,
        titleTextStyle: textTheme.titleSmall,
        subtitleTextStyle: textTheme.bodySmall,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? AppColors.darkInput : AppColors.lightInput,
        hintStyle: textTheme.bodyMedium?.copyWith(color: secondaryText),
        labelStyle: textTheme.bodyMedium?.copyWith(color: secondaryText),
        floatingLabelStyle: textTheme.bodyMedium?.copyWith(
          color: accentColor,
          fontWeight: FontWeight.w600,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(
            color: dark
                ? AppColors.sageMint.withValues(alpha: 0.24)
                : borderSubtle,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: accentColor, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          foregroundColor: onPrimaryColor,
          backgroundColor: primaryColor,
          disabledForegroundColor: secondaryText.withValues(alpha: 0.65),
          disabledBackgroundColor: elevatedSurface,
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          textStyle: _buttonTextStyle(FontWeight.w700),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          foregroundColor: onPrimaryColor,
          backgroundColor: primaryColor,
          disabledForegroundColor: secondaryText.withValues(alpha: 0.65),
          disabledBackgroundColor: elevatedSurface,
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          textStyle: _buttonTextStyle(FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryText,
          backgroundColor: dark ? elevatedSurface : surface,
          disabledForegroundColor: secondaryText.withValues(alpha: 0.65),
          disabledBackgroundColor: surface,
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          textStyle: _buttonTextStyle(FontWeight.w600),
          side: BorderSide(
            color: dark
                ? AppColors.sageMint.withValues(alpha: 0.25)
                : borderSubtle,
            width: 1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentColor,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: _buttonTextStyle(FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: elevatedSurface,
        selectedColor: AppColors.forestEmerald,
        disabledColor: surface,
        labelStyle: WidgetStateTextStyle.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return textTheme.labelLarge!.copyWith(
            color: isSelected ? AppColors.paleHoneydew : primaryText,
          );
        }),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(
          color: AppColors.paleHoneydew,
        ),
        checkmarkColor: AppColors.paleHoneydew,
        side: BorderSide(
          color: dark
              ? AppColors.sageMint.withValues(alpha: 0.16)
              : borderSubtle,
          width: 1,
        ),
        shape: const StadiumBorder(),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return dark ? AppColors.obsidianGreen : AppColors.paleHoneydew;
          }
          return secondaryText;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return accentColor;
          }
          return elevatedSurface;
        }),
      ),
      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(
          dark ? elevatedSurface : surface,
        ),
        elevation: WidgetStatePropertyAll(dark ? 0 : 0.75),
        shadowColor: WidgetStatePropertyAll(
          AppColors.obsidianGreen.withValues(alpha: 0.08),
        ),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(
          BorderSide(
            color: dark
                ? AppColors.sageMint.withValues(alpha: 0.16)
                : borderSubtle,
          ),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusLg)),
        ),
        textStyle: WidgetStatePropertyAll(textTheme.bodyLarge),
        hintStyle: WidgetStatePropertyAll(
          textTheme.bodyMedium?.copyWith(color: secondaryText),
        ),
        constraints: const BoxConstraints(minHeight: 52),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: secondaryText.withValues(alpha: 0.45),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusXl)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: BorderSide(
            color: dark
                ? AppColors.sageMint.withValues(alpha: 0.18)
                : borderSubtle,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colorScheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: colorScheme.onInverseSurface,
        ),
        actionTextColor: AppColors.sageMint,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: outlineSubtle,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accentColor,
        linearTrackColor: border.withValues(alpha: 0.25),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryColor,
        foregroundColor: onPrimaryColor,
        elevation: 2,
        disabledElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? AppColors.darkPine : surface,
        indicatorColor: dark
            ? AppColors.evergreenSlate
            : AppColors.lightPrimaryContainer,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall!.copyWith(
            color: selected ? accentColor : primaryText.withValues(alpha: 0.72),
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? accentColor : primaryText.withValues(alpha: 0.72),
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
