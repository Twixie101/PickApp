import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pickapp/main.dart';
import 'package:pickapp/shared/providers/theme_mode_provider.dart';
import 'package:pickapp/shared/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();

    const appLinksChannel = MethodChannel('com.llfbandit.app_links/events');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(appLinksChannel, (MethodCall call) async {
      switch (call.method) {
        case 'listen':
        case 'cancel':
          return null;
        default:
          return null;
      }
    });

    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'test-publishable-key',
    );
  });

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