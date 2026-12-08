import 'package:pickapp/shared/models/user_model.dart';

const requiredLegalVersion = 'v1.0-2026-12';

bool needsLegalConsent({required bool isSignedIn, UserProfile? profile}) =>
    isSignedIn && (profile?.legalAcceptanceRequired ?? false);

String legalConsentProfileName({
  String? metadataFullName,
  required String email,
}) {
  final name = metadataFullName?.trim();
  if (name?.isNotEmpty == true) return name!;

  final emailPrefix = email.split('@').first.trim();
  return emailPrefix.isNotEmpty ? emailPrefix : 'PickApp User';
}
