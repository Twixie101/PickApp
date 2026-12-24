import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:pickapp/features/auth/services/auth_service.dart';
import 'package:pickapp/features/auth/services/social_auth_helpers.dart';
import 'package:pickapp/features/notifications/order_push_service.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final authProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<UserProfile?>>(
      (ref) => AuthNotifier(ref),
    );

class AuthNotifier extends StateNotifier<AsyncValue<UserProfile?>> {
  AuthNotifier(this.ref) : super(const AsyncLoading()) {
    _init();
    _authSub = _client.auth.onAuthStateChange.listen(
      (data) async {
        if (_isAuthOperationInProgress) return;
        final session = data.session;
        if (session == null) {
          if (mounted &&
              (data.event == AuthChangeEvent.signedOut || !state.hasError)) {
            state = const AsyncData(null);
          }
          return;
        }
        try {
          final profile = await _authService.getCurrentUserProfile();
          if (mounted) state = AsyncData(profile);
        } catch (e, stack) {
          logAppError(
            e,
            stack,
            operation: 'auth.state_change',
            includeCauseDetails: true,
          );
          if (mounted) state = AsyncError(AppFailure.from(e), stack);
        }
      },
      onError: (Object error, StackTrace stack) {
        logAppError(
          error,
          stack,
          operation: 'auth.state_change_error',
          includeCauseDetails: true,
        );
        if (mounted) state = AsyncError(AppFailure.from(error), stack);
      },
    );
  }

  final Ref ref;
  final AuthService _authService = AuthService();
  StreamSubscription<AuthState>? _authSub;
  bool _isAuthOperationInProgress = false;
  SupabaseClient get _client => Supabase.instance.client;

  // GoogleSignIn.instance must be initialized exactly once per process.
  // Keep the matching raw nonce paired with the hashed nonce passed to
  // initialize() so retries and subsequent sign-ins stay consistent with
  // Supabase signInWithIdToken nonce verification.
  static Future<void>? _googleSignInInitFuture;
  static bool _googleSignInInitialized = false;
  static bool _googleSignOutPending = false;
  static String? _googleSignInRawNonce;
  static String? _googleSignInClientId;

  @visibleForTesting
  static void resetGoogleSignInInitializationForTest() {
    _googleSignInInitFuture = null;
    _googleSignInInitialized = false;
    _googleSignOutPending = false;
    _googleSignInRawNonce = null;
    _googleSignInClientId = null;
  }

  @protected
  String get googleWebClientId =>
      const String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  @protected
  Future<void> initializeGoogleSignIn({
    required String serverClientId,
    required String nonce,
  }) => GoogleSignIn.instance.initialize(
    serverClientId: serverClientId,
    nonce: nonce,
  );

  @protected
  Future<String?> authenticateGoogleIdToken() async {
    final googleAccount = await GoogleSignIn.instance.authenticate(
      scopeHint: const ['email', 'profile'],
    );
    return googleAccount.authentication.idToken;
  }

  @protected
  Future<void> signOutGoogle() => GoogleSignIn.instance.signOut();

  @protected
  Future<void> signInWithGoogleIdTokenToSupabase({
    required String idToken,
    required String nonce,
  }) => _client.auth.signInWithIdToken(
    provider: OAuthProvider.google,
    idToken: idToken,
    nonce: nonce,
  );

  @protected
  Future<UserProfile?> fetchCurrentUserProfile() =>
      _authService.getCurrentUserProfile();

  @protected
  bool get hasCurrentSupabaseUser => _client.auth.currentUser != null;

