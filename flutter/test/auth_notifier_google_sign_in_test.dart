import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/auth/services/social_auth_helpers.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _TestableAuthNotifier extends AuthNotifier {
  _TestableAuthNotifier(
    super.ref, {
    required this.clientId,
    this.onInitialize,
    this.onAuthenticate,
    this.onSignOutGoogle,
    this.onSupabaseSignIn,
    this.profile,
  });

  final String clientId;
  final Future<void> Function(String serverClientId, String nonce)?
  onInitialize;
  final Future<String?> Function()? onAuthenticate;
  final Future<void> Function()? onSignOutGoogle;
  final Future<void> Function(String idToken, String nonce)? onSupabaseSignIn;
  final UserProfile? profile;

  int initializeCalls = 0;
  int signOutGoogleCalls = 0;
  String? lastInitializedClientId;
  String? lastInitializedHashedNonce;
  final supabaseNonces = <String>[];
  final callOrder = <String>[];

  @override
  String get googleWebClientId => clientId;

  @override
  Future<void> initializeGoogleSignIn({
    required String serverClientId,
    required String nonce,
  }) async {
    initializeCalls++;
    callOrder.add('initialize');
    lastInitializedClientId = serverClientId;
    lastInitializedHashedNonce = nonce;
    if (onInitialize != null) {
      await onInitialize!(serverClientId, nonce);
    }
  }

  @override
  Future<String?> authenticateGoogleIdToken() async {
    callOrder.add('authenticate');
    if (onAuthenticate != null) {
      return onAuthenticate!();
    }
    return 'fake-google-id-token';
  }

  @override
  Future<void> signOutGoogle() async {
    signOutGoogleCalls++;
    callOrder.add('signOutGoogle');
    if (onSignOutGoogle != null) {
      await onSignOutGoogle!();
    }
  }

  @override
  Future<void> signInWithGoogleIdTokenToSupabase({
    required String idToken,
    required String nonce,
  }) async {
    callOrder.add('supabaseSignIn');
    supabaseNonces.add(nonce);
    if (onSupabaseSignIn != null) {
      await onSupabaseSignIn!(idToken, nonce);
    }
  }

  @override
  Future<UserProfile?> fetchCurrentUserProfile() async => profile;

  @override
  bool get hasCurrentSupabaseUser => false;
}

