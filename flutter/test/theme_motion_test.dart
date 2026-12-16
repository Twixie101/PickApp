import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/theme/app_colors.dart';
import 'package:pickapp/shared/theme/app_theme.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';

double _contrastRatio(Color foreground, Color background) {
  double relativeLuminance(Color c) {
    double channel(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * channel(c.r) +
        0.7152 * channel(c.g) +
        0.0722 * channel(c.b);
  }

  final l1 = relativeLuminance(foreground);
  final l2 = relativeLuminance(background);
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'themes expose the forest and sage palette and bundled typography',
    (tester) async {
      expect(AppTheme.light.useMaterial3, isTrue);
      expect(AppColors.obsidianGreen, const Color(0xFF051F20));
      expect(AppColors.darkPine, const Color(0xFF0B2B26));
      expect(AppColors.evergreenSlate, const Color(0xFF163832));
      expect(AppColors.forestEmerald, const Color(0xFF235347));
      expect(AppColors.sageMint, const Color(0xFF8EB69B));
      expect(AppColors.paleHoneydew, const Color(0xFFDAF1DE));
      expect(AppTheme.light.colorScheme.primary, AppColors.forestEmerald);
      expect(AppTheme.light.scaffoldBackgroundColor, AppColors.lightBackground);
      expect(AppTheme.light.colorScheme.onSurface, AppColors.obsidianGreen);
      expect(AppTheme.dark.scaffoldBackgroundColor, AppColors.canvas);
      expect(AppTheme.dark.colorScheme.surface, AppColors.cardSurface);
      expect(
        AppTheme.dark.colorScheme.surfaceContainerHigh,
        AppColors.elevatedSurface,
      );
      expect(
        AppTheme.dark.colorScheme.outline,
        AppColors.evergreenSlate.withValues(alpha: 0.25),
      );
      expect(AppTheme.dark.colorScheme.primary, AppColors.forestEmerald);
      expect(AppTheme.dark.colorScheme.secondary, AppColors.sageMint);
      expect(AppTheme.dark.colorScheme.onPrimary, AppColors.paleHoneydew);
      expect(AppTheme.dark.colorScheme.onSurface, AppColors.primaryText);
      expect(AppTheme.dark.colorScheme.onSurfaceVariant, AppColors.mutedMint);
      expect(AppTheme.dark.scaffoldBackgroundColor, AppColors.obsidianGreen);
      expect(AppTheme.dark.colorScheme.surface, AppColors.darkPine);
      expect(
        AppTheme.dark.colorScheme.surfaceContainerHigh,
        AppColors.evergreenSlate,
      );
      expect(
        AppTheme.dark.chipTheme.backgroundColor,
        AppColors.elevatedSurface,
      );
      expect(AppTheme.dark.chipTheme.selectedColor, AppColors.deepEmerald);
      expect(
        AppTheme.dark.filledButtonTheme.style?.minimumSize?.resolve({})?.height,
        52,
      );
      expect(
        AppTheme.dark.bottomSheetTheme.modalBackgroundColor,
        AppColors.cardSurface,
      );
      expect(
        AppTheme.dark.navigationBarTheme.backgroundColor,
        AppColors.darkPine,
      );
      expect(
        (AppTheme.dark.inputDecorationTheme.focusedBorder as OutlineInputBorder)
            .borderSide
            .width,
        1.5,
      );
      expect(AppTheme.dark.textTheme.titleLarge?.fontFamily, contains('Sora'));
      expect(
        AppTheme.dark.textTheme.bodyMedium?.fontFamily,
        contains('Manrope'),
      );
      expect(AppTheme.dark.textTheme.titleLarge?.fontWeight, FontWeight.w600);
      expect(AppTheme.dark.textTheme.bodyMedium?.fontWeight, FontWeight.w400);
      expect(
        AppTheme.dark.textTheme.bodyMedium?.fontFamilyFallback,
        contains('sans-serif'),
      );
      expect(
        AppTheme.dark.filledButtonTheme.style?.textStyle
            ?.resolve({})
            ?.fontFamily,
        contains('Sora'),
      );
      expect(
        AppTheme.dark.filledButtonTheme.style?.textStyle
            ?.resolve({})
            ?.fontWeight,
        FontWeight.w700,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(body: Text('PickApp typography')),
        ),
      );
      await tester.runAsync(() => GoogleFonts.pendingFonts());
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('truck loader paints at the requested size and labels loading', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PickAppTruckLoader(message: 'Loading orders')),
      ),
    );

    expect(find.text('Loading orders'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('pickapp-truck-loader-paint'))),
      const Size(200, 100),
    );

    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'light and dark themes meet WCAG AA contrast and distinct surface tiers',
    (tester) async {
      expect(
        AppTheme.light.scaffoldBackgroundColor,
        isNot(AppTheme.light.colorScheme.surface),
      );
      expect(
        AppTheme.light.colorScheme.surface,
        isNot(AppTheme.light.colorScheme.surfaceContainerHigh),
      );
      expect(
        AppTheme.light.navigationBarTheme.backgroundColor,
        AppColors.lightSurface,
      );

      final selectedChipLabel =
          (AppTheme.light.chipTheme.labelStyle! as WidgetStateTextStyle)
              .resolve({WidgetState.selected});
      expect(selectedChipLabel.color, AppColors.paleHoneydew);
      expect(
        _contrastRatio(AppColors.paleHoneydew, AppColors.forestEmerald),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          AppTheme.light.colorScheme.onSurface,
          AppTheme.light.colorScheme.surface,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          AppTheme.light.colorScheme.onSurfaceVariant,
          AppTheme.light.colorScheme.surface,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          AppTheme.light.colorScheme.onErrorContainer,
          AppTheme.light.colorScheme.errorContainer,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          AppTheme.dark.colorScheme.onSurface,
          AppTheme.dark.colorScheme.surface,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          AppTheme.dark.colorScheme.onErrorContainer,
          AppTheme.dark.colorScheme.errorContainer,
        ),
        greaterThanOrEqualTo(4.5),
      );

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  AppErrorNotice(
                    error: const AppFailure(
                      code: 'test_error',
                      message: 'Could not reach PickApp.',
                    ),
                    onAction: () {},
                  ),
                  const PickAppTruckLoader(message: 'Loading'),
                ],
              ),
            ),
          ),
        );
        expect(find.text('Could not reach PickApp.'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
