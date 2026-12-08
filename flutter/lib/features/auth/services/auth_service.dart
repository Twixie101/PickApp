import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/shared/models/user_model.dart';

class AuthService {
  SupabaseClient get _client => Supabase.instance.client;

  Future<UserProfile?> getCurrentUserProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    final response = await _client
        .from('profiles')
        .select(
          'id,email,full_name,phone,avatar_url,role,accepted_legal_version,accepted_legal_at,legal_acceptance_required,created_at',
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
