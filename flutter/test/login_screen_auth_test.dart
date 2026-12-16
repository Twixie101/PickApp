import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/auth/screens/login_screen.dart';
import 'package:pickapp/features/screens/app.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(super.ref, {required this.onGoogleSignIn});

  final Future<bool> Function(_FakeAuthNotifier notifier) onGoogleSignIn;

  void setAuthState(AsyncValue<UserProfile?> nextState) {
    state = nextState;
  }

  @override
  Future<bool> signInWithGoogle() => onGoogleSignIn(this);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();

    const appLinksChannel = MethodChannel('com.llfbandit.app_links/events');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(appLinksChannel, (MethodCall call) async {
      return null;
    });

    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'test-publishable-key',
    );
  });

  testWidgets(
    'App keeps LoginScreen mounted and surfaces SnackBar and AppErrorNotice when Google Sign-In fails',
    (WidgetTester tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;

      const failure = AppFailure(
        code: 'google_sign_in_developer_config',
        message:
            'Google Sign-In OAuth configuration mismatch (check Android package name, SHA-1 fingerprint, and Web Client ID).',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                ref,
                onGoogleSignIn: (notifier) async {
                  notifier.setAuthState(const AsyncLoading());
                  await Future<void>.delayed(const Duration(milliseconds: 10));
                  notifier.setAuthState(
                    AsyncError(failure, StackTrace.current),
                  );
                  return false;
                },
              ),
            ),
          ],
          child: const MaterialApp(home: App()),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Signing in with Google...'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(AppErrorNotice), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.textContaining('google_sign_in_developer_config'),
        findsOneWidget,
      );
    },
  );
}
