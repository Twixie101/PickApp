import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/features/auth/services/auth_service.dart';
import 'package:pickapp/features/notifications/order_push_service.dart';

final authProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<UserProfile?>>(
      (ref) => AuthNotifier(ref),
    );

class AuthNotifier extends StateNotifier<AsyncValue<UserProfile?>> {
  AuthNotifier(this.ref) : super(const AsyncLoading()) {
    _init();
  }

  final Ref ref;
  final AuthService _authService = AuthService();
  SupabaseClient get _client => Supabase.instance.client;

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
