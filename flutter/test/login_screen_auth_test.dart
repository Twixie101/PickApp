import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pickapp/core/theme/app_theme.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/auth/screens/login_screen.dart';
import 'package:pickapp/features/auth/services/signup_draft_store.dart';
import 'package:pickapp/features/customer/widgets/product_variant_options.dart';
import 'package:pickapp/features/screens/app.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(super.ref, {this.onGoogleSignIn, this.onSignIn});

  final Future<bool> Function(_FakeAuthNotifier notifier)? onGoogleSignIn;
  final Future<void> Function(
    _FakeAuthNotifier notifier,
    String email,
    String password,
  )?
  onSignIn;

  void setAuthState(AsyncValue<UserProfile?> nextState) {
    state = nextState;
  }

  @override
  Future<bool> signInWithGoogle() async {
    if (onGoogleSignIn != null) {
      return onGoogleSignIn!(this);
    }
    return false;
  }

  @override
  Future<void> signIn(String email, String password) async {
    if (onSignIn != null) {
      await onSignIn!(this, email, password);
    }
  }
}

class _MemoryDraftStorage implements SignupDraftStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;

    const appLinksChannel = MethodChannel('com.llfbandit.app_links/events');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(appLinksChannel, (MethodCall call) async {
          return null;
        });

    const systemChannel = BasicMessageChannel<dynamic>(
      'flutter/system',
      JSONMessageCodec(),
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(systemChannel.name, (dynamic message) async {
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
      const failure = AppFailure(
        code: 'google_sign_in_developer_config',
        message:
            'Google Sign-In OAuth configuration mismatch (check Android package name, SHA-1 fingerprint, and Web Client ID).',
      );

      addTearDown(() async {
        await tester.pump();
      });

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
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: const App(),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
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

      ScaffoldMessenger.of(
        tester.element(find.byType(LoginScreen)),
      ).clearSnackBars();
      await tester.pump();
    },
  );

  testWidgets(
    'LoginScreen remains scrollable without overflow under keyboard insets and large text scale in dark theme',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 520);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => _FakeAuthNotifier(ref)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 520),
                viewInsets: EdgeInsets.only(bottom: 220),
                textScaler: TextScaler.linear(1.3),
              ),
              child: LoginScreen(
                draftStore: SignupDraftStore(storage: _MemoryDraftStorage()),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView).first,
      );
      expect(
        scrollView.keyboardDismissBehavior,
        ScrollViewKeyboardDismissBehavior.onDrag,
      );

      await tester.ensureVisible(find.text('Join now'));
      await tester.tap(find.text('Join now'));
      await tester.pumpAndSettle();

      final ageCheckbox = find.text(
        'I confirm that I am at least 18 years old.',
      );
      await tester.ensureVisible(ageCheckbox);
      await tester.pumpAndSettle();
      await tester.tap(ageCheckbox);
      await tester.pump();

      await tester.ensureVisible(
        find.textContaining("PickApp's Terms of Service"),
      );
      await tester.ensureVisible(find.text('Agree & Join'));
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'LoginScreen preserves draft and form inputs across mode toggles and auth errors, clears stale errors on edit, and prevents duplicate submits',
    (WidgetTester tester) async {
      final storage = _MemoryDraftStorage();
      final draftStore = SignupDraftStore(storage: storage);
      await draftStore.save(
        email: 'takondwa@example.com',
        fullName: 'Takondwa Zulu',
        phone: '+260971112233',
        role: 'rider',
      );

      var googleAttempts = 0;
      final googleCompleter = Completer<bool>();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                ref,
                onGoogleSignIn: (notifier) async {
                  googleAttempts++;
                  notifier.setAuthState(const AsyncLoading());
                  return googleCompleter.future;
                },
                onSignIn: (notifier, email, password) async {
                  notifier.setAuthState(const AsyncLoading());
                  await Future<void>.delayed(const Duration(milliseconds: 10));
                  notifier.setAuthState(
                    AsyncError(
                      const AppFailure(
                        code: 'auth_invalid_credentials',
                        message:
                            'Incorrect email or password. Please try again.',
                      ),
                      StackTrace.current,
                    ),
                  );
                },
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: LoginScreen(draftStore: draftStore),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('takondwa@example.com'), findsOneWidget);
      expect(find.text('Takondwa Zulu'), findsOneWidget);
      expect(find.text('+260971112233'), findsOneWidget);
      expect(find.text('Rider'), findsOneWidget);
      expect(find.text('Agree & Join'), findsOneWidget);

      final passwordField = find.widgetWithText(TextFormField, 'Password');
      await tester.enterText(passwordField, 'supersecret1');
      await tester.pump(const Duration(milliseconds: 450));

      await tester.ensureVisible(find.text('Sign in'));
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.text('takondwa@example.com'), findsOneWidget);
      expect(find.text('supersecret1'), findsOneWidget);

      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();

      expect(find.byType(AppErrorNotice), findsOneWidget);
      expect(find.text('takondwa@example.com'), findsOneWidget);
      expect(find.text('supersecret1'), findsOneWidget);

      await tester.enterText(passwordField, 'updatedpass2');
      await tester.pump();
      expect(find.byType(AppErrorNotice), findsNothing);

      await tester.ensureVisible(find.text('Join now'));
      await tester.tap(find.text('Join now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Takondwa Zulu'), findsOneWidget);
      expect(find.text('+260971112233'), findsOneWidget);
      expect(find.text('Rider'), findsOneWidget);

      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      await tester.tap(
        find.text('Signing in with Google...'),
        warnIfMissed: false,
      );
      await tester.pump();

      expect(googleAttempts, 1);

      googleCompleter.complete(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      ScaffoldMessenger.of(
        tester.element(find.byType(LoginScreen)),
      ).clearSnackBars();
      await tester.pump();
    },
  );

  testWidgets(
    'Sign Up flow surfaces [16] Account reauth failed instead of silent cancel message',
    (WidgetTester tester) async {
      const providerAbort = GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: '[16] Account reauth failed.',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => _FakeAuthNotifier(
                ref,
                onGoogleSignIn: (notifier) async {
                  notifier.setAuthState(
                    AsyncError(
                      AppFailure.from(providerAbort),
                      StackTrace.current,
                    ),
                  );
                  return false;
                },
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: LoginScreen(
              draftStore: SignupDraftStore(storage: _MemoryDraftStorage()),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Join now'));
      await tester.tap(find.text('Join now'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();
      await tester.pump();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(AppErrorNotice), findsOneWidget);
      expect(find.text('Google sign-in was canceled.'), findsNothing);
      expect(
        find.textContaining('google_sign_in_reauth_failed'),
        findsOneWidget,
      );
      expect(
        find.textContaining('[16] Account reauth failed.'),
        findsAtLeastNWidgets(1),
      );

      ScaffoldMessenger.of(
        tester.element(find.byType(LoginScreen)),
      ).clearSnackBars();
      await tester.pump();
    },
  );

  testWidgets(
    'ProductVariantOptionsSheet scrolls cleanly under keyboard insets and large text scale',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 480),
              viewInsets: EdgeInsets.only(bottom: 220),
              textScaler: TextScaler.linear(1.35),
            ),
            child: Scaffold(
              body: ProductVariantOptionsSheet(
                schema: {
                  'size': ['Small', 'Medium', 'Large'],
                  'flavor': ['Classic', 'Spicy', 'Extra Garlic'],
                  'pack': ['Single', 'Family Pack'],
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add to cart'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}