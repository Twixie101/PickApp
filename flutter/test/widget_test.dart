import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pickapp/main.dart';
import 'package:pickapp/shared/providers/theme_mode_provider.dart';
import 'package:pickapp/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('PickApp can be constructed', (WidgetTester tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    expect(
      AppTheme.light.textTheme.bodyMedium?.fontFamily,
      contains('Manrope'),
    );
    expect(AppTheme.dark.textTheme.titleLarge?.fontFamily, contains('Sora'));
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();

    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
        child: const PickApp(),
      ),
    );

    expect(find.byType(PickApp), findsOneWidget);
  });
}