void main() {
  const testWebClientId =
      '35537532087-ftrnutcakojhpddhkim921690uf96e8o.apps.googleusercontent.com';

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

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AuthNotifier.resetGoogleSignInInitializationForTest();
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    AuthNotifier.resetGoogleSignInInitializationForTest();
  });

  test(
    'initializes GoogleSignIn once and reuses matching nonce across attempts',
    () async {
      late _TestableAuthNotifier notifier;
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) {
            notifier = _TestableAuthNotifier(
              ref,
              clientId: testWebClientId,
              profile: UserProfile(
                id: 'user-1',
                email: 'user@example.com',
                role: UserRole.customer,
                ageConfirmedAt: DateTime.utc(2026, 1, 1),
              ),
            );
            return notifier;
          }),
        ],
      );
      addTearDown(container.dispose);

      // Trigger provider creation.
      container.read(authProvider);

      final firstNeedsOnboarding = await notifier.signInWithGoogle();
      final secondNeedsOnboarding = await notifier.signInWithGoogle();

      expect(firstNeedsOnboarding, isFalse);
      expect(secondNeedsOnboarding, isFalse);
      expect(notifier.initializeCalls, 1);
      expect(notifier.lastInitializedClientId, testWebClientId);
      expect(notifier.supabaseNonces, hasLength(2));
      expect(notifier.supabaseNonces[0], notifier.supabaseNonces[1]);
      expect(
        sha256AuthNonce(notifier.supabaseNonces[0]),
        notifier.lastInitializedHashedNonce,
      );
      expect(container.read(authProvider).valueOrNull?.id, 'user-1');
    },
  );

  test(
    'retries GoogleSignIn initialization when the first initialization throws',
    () async {
      var failFirst = true;
      late _TestableAuthNotifier notifier;
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) {
            notifier = _TestableAuthNotifier(
              ref,
              clientId: testWebClientId,
              onInitialize: (clientId, nonce) async {
                if (failFirst) {
                  failFirst = false;
                  throw const GoogleSignInException(
                    code: GoogleSignInExceptionCode.providerConfigurationError,
                    description: 'Temporary init failure',
                  );
                }
              },
            );
            return notifier;
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(authProvider);

      await notifier.signInWithGoogle();
      expect(container.read(authProvider).hasError, isTrue);
      expect(notifier.initializeCalls, 1);

      await notifier.signInWithGoogle();
      expect(container.read(authProvider).hasError, isFalse);
      expect(notifier.initializeCalls, 2);
      expect(
        sha256AuthNonce(notifier.supabaseNonces.single),
        notifier.lastInitializedHashedNonce,
      );
    },
  );

  test(
    'surfaces non-user [16] Account reauth failed canceled exception as actionable error and logs raw fields',
    () async {
      final logs = <String>[];
      final previousDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        late _TestableAuthNotifier notifier;
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith((ref) {
              notifier = _TestableAuthNotifier(
                ref,
                clientId: testWebClientId,
                onAuthenticate: () async => throw const GoogleSignInException(
                  code: GoogleSignInExceptionCode.canceled,
                  description: '[16] Account reauth failed.',
                  details: 'status=16',
                ),
              );
              return notifier;
            }),
          ],
        );
        addTearDown(container.dispose);

        container.read(authProvider);
        final result = await notifier.signInWithGoogle();

        expect(result, isFalse);
        expect(notifier.signOutGoogleCalls, 1);
        expect(notifier.callOrder, ['initialize', 'authenticate', 'signOutGoogle']);
        final state = container.read(authProvider);
        expect(state.hasError, isTrue);
        final failure = AppFailure.from(state.error!);
        expect(failure.code, 'google_sign_in_reauth_failed');
        expect(failure.message, contains('[16] Account reauth failed.'));
        expect(failure.message, contains('SHA-1'));

        final output = logs.join('\n');
        expect(output, contains('"stage":"provider_exception"'));
        expect(output, contains('"failedStage":"authenticate_google"'));
        expect(output, contains('"code":"canceled"'));
        expect(output, contains('[16] Account reauth failed.'));
        expect(output, contains('status=16'));
        expect(output, contains('"webClientIdProjectNumber":"35537532087"'));
      } finally {
        debugPrint = previousDebugPrint;
      }
    },
  );

  test(
    'treats genuine user cancellation as AsyncData(null) while still logging raw fields',
    () async {
      final logs = <String>[];
      final previousDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        late _TestableAuthNotifier notifier;
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith((ref) {
              notifier = _TestableAuthNotifier(
                ref,
                clientId: testWebClientId,
                onAuthenticate: () async => throw const GoogleSignInException(
                  code: GoogleSignInExceptionCode.canceled,
                  description: 'activity is cancelled by the user.',
                ),
              );
              return notifier;
            }),
          ],
        );
        addTearDown(container.dispose);

        container.read(authProvider);
        final result = await notifier.signInWithGoogle();

        expect(result, isFalse);
        expect(notifier.signOutGoogleCalls, 0);
        final state = container.read(authProvider);
        expect(state.hasError, isFalse);
        expect(state.valueOrNull, isNull);

        final output = logs.join('\n');
        expect(output, contains('"stage":"canceled_by_user"'));
        expect(output, contains('activity is cancelled by the user.'));
      } finally {
        debugPrint = previousDebugPrint;
      }
    },
  );

  test('retries stale Google signOut before next authenticate after cleanup failure', () async {
    var failSignOutOnce = true;
    var failAuthOnce = true;
    late _TestableAuthNotifier notifier;
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) {
          notifier = _TestableAuthNotifier(
            ref,
            clientId: testWebClientId,
            onAuthenticate: () async {
              if (failAuthOnce) {
                failAuthOnce = false;
                throw const GoogleSignInException(
                  code: GoogleSignInExceptionCode.canceled,
                  description: '[16] Account reauth failed.',
                );
              }
              return 'fake-google-id-token';
            },
            onSignOutGoogle: () async {
              if (failSignOutOnce) {
                failSignOutOnce = false;
                throw StateError('Transient clear error');
              }
            },
          );
          return notifier;
        }),
      ],
    );
    addTearDown(container.dispose);

    container.read(authProvider);
    await notifier.signInWithGoogle();
    expect(container.read(authProvider).hasError, isTrue);

    await notifier.signInWithGoogle();
    expect(container.read(authProvider).hasError, isFalse);
    expect(notifier.signOutGoogleCalls, 2);
    expect(notifier.callOrder, [
      'initialize',
      'authenticate',
      'signOutGoogle',
      'signOutGoogle',
      'authenticate',
      'supabaseSignIn',
    ]);
  });

  test('clears stale Google state when Supabase signInWithIdToken fails', () async {
    late _TestableAuthNotifier notifier;
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) {
          notifier = _TestableAuthNotifier(
            ref,
            clientId: testWebClientId,
            onSupabaseSignIn: (_, _) async =>
                throw const AuthException('Passed nonce mismatch'),
          );
          return notifier;
        }),
      ],
    );
    addTearDown(container.dispose);

    container.read(authProvider);
    await notifier.signInWithGoogle();

    expect(container.read(authProvider).hasError, isTrue);
    expect(notifier.signOutGoogleCalls, 1);
    expect(notifier.callOrder, [
      'initialize',
      'authenticate',
      'supabaseSignIn',
      'signOutGoogle',
    ]);
  });

  test('fails with social_sign_in_not_configured when client ID is empty', () async {
    late _TestableAuthNotifier notifier;
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) {
          notifier = _TestableAuthNotifier(ref, clientId: '');
          return notifier;
        }),
      ],
    );
    addTearDown(container.dispose);

    container.read(authProvider);
    final result = await notifier.signInWithGoogle();

    expect(result, isFalse);
    expect(notifier.initializeCalls, 0);
    final failure = AppFailure.from(container.read(authProvider).error!);
    expect(failure.code, 'social_sign_in_not_configured');
  });
}
