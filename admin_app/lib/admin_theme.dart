import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class AdminColors {
  static const canvas = Color(0xFF051F20);
  static const card = Color(0xFF0B2B26);
  static const elevated = Color(0xFF163832);
  static const border = Color(0xFF235347);
  static const accent = Color(0xFF8EB69B);
  static const text = Color(0xFFDAF1DE);
  static const error = Color(0xFFFFB8C2);
  static const warning = Color(0xFFF6C453);
}

abstract final class AdminTheme {
  static ThemeData get dark {
    final base = ThemeData.dark(useMaterial3: true);
    final textTheme = base.textTheme.copyWith(
      displayLarge: GoogleFonts.sora(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        color: AdminColors.text,
      ),
      headlineMedium: GoogleFonts.sora(
        fontSize: 24,
        fontWeight: FontWeight.w600,
        color: AdminColors.text,
      ),
      headlineSmall: GoogleFonts.sora(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: AdminColors.text,
      ),
      titleLarge: GoogleFonts.sora(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: AdminColors.text,
      ),
      titleMedium: GoogleFonts.sora(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AdminColors.text,
      ),
      bodyLarge: GoogleFonts.manrope(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: AdminColors.text,
      ),
      bodyMedium: GoogleFonts.manrope(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: AdminColors.text,
      ),
      bodySmall: GoogleFonts.manrope(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: AdminColors.accent,
      ),
      labelLarge: GoogleFonts.manrope(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: AdminColors.text,
      ),
      labelMedium: GoogleFonts.manrope(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: AdminColors.accent,
      ),
    );
    final colors = base.colorScheme.copyWith(
      primary: AdminColors.accent,
      onPrimary: AdminColors.canvas,
      secondary: AdminColors.accent,
      onSecondary: AdminColors.canvas,
      surface: AdminColors.card,
      onSurface: AdminColors.text,
      onSurfaceVariant: AdminColors.accent,
      error: AdminColors.error,
      onError: AdminColors.canvas,
      outline: AdminColors.border,
      outlineVariant: AdminColors.border,
      surfaceContainerLowest: AdminColors.canvas,
      surfaceContainerLow: AdminColors.card,
      surfaceContainer: AdminColors.card,
      surfaceContainerHigh: AdminColors.elevated,
      surfaceContainerHighest: AdminColors.elevated,
    );

    return base.copyWith(
      colorScheme: colors,
      scaffoldBackgroundColor: AdminColors.canvas,
      canvasColor: AdminColors.card,
      dividerColor: AdminColors.border,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: AdminColors.canvas,
        foregroundColor: AdminColors.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: AdminColors.card,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AdminColors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AdminColors.elevated,
        hintStyle: textTheme.bodyMedium?.copyWith(color: AdminColors.accent),
        labelStyle: textTheme.bodyMedium?.copyWith(color: AdminColors.accent),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AdminColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AdminColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AdminColors.accent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          foregroundColor: AdminColors.canvas,
          backgroundColor: AdminColors.accent,
          disabledForegroundColor: AdminColors.accent,
          disabledBackgroundColor: AdminColors.elevated,
          textStyle: GoogleFonts.sora(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          foregroundColor: AdminColors.text,
          side: const BorderSide(color: AdminColors.border),
          textStyle: GoogleFonts.manrope(fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: AdminColors.elevated,
        selectedColor: AdminColors.accent,
        side: const BorderSide(color: AdminColors.border),
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: AdminColors.canvas,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: AdminColors.card,
        selectedItemColor: AdminColors.accent,
        unselectedItemColor: AdminColors.accent,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AdminColors.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AdminColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AdminColors.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AdminColors.elevated,
        contentTextStyle: textTheme.bodyMedium,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
