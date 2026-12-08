import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SignupDraftStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureSignupDraftStorage implements SignupDraftStorage {
  const SecureSignupDraftStorage([
    this._storage = const FlutterSecureStorage(),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SignupDraft {
  const SignupDraft({
    required this.email,
    required this.fullName,
    required this.phone,
    required this.role,
  });

  final String email;
  final String fullName;
  final String phone;
  final String role;
}

class SignupDraftLoadResult {
  const SignupDraftLoadResult({this.draft, this.expired = false});

  final SignupDraft? draft;
  final bool expired;
}

class SignupDraftStore {
  const SignupDraftStore({
    SignupDraftStorage storage = const SecureSignupDraftStorage(),
  }) : _storage = storage;

  static const storageKey = 'pickapp_signup_draft';
  static const _retention = Duration(days: 7);

  final SignupDraftStorage _storage;

  Future<SignupDraft?> load({DateTime? now}) async =>
      (await loadWithStatus(now: now)).draft;

  Future<SignupDraftLoadResult> loadWithStatus({DateTime? now}) async {
    final serialized = await _storage.read(storageKey);
    if (serialized == null) return const SignupDraftLoadResult();

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(serialized);
      if (decoded is! Map<String, dynamic>) {
        await clear();
        return const SignupDraftLoadResult();
      }
      data = decoded;
    } on FormatException {
      await clear();
      return const SignupDraftLoadResult();
    }

    final savedAt = data['savedAt'];
    final currentTime = now ?? DateTime.now();
    if (savedAt is int &&
        savedAt <= currentTime.millisecondsSinceEpoch &&
        currentTime.millisecondsSinceEpoch - savedAt >
            _retention.inMilliseconds) {
      await clear();
      return const SignupDraftLoadResult(expired: true);
    }
    if (savedAt is! int || savedAt > currentTime.millisecondsSinceEpoch) {
      await clear();
      return const SignupDraftLoadResult();
    }

    final email = data['email'];
    final fullName = data['fullName'];
    final phone = data['phone'];
    final role = data['role'];
    if (email is! String ||
        fullName is! String ||
        phone is! String ||
        role is! String) {
      await clear();
      return const SignupDraftLoadResult();
    }

    return SignupDraftLoadResult(
      draft: SignupDraft(
        email: email,
        fullName: fullName,
        phone: phone,
        role: role,
      ),
    );
  }

  Future<void> save({
    required String email,
    required String fullName,
    required String phone,
    required String role,
    DateTime? now,
  }) async {
    await _storage.write(
      storageKey,
      jsonEncode({
        'email': email,
        'fullName': fullName,
        'phone': phone,
        'role': role,
        'savedAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
      }),
    );
  }

  Future<void> clear() => _storage.delete(storageKey);
}