  Future<void> _clearGoogleSignInState({required String reason}) async {
    if (!_googleSignInInitialized) return;
    try {
      await signOutGoogle();
      _googleSignOutPending = false;
      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: 'cleared_stale_state',
        context: {'provider': 'google', 'reason': reason},
      );
    } catch (error, stack) {
      _googleSignOutPending = true;
      logAppError(
        error,
        stack,
        operation: 'auth.sign_in_google.clear_state',
        context: {'provider': 'google', 'reason': reason},
        includeCauseDetails: true,
      );
    }
  }

  Future<({String rawNonce, bool reused})> _ensureGoogleSignInInitialized(
    String webClientId,
  ) async {
    final existingFuture = _googleSignInInitFuture;
    if (existingFuture != null) {
      await existingFuture;
      if (_googleSignInClientId != webClientId) {
        throw const AppFailure(
          code: 'social_sign_in_config_changed',
          message:
              'Google Sign-In was already initialized with a different client ID. Restart PickApp and try again.',
        );
      }
      final rawNonce = _googleSignInRawNonce;
      if (rawNonce == null || rawNonce.isEmpty) {
        throw const AppFailure(
          code: 'social_sign_in_failed',
          message:
              'Google Sign-In session state is incomplete. Restart PickApp and try again.',
        );
      }
      return (rawNonce: rawNonce, reused: true);
    }

    final rawNonce = generateAuthNonce();
    final hashedNonce = sha256AuthNonce(rawNonce);
    Future<void>? initFuture;
    try {
      initFuture = initializeGoogleSignIn(
        serverClientId: webClientId,
        nonce: hashedNonce,
      );
      _googleSignInInitFuture = initFuture;
      _googleSignInRawNonce = rawNonce;
      _googleSignInClientId = webClientId;
      await initFuture;
      _googleSignInInitialized = true;
      return (rawNonce: rawNonce, reused: false);
    } catch (_) {
      if (initFuture == null ||
          identical(_googleSignInInitFuture, initFuture)) {
        _googleSignInInitFuture = null;
        _googleSignInInitialized = false;
        _googleSignInRawNonce = null;
        _googleSignInClientId = null;
      }
      rethrow;
    }
  }

  void clearError() {
    if (state.hasError && mounted) {
      state = const AsyncData(null);
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final session = _client.auth.currentSession;
      if (session != null) {
        final user = await _authService.getCurrentUserProfile();
        state = AsyncData(user);
      } else {
        state = const AsyncData(null);
      }
    } catch (e, stack) {
      logAppError(
        e,
        stack,
        operation: 'auth.initialize',
        includeCauseDetails: true,
      );
      state = AsyncError(AppFailure.from(e), stack);
    }
  }

  Future<void> refreshSession() async {
    state = const AsyncLoading();
    try {
      final session = _client.auth.currentSession;
      if (session == null) {
        state = const AsyncData(null);
        return;
      }

      final response = await _client.auth.refreshSession();
      if (response.session == null) {
        throw StateError('Session refresh returned no active session.');
      }
      final user = await _authService.getCurrentUserProfile();
      state = AsyncData(user);
    } catch (error, stack) {
      logAppError(
        error,
        stack,
        operation: 'auth.refresh_session',
        includeCauseDetails: true,
      );
      state = AsyncError(AppFailure.from(error), stack);
    }
  }

  Future<void> reloadProfile() async {
    try {
      state = AsyncData(await _authService.getCurrentUserProfile());
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'auth.reload_profile',
        includeCauseDetails: true,
      );
      state = AsyncError(AppFailure.from(error), stackTrace);
    }
  }

  Future<void> signIn(String email, String password) async {
    if (_isAuthOperationInProgress) return;
    _isAuthOperationInProgress = true;
    state = const AsyncLoading();
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
      final user = await _authService.getCurrentUserProfile();
      state = AsyncData(user);
    } catch (e, stack) {
      logAppError(
        e,
        stack,
        operation: 'auth.sign_in',
        includeCauseDetails: true,
      );
      state = AsyncError(AppFailure.from(e), stack);
    } finally {
      _isAuthOperationInProgress = false;
    }
  }

  Future<void> signUp({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    required bool adultConfirmed,
    UserRole role = UserRole.customer,
  }) async {
    if (!adultConfirmed) {
      state = AsyncError(
        const AppFailure(
          code: 'age_confirmation_required',
          message:
              "Confirm that you meet PickApp's age requirement to sign up.",
        ),
        StackTrace.current,
      );
      return;
    }

    if (_isAuthOperationInProgress) return;
    _isAuthOperationInProgress = true;
    state = const AsyncLoading();
    try {
      final ageConfirmedAt = DateTime.now().toUtc();
      final response = await _client.auth.signUp(
        email: email,
        password: password,
        data: {
          'full_name': fullName,
          'phone': phone,
          'role': role.name,
          'age_confirmed_at': ageConfirmedAt.toIso8601String(),
        },
      );

      final createdUser = response.user;
      if (createdUser != null) {
        await _authService.createProfile(
          userId: createdUser.id,
          email: email,
          fullName: fullName,
          phone: phone,
          role: role,
          ageConfirmedAt: ageConfirmedAt,
        );
        final user = await _authService.getCurrentUserProfile();
        state = AsyncData(user);
      } else {
        state = const AsyncData(null);
      }
    } catch (e, stack) {
      logAppError(
        e,
        stack,
        operation: 'auth.sign_up',
        includeCauseDetails: true,
      );
      state = AsyncError(AppFailure.from(e), stack);
    } finally {
      _isAuthOperationInProgress = false;
    }
  }

  bool _needsSocialOnboarding(UserProfile? profile) =>
      profile == null ||
      (profile.ageConfirmedAt == null && profile.legalAcceptanceRequired);

  /// Returns `true` if the user authenticated and needs Role + 18+ onboarding;
  /// returns `false` if they already have a profile (signed straight in) or
  /// canceled/failed.
  Future<bool> signInWithGoogle() async {
    if (_isAuthOperationInProgress) return false;
    _isAuthOperationInProgress = true;
    state = const AsyncLoading();
    var currentStage = 'start';
    try {
      final useBrowserOAuth =
          kIsWeb || defaultTargetPlatform == TargetPlatform.linux;

      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: currentStage,
        context: {
          'provider': 'google',
          'platform': defaultTargetPlatform.name,
          'useBrowserOAuth': useBrowserOAuth,
        },
      );

      if (useBrowserOAuth) {
        currentStage = 'browser_oauth';
        await _authService.signInWithGoogleOAuthBrowser();
        // Wait for onAuthStateChange callback after redirect completes.
        state = const AsyncData(null);
        return false;
      }

      final webClientId = googleWebClientId.trim();
      if (webClientId.isEmpty) {
        throw const AppFailure(
          code: 'social_sign_in_not_configured',
          message:
              'Google Sign-In is not configured for this build (missing GOOGLE_WEB_CLIENT_ID). Contact PickApp support.',
        );
      }

      currentStage = 'initialize_google_sign_in';
      final projectNumber = webClientId.split('-').first;
      final alreadyInitialized = _googleSignInInitFuture != null;
      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: currentStage,
        context: {
          'provider': 'google',
          'platform': defaultTargetPlatform.name,
          'hasWebClientId': true,
          'webClientIdProjectNumber': projectNumber,
          'webClientIdPrefix': webClientId.length > 16
              ? webClientId.substring(0, 16)
              : webClientId,
          'reusedInitialization': alreadyInitialized,
        },
      );

      final initResult = await _ensureGoogleSignInInitialized(webClientId);
      final rawNonce = initResult.rawNonce;

      if (_googleSignOutPending) {
        currentStage = 'clear_stale_google_state';
        await _clearGoogleSignInState(reason: 'pending_retry');
      }

      currentStage = 'authenticate_google';
      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: currentStage,
        context: {
          'provider': 'google',
          'reusedInitialization': initResult.reused,
        },
      );
      final idToken = await authenticateGoogleIdToken();
      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: 'id_token_received',
        context: {
          'provider': 'google',
          'hasIdToken': idToken != null && idToken.isNotEmpty,
        },
      );
      if (idToken == null || idToken.isEmpty) {
        throw const AppFailure(
          code: 'social_sign_in_failed',
          message:
              'Google did not return a sign-in credential. Please try again.',
        );
      }

      currentStage = 'supabase_sign_in_with_id_token';
      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: currentStage,
        context: {'provider': 'google'},
      );
      await signInWithGoogleIdTokenToSupabase(
        idToken: idToken,
        nonce: rawNonce,
      );

      currentStage = 'load_profile';
      final existingProfile = await fetchCurrentUserProfile();
      final needsOnboarding = _needsSocialOnboarding(existingProfile);
      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: 'complete',
        context: {
          'provider': 'google',
          'needsOnboarding': needsOnboarding,
        },
      );
      if (!needsOnboarding) {
        state = AsyncData(existingProfile);
        return false;
      }

      state = const AsyncData(null);
      return hasCurrentSupabaseUser;
    } catch (error, stack) {
      logAppError(
        error,
        stack,
        operation: 'auth.sign_in_google',
        context: {
          'provider': 'google',
          'stage': currentStage,
          'platform': defaultTargetPlatform.name,
        },
        includeCauseDetails: true,
      );
      final failure = AppFailure.from(error);
      if (error is GoogleSignInException) {
        final isUserCancel = isUserGoogleSignInCancel(error);
        logAuthDiagnostic(
          operation: 'auth.sign_in_google',
          stage: isUserCancel ? 'canceled_by_user' : 'provider_exception',
          context: {
            'provider': 'google',
            'failedStage': currentStage,
            'platform': defaultTargetPlatform.name,
            'code': error.code.name,
            'description': error.description,
            'details': error.details?.toString(),
          },
        );
        if (isUserCancel) {
          state = const AsyncData(null);
          return false;
        }
        if (failure.code == 'google_sign_in_reauth_failed' ||
            error.code == GoogleSignInExceptionCode.userMismatch) {
          await _clearGoogleSignInState(reason: failure.code);
        }
      } else if (currentStage == 'supabase_sign_in_with_id_token') {
        await _clearGoogleSignInState(reason: 'supabase_id_token_failed');
      }
      state = AsyncError(failure, stack);
      return false;
    } finally {
      _isAuthOperationInProgress = false;
    }
  }

  Future<bool> signInWithApple() async {
    if (_isAuthOperationInProgress) return false;
    _isAuthOperationInProgress = true;
    state = const AsyncLoading();
    var currentStage = 'start';
    try {
      final rawNonce = generateAuthNonce();
      final hashedNonce = sha256AuthNonce(rawNonce);
      currentStage = 'authenticate_apple';
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );
      final idToken = credential.identityToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AppFailure(
          code: 'social_sign_in_failed',
          message:
              'Apple did not return a sign-in credential. Please try again.',
        );
      }

      currentStage = 'supabase_sign_in_with_id_token';
      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: rawNonce,
      );

      final user = _client.auth.currentUser;
      if (user != null &&
          (credential.givenName?.trim().isNotEmpty == true ||
              credential.familyName?.trim().isNotEmpty == true)) {
        final nameParts = [
          credential.givenName?.trim(),
          credential.familyName?.trim(),
        ].whereType<String>().where((part) => part.isNotEmpty).toList();
        await _client.auth.updateUser(
          UserAttributes(data: {'full_name': nameParts.join(' ')}),
        );
      }

      currentStage = 'load_profile';
      final existingProfile = await _authService.getCurrentUserProfile();
      final needsOnboarding = _needsSocialOnboarding(existingProfile);
      if (!needsOnboarding) {
        state = AsyncData(existingProfile);
        return false;
      }

      state = const AsyncData(null);
      return _client.auth.currentUser != null;
    } catch (error, stack) {
      logAppError(
        error,
        stack,
        operation: 'auth.sign_in_apple',
        context: {
          'provider': 'apple',
          'stage': currentStage,
          'platform': defaultTargetPlatform.name,
        },
        includeCauseDetails: true,
      );
      final text = error.toString().toLowerCase();
      if (text.contains('authorizationerrorcode.canceled') ||
          text.contains('user canceled') ||
          text.contains('cancelled')) {
        state = const AsyncData(null);
        return false;
      }
      state = AsyncError(AppFailure.from(error), stack);
      return false;
    } finally {
      _isAuthOperationInProgress = false;
    }
  }

  Future<void> finishSocialOnboarding({
    required UserRole role,
    required bool adultConfirmed,
  }) async {
    if (!adultConfirmed) {
      state = AsyncError(
        const AppFailure(
          code: 'age_confirmation_required',
          message:
              "Confirm that you meet PickApp's age requirement to continue.",
        ),
        StackTrace.current,
      );
      return;
    }

    if (_isAuthOperationInProgress) return;
    _isAuthOperationInProgress = true;
    state = const AsyncLoading();
    try {
      final profile = await _authService.completeSocialProfile(
        role: role,
        ageConfirmedAt: DateTime.now().toUtc(),
      );
      state = AsyncData(profile);
    } catch (error, stack) {
      logAppError(
        error,
        stack,
        operation: 'auth.social_onboarding',
        includeCauseDetails: true,
      );
      state = AsyncError(AppFailure.from(error), stack);
    } finally {
      _isAuthOperationInProgress = false;
    }
  }

  Future<void> signOut() async {
    _isAuthOperationInProgress = true;
    try {
      await ref.read(orderPushServiceProvider).setUser(null);
      await _clearGoogleSignInState(reason: 'sign_out');
      await _client.auth.signOut();
      state = const AsyncData(null);
    } catch (e, stack) {
      logAppError(
        e,
        stack,
        operation: 'auth.sign_out',
        includeCauseDetails: true,
      );
      state = AsyncError(AppFailure.from(e), stack);
    } finally {
      _isAuthOperationInProgress = false;
    }
  }
}