import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/auth/services/social_auth_helpers.dart';

void main() {
  test(
    'generated nonce is URL-safe and suitable for OAuth replay protection',
    () {
      final nonce = generateAuthNonce();

      expect(nonce, isNotEmpty);
      expect(nonce.length, greaterThanOrEqualTo(40));
      expect(nonce, isNot(contains('=')));
    },
  );

  test('Apple nonce hash is a stable SHA-256 digest', () {
    expect(
      sha256AuthNonce('pickapp-test-nonce'),
      '2faf2588f3b6074c261a5d70ff9164a0827ad5e6458087703066656f425c5b69',
    );
  });
}
