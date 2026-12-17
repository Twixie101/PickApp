import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/shared/models/user_model.dart';

class AuthService {
  static const String googleWebClientId = 'YOUR_GOOGLE_CLIENT_ID';

  SupabaseClient get _client => Supabase.instance.client;

  Future<bool> hasExistingProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) return false;

    final row = await _client
        .from('profiles')
        .select('id')
        .eq('id', user.id)
        .maybeSingle();

    return row != null;
  }

  Future<void> signInWithGoogleOAuthBrowser() async {
    const redirectTo = kIsWeb
        ? null
        : 'com.tktech.pickapp://login-callback';

    final launched = await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirectTo,
    );
    if (!launched) {
      throw StateError('Could not launch browser for Google OAuth sign-in.');
    }
  }

  Future<void> signInWithGoogleIdToken({
    required String idToken,
    String? accessToken,
  }) async {
    await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: accessToken,
    );
  }

  Future<UserProfile?> completeSocialProfile({
    required UserRole role,
    required DateTime ageConfirmedAt,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in is required');

    final metadata = user.userMetadata ?? const <String, dynamic>{};
    final fullName = (metadata['full_name'] ?? metadata['name'])?.toString();
    final avatarUrl = (metadata['avatar_url'] ?? metadata['picture'])
        ?.toString();

    await _client.rpc(
      'complete_social_profile',
      params: {
        'p_role': role.name,
        'p_age_confirmed_at': ageConfirmedAt.toUtc().toIso8601String(),
        'p_full_name': fullName,
        'p_avatar_url': avatarUrl,
      },
    );

    return getCurrentUserProfile();
  }

  Future<UserProfile?> getCurrentUserProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    final response = await _client
        .from('profiles')
        .select(
          'id,email,full_name,phone,avatar_url,role,age_confirmed_at,accepted_legal_version,accepted_legal_at,legal_acceptance_required,created_at',
        )
        .eq('id', user.id)
        .maybeSingle();

    if (response == null) return null;

    return UserProfile.fromJson(response);
  }

  Future<void> createProfile({
    String? userId,
    required String email,
    required String fullName,
    required String phone,
    required UserRole role,
    required DateTime ageConfirmedAt,
  }) async {
    final id = userId ?? _client.auth.currentUser?.id;
    if (id == null) throw StateError('Sign in is required');

    await _client.from('profiles').insert({
      'id': id,
      'email': email,
      'full_name': fullName,
      'phone': phone,
      'role': role.name,
      'age_confirmed_at': ageConfirmedAt.toUtc().toIso8601String(),
      'legal_acceptance_required': true,
    });
  }

  Future<void> updateProfile({String? fullName, String? phone}) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in is required');

    final updates = <String, dynamic>{};
    if (fullName != null) updates['full_name'] = fullName;
    if (phone != null) updates['phone'] = phone;

    if (updates.isNotEmpty) {
      await _client.from('profiles').update(updates).eq('id', user.id);
    }
  }
}