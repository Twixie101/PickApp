import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/auth/services/legal_consent.dart';
import 'package:pickapp/shared/models/user_model.dart';

void main() {
  test('signed-out users are not asked to accept legal terms', () {
    expect(needsLegalConsent(isSignedIn: false), isFalse);
  });

  test('existing login users are not prompted for consent', () {
    expect(needsLegalConsent(isSignedIn: true), isFalse);
    expect(
      needsLegalConsent(
        isSignedIn: true,
        profile: UserProfile(
          id: 'user-id',
          email: 'user@example.com',
          role: UserRole.customer,
        ),
      ),
      isFalse,
    );
  });

  test('new sign-up profiles are required to accept legal terms', () {
    final profile = UserProfile(
      id: 'user-id',
      email: 'user@example.com',
      role: UserRole.customer,
      legalAcceptanceRequired: true,
    );

    expect(needsLegalConsent(isSignedIn: true, profile: profile), isTrue);
    expect(
      needsLegalConsent(
        isSignedIn: true,
        profile: UserProfile(
          id: profile.id,
          email: profile.email,
          role: profile.role,
          legalAcceptanceRequired: false,
        ),
      ),
      isFalse,
    );
  });

  test('profile JSON retains accepted legal version', () {
    final profile = UserProfile.fromJson({
      'id': 'user-id',
      'email': 'user@example.com',
      'role': 'customer',
      'accepted_legal_version': requiredLegalVersion,
      'legal_acceptance_required': true,
    });

    expect(profile.acceptedLegalVersion, requiredLegalVersion);
    expect(profile.legalAcceptanceRequired, isTrue);
    expect(profile.toJson()['accepted_legal_version'], requiredLegalVersion);
    expect(profile.toJson()['legal_acceptance_required'], isTrue);
  });

  test('new profile name prefers metadata and falls back to email prefix', () {
    expect(
      legalConsentProfileName(
        metadataFullName: '  Nkandu Banda ',
        email: 'nkandu@example.com',
      ),
      'Nkandu Banda',
    );
    expect(
      legalConsentProfileName(email: '  takondwa@example.com  '),
      'takondwa',
    );
    expect(legalConsentProfileName(email: ''), 'PickApp User');
    expect(
      legalConsentProfileName(metadataFullName: '  ', email: ''),
      'PickApp User',
    );
  });
}
