import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pickapp/shared/theme/app_colors.dart';
import 'package:pickapp/shared/theme/app_theme.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';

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
}
