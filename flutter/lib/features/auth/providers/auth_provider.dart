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
    _authSub = _client.auth.onAuthStateChange.listen((data) async {
      final session = data.session;
      if (session == null) {
        if (mounted) state = const AsyncData(null);
        return;
      }
      try {
        final profile = await _authService.getCurrentUserProfile();
        if (mounted) state = AsyncData(profile);
      } catch (e, stack) {
        logAppError(e, stack, operation: 'auth.state_change');
      }
    });
  }

  final Ref ref;
  final AuthService _authService = AuthService();
  StreamSubscription<AuthState>? _authSub;
  SupabaseClient get _client => Supabase.instance.client;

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
      logAppError(e, stack, operation: 'auth.initialize');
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
      logAppError(error, stack, operation: 'auth.refresh_session');
      state = AsyncError(AppFailure.from(error), stack);
    }
  }

  Future<void> reloadProfile() async {
    try {
      state = AsyncData(await _authService.getCurrentUserProfile());
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'auth.reload_profile');
      state = AsyncError(AppFailure.from(error), stackTrace);
    }
  }

  Future<void> signIn(String email, String password) async {
    state = const AsyncLoading();
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
      final user = await _authService.getCurrentUserProfile();
      state = AsyncData(user);
    } catch (e, stack) {
      logAppError(e, stack, operation: 'auth.sign_in');
      state = AsyncError(AppFailure.from(e), stack);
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

    state = const AsyncLoading();
    try {
      final ageConfirmedAt = DateTime.now().toUtc();
      final response = await _client.auth.signUp(
        email: email,
        password: password,
        data: {'age_confirmed_at': ageConfirmedAt.toIso8601String()},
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
      logAppError(e, stack, operation: 'auth.sign_up');
      state = AsyncError(AppFailure.from(e), stack);
    }
  }

  /// Returns `true` if the user authenticated and needs Role + 18+ onboarding;
  /// returns `false` if they already have a profile (signed straight in) or
  /// canceled/failed.
  Future<bool> signInWithGoogle() async {
    state = const AsyncLoading();
    try {
      final useBrowserOAuth =
          kIsWeb || defaultTargetPlatform == TargetPlatform.linux;

      if (useBrowserOAuth) {
        await _authService.signInWithGoogleOAuthBrowser();
        final existingProfile = await _authService.getCurrentUserProfile();
        state = AsyncData(existingProfile);
        return existingProfile == null && _client.auth.currentUser != null;
      }

      const webClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
      if (webClientId.isEmpty) {
        throw const AppFailure(
          code: 'social_sign_in_not_configured',
          message:
              'Google Sign-In is not configured for this build. Contact PickApp support.',
        );
      }

      final nonce = generateAuthNonce();
      await GoogleSignIn.instance.initialize(
        serverClientId: webClientId,
        nonce: nonce,
      );
      final googleAccount = await GoogleSignIn.instance.authenticate(
        scopeHint: const ['email', 'profile'],
      );
      final idToken = googleAccount.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AppFailure(
          code: 'social_sign_in_failed',
          message:
              'Google did not return a sign-in credential. Please try again.',
        );
      }

      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        nonce: nonce,
      );

      final existingProfile = await _authService.getCurrentUserProfile();
      if (existingProfile != null) {
        state = AsyncData(existingProfile);
        return false;
      }

      state = const AsyncData(null);
      return _client.auth.currentUser != null;
    } catch (error, stack) {
      if (error is GoogleSignInException &&
          error.code == GoogleSignInExceptionCode.canceled) {
        state = const AsyncData(null);
        return false;
      }
      logAppError(error, stack, operation: 'auth.sign_in_google');
      state = AsyncError(AppFailure.from(error), stack);
      return false;
    }
  }

  Future<bool> signInWithApple() async {
    state = const AsyncLoading();
    try {
      final rawNonce = generateAuthNonce();
      final hashedNonce = sha256AuthNonce(rawNonce);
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

      final existingProfile = await _authService.getCurrentUserProfile();
      if (existingProfile != null) {
        state = AsyncData(existingProfile);
        return false;
      }

      state = const AsyncData(null);
      return _client.auth.currentUser != null;
    } catch (error, stack) {
      final text = error.toString().toLowerCase();
      if (text.contains('authorizationerrorcode.canceled') ||
          text.contains('user canceled') ||
          text.contains('cancelled')) {
        state = const AsyncData(null);
        return false;
      }
      logAppError(error, stack, operation: 'auth.sign_in_apple');
      state = AsyncError(AppFailure.from(error), stack);
      return false;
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

    state = const AsyncLoading();
    try {
      final profile = await _authService.completeSocialProfile(
        role: role,
        ageConfirmedAt: DateTime.now().toUtc(),
      );
      state = AsyncData(profile);
    } catch (error, stack) {
      logAppError(error, stack, operation: 'auth.social_onboarding');
      state = AsyncError(AppFailure.from(error), stack);
    }
  }

  Future<void> signOut() async {
    try {
      await ref.read(orderPushServiceProvider).setUser(null);
      await _client.auth.signOut();
      state = const AsyncData(null);
    } catch (e, stack) {
      logAppError(e, stack, operation: 'auth.sign_out');
      state = AsyncError(AppFailure.from(e), stack);
    }
  }
}