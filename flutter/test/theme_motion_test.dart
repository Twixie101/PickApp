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
    'themes expose the emerald night palette and bundled typography',
    (tester) async {
      expect(AppTheme.light.colorScheme.primary, AppColors.primaryEmerald);
      expect(AppTheme.light.scaffoldBackgroundColor, AppColors.lightBackground);
      expect(AppTheme.dark.scaffoldBackgroundColor, AppColors.canvas);
      expect(AppTheme.dark.colorScheme.surface, AppColors.cardSurface);
      expect(
        AppTheme.dark.colorScheme.surfaceContainerHigh,
        AppColors.elevatedSurface,
      );
      expect(AppTheme.dark.colorScheme.outline, AppColors.border);
      expect(AppTheme.dark.colorScheme.primary, const Color(0xFF10B981));
      expect(AppTheme.dark.colorScheme.secondary, const Color(0xFFF59E0B));
      expect(AppTheme.dark.colorScheme.onPrimary, const Color(0xFF05110C));
      expect(AppTheme.dark.colorScheme.onSurface, AppColors.primaryText);
      expect(AppTheme.dark.colorScheme.onSurfaceVariant, AppColors.mutedMint);
      expect(AppTheme.dark.scaffoldBackgroundColor, const Color(0xFF07110E));
      expect(AppTheme.dark.colorScheme.surface, const Color(0xFF0D1C17));
      expect(
        AppTheme.dark.colorScheme.surfaceContainerHigh,
        const Color(0xFF142922),
      );
      expect(
        AppTheme.dark.chipTheme.backgroundColor,
        AppColors.elevatedSurface,
      );
      expect(AppTheme.dark.chipTheme.selectedColor, AppColors.deepEmerald);
      expect(
        AppTheme.dark.filledButtonTheme.style?.minimumSize?.resolve({})?.height,
        56,
      );
      expect(
        AppTheme.dark.bottomSheetTheme.modalBackgroundColor,
        AppColors.cardSurface,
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
