import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum AppFailureAction { retry, refreshSession, checkPaymentStatus }

class AppFailure implements Exception {
  const AppFailure({
    required this.message,
    required this.code,
    this.action = AppFailureAction.retry,
  });

  final String message;
  final String code;
  final AppFailureAction action;

  factory AppFailure.from(Object error) {
    if (error is AppFailure) return error;

    if (error is StorageException) {
      final details = '${error.message} ${error.error ?? ''}'.toLowerCase();
      if (_isNetworkFailure(details)) {
        return const AppFailure(
          code: 'network_unavailable',
          message:
              'You appear to be offline. Check your connection and try again.',
        );
      }
      if (details.contains('jwt expired') ||
          details.contains('token expired') ||
          details.contains('session expired') ||
          details.contains('invalid jwt')) {
        return const AppFailure(
          code: 'auth_session_expired',
          message: 'Your session needs refreshing. Please try again.',
          action: AppFailureAction.refreshSession,
        );
      }
      if (error.statusCode == '403' ||
          details.contains('unauthorized') ||
          details.contains('row-level security') ||
          details.contains('permission denied')) {
        return const AppFailure(
          code: 'storage_permission_denied',
          message:
              'You do not have permission to upload this delivery photo. Check the order assignment and try again.',
        );
      }
      if (error.statusCode == '401') {
        return const AppFailure(
          code: 'storage_authentication_failed',
          message:
              'File storage could not verify your sign-in. Refresh your session and try again.',
          action: AppFailureAction.refreshSession,
        );
      }
      return const AppFailure(
        code: 'storage_request_failed',
        message:
            'The verification photo could not be uploaded. Please try again.',
      );
    }

    if (error is GoogleSignInException) {
      return _fromGoogleSignInException(error);
    }

    if (error is PlatformException) {
      return _fromPlatformException(error);
    }

    if (error is AuthException) {
      return _fromAuthException(error);
    }

    if (error is PostgrestException) {
      final message = error.message.toLowerCase();
      if (_isNetworkFailure(message)) {
        return const AppFailure(
          code: 'network_unavailable',
          message:
              'You appear to be offline. Check your connection and try again.',
        );
      }
      if (message.contains('out of stock') ||
          message.contains('insufficient stock')) {
        return const AppFailure(
          code: 'product_out_of_stock',
          message:
              'One or more items are out of stock. Review your cart and try again.',
        );
      }
      if (message.contains('auth.uid') ||
          message.contains('authentication required') ||
          message.contains('invalid jwt')) {
        return const AppFailure(
          code: 'database_auth_required',
          message: 'Your session is no longer valid. Refresh it and try again.',
          action: AppFailureAction.refreshSession,
        );
      }
      return switch (error.code) {
        '42501' || 'PGRST301' || 'PGRST302' => const AppFailure(
          code: 'database_permission_denied',
          message:
              'You do not have permission to do that. Check your session and try again.',
          action: AppFailureAction.refreshSession,
        ),
        '23505' => const AppFailure(
          code: 'database_conflict',
          message: 'This item already exists. Refresh and try again.',
        ),
        '23503' => const AppFailure(
          code: 'database_reference_missing',
          message:
              'Some related information is no longer available. Refresh and try again.',
        ),
        'PGRST116' => const AppFailure(
          code: 'database_record_missing',
          message:
              'This information is no longer available. Refresh and try again.',
        ),
        '57014' => const AppFailure(
          code: 'database_timeout',
          message: 'The service took too long to respond. Please try again.',
        ),
        _ => const AppFailure(
          code: 'database_request_failed',
          message:
              'The service could not save or load this information. Please try again.',
        ),
      };
    }

    if (error is TimeoutException) {
      return const AppFailure(
        code: 'request_timeout',
        message:
            'The request took too long. Check your connection and try again.',
      );
    }
    if (error is FormatException) {
      return const AppFailure(
        code: 'invalid_response',
        message:
            'The service returned unexpected data. Please refresh and try again.',
      );
    }

    final type = error.runtimeType.toString().toLowerCase();
    final text = error.toString().toLowerCase();
    if (text.contains('payment') &&
        (text.contains('timeout') || text.contains('timed out'))) {
      return const AppFailure(
        code: 'payment_status_unknown',
        message:
            'Payment status is not confirmed yet. Check its status before retrying.',
        action: AppFailureAction.checkPaymentStatus,
      );
    }
    if (text.contains('payment') &&
        (text.contains('declined') || text.contains('rejected'))) {
      return const AppFailure(
        code: 'payment_declined',
        message:
            'Payment was declined. Check your mobile money details and try again.',
      );
    }
    if (type.contains('realtime') ||
        text.contains('realtime') ||
        text.contains('channel timeout')) {
      return const AppFailure(
        code: 'realtime_unavailable',
        message:
            'Live updates are temporarily unavailable. Retry to reconnect.',
      );
    }
    if (type.contains('socket') ||
        type.contains('network') ||
        type.contains('clientexception') ||
        type.contains('httpexception') ||
        text.contains('socketexception') ||
        text.contains('network is unreachable') ||
        text.contains('failed to fetch') ||
        text.contains('connection')) {
      return const AppFailure(
        code: 'network_unavailable',
        message:
            'You appear to be offline. Check your connection and try again.',
      );
    }
    final statusCode = RegExp(r'\b([45]\d\d)\b').firstMatch(text)?.group(1);
    if (statusCode == '401' || statusCode == '403') {
      return const AppFailure(
        code: 'request_unauthorized',
        message: 'Your session may have expired. Refresh it and try again.',
        action: AppFailureAction.refreshSession,
      );
    }
    if (statusCode != null) {
      return const AppFailure(
        code: 'remote_service_failed',
        message: 'A service could not complete the request. Please try again.',
      );
    }
    if (error is StateError && text.contains('sign in')) {
      return const AppFailure(
        code: 'auth_required',
        message: 'Your session is no longer active. Sign in and try again.',
        action: AppFailureAction.refreshSession,
      );
    }
    return const AppFailure(
      code: 'unexpected_error',
      message: 'Something went wrong. Please try again.',
    );
  }

  static AppFailure _fromGoogleSignInException(GoogleSignInException error) {
    final rawDescription = error.description?.trim() ?? '';
    final rawDetails = error.details?.toString().trim() ?? '';
    final combined = '$rawDescription $rawDetails'.toLowerCase();
    final diagnostic = _googleDiagnosticSuffix(error);

    String withDiag(String message) =>
        diagnostic.isEmpty ? message : '$message ($diagnostic)';

    switch (error.code) {
      case GoogleSignInExceptionCode.canceled:
        if (isUserGoogleSignInCancel(error)) {
          return const AppFailure(
            code: 'google_sign_in_canceled',
            message: 'Google sign-in was canceled.',
          );
        }
        if (_isGoogleDeveloperConfigError(combined)) {
          return AppFailure(
            code: 'google_sign_in_developer_config',
            message: withDiag(
              'Google Sign-In OAuth configuration mismatch (check Android package name, SHA-1 fingerprint, and Web Client ID).',
            ),
          );
        }
        if (_isGoogleReauthFailure(combined)) {
          return AppFailure(
            code: 'google_sign_in_reauth_failed',
            message: withDiag(
              'Google could not verify this account or app signature. Check Android SHA-1 fingerprint, package name, and Web Client ID, or try another Google account.',
            ),
          );
        }
        if (combined.contains('no credential available') ||
            combined.contains('no credentials')) {
          return AppFailure(
            code: 'google_sign_in_no_credential',
            message: withDiag(
              'No Google account credential was available on this device. Ensure a Google account is signed in and OAuth SHA-1 matches this build.',
            ),
          );
        }
        if (_isNetworkFailure(combined) ||
            combined.contains('network') ||
            combined.contains('timeout')) {
          return AppFailure(
            code: 'auth_network_unavailable',
            message: withDiag(
              'Could not reach Google Sign-In. Check your connection and try again.',
            ),
          );
        }
        return AppFailure(
          code: 'google_sign_in_provider_aborted',
          message: withDiag(
            'Google sign-in was aborted before completing.',
          ),
        );
      case GoogleSignInExceptionCode.clientConfigurationError:
        return AppFailure(
          code: 'google_sign_in_client_config',
          message: withDiag(
            'Google Sign-In is misconfigured on this build. Verify GOOGLE_WEB_CLIENT_ID and Android OAuth settings.',
          ),
        );
      case GoogleSignInExceptionCode.providerConfigurationError:
        return AppFailure(
          code: 'google_sign_in_provider_config',
          message: withDiag(
            'Google Sign-In is unavailable on this device. Check Google Play Services and Android OAuth configuration.',
          ),
        );
      case GoogleSignInExceptionCode.interrupted:
        return AppFailure(
          code: 'google_sign_in_interrupted',
          message: withDiag(
            'Google sign-in was interrupted before completing. Please try again.',
          ),
        );
      case GoogleSignInExceptionCode.uiUnavailable:
        return AppFailure(
          code: 'google_sign_in_ui_unavailable',
          message: withDiag(
            'Google sign-in prompt could not be opened. Return to PickApp and try again.',
          ),
        );
      case GoogleSignInExceptionCode.userMismatch:
        return AppFailure(
          code: 'google_sign_in_user_mismatch',
          message: withDiag(
            'Signed-in Google account did not match. Sign out and try again.',
          ),
        );
      case GoogleSignInExceptionCode.unknownError:
        if (_isGoogleDeveloperConfigError(combined)) {
          return AppFailure(
            code: 'google_sign_in_developer_config',
            message: withDiag(
              'Google Sign-In OAuth configuration mismatch (check Android package name, SHA-1 fingerprint, and Web Client ID).',
            ),
          );
        }
        if (_isGoogleReauthFailure(combined)) {
          return AppFailure(
            code: 'google_sign_in_reauth_failed',
            message: withDiag(
              'Google could not verify this account or app signature. Check Android SHA-1 fingerprint, package name, and Web Client ID, or try another Google account.',
            ),
          );
        }
        if (combined.contains('no credential available') ||
            combined.contains('no credentials')) {
          return AppFailure(
            code: 'google_sign_in_no_credential',
            message: withDiag(
              'No Google account credential was available on this device. Ensure a Google account is signed in and OAuth SHA-1 matches this build.',
            ),
          );
        }
        if (_isNetworkFailure(combined) ||
            combined.contains('network') ||
            combined.contains('timeout')) {
          return AppFailure(
            code: 'auth_network_unavailable',
            message: withDiag(
              'Could not reach Google Sign-In. Check your connection and try again.',
            ),
          );
        }
        return AppFailure(
          code: 'google_sign_in_failed',
          message: withDiag('Google sign-in failed. Please try again.'),
        );
    }
  }

  static AppFailure _fromPlatformException(PlatformException error) {
    final code = error.code.toLowerCase();
    final combined = '${error.code} ${error.message ?? ''} ${error.details ?? ''}'
        .toLowerCase();
    if (_isNetworkFailure(combined) ||
        code.contains('network') ||
        combined.contains('timeout')) {
      return const AppFailure(
        code: 'auth_network_unavailable',
        message:
            'Could not reach the service. Check your connection and try again.',
      );
    }
    if (code.contains('cancel')) {
      return const AppFailure(
        code: 'request_canceled',
        message: 'The operation was canceled.',
      );
    }
    if (combined.contains('no_activity') ||
        combined.contains('activity_not_found')) {
      return const AppFailure(
        code: 'platform_ui_unavailable',
        message:
            'Could not open the required screen on this device. Please try again.',
      );
    }
    return const AppFailure(
      code: 'platform_request_failed',
      message: 'A device service error occurred. Please try again.',
    );
  }

  static AppFailure _fromAuthException(AuthException error) {
    final message = error.message.toLowerCase();
    final code = (error.code ?? '').toLowerCase();
    final combined = '$code $message';

    if (combined.contains('timeout') ||
        combined.contains('network') ||
        combined.contains('socket') ||
        combined.contains('failed to fetch')) {
      return const AppFailure(
        code: 'auth_network_unavailable',
        message:
            'Could not reach the sign-in service. Check your connection and try again.',
      );
    }
    if (combined.contains('refresh token') ||
        combined.contains('session expired') ||
        combined.contains('invalid token') ||
        combined.contains('invalid jwt') ||
        code == 'session_expired') {
      return const AppFailure(
        code: 'auth_session_expired',
        message: 'Your session needs refreshing. Please try again.',
        action: AppFailureAction.refreshSession,
      );
    }
    if (combined.contains('invalid login credentials') ||
        code == 'invalid_credentials') {
      return const AppFailure(
        code: 'auth_invalid_credentials',
        message: 'Incorrect email or password. Please try again.',
      );
    }
    if (combined.contains('unacceptable audience') ||
        combined.contains('audience')) {
      return const AppFailure(
        code: 'auth_oidc_audience_mismatch',
        message:
            'Google Sign-In client ID does not match Supabase Google provider configuration.',
      );
    }
    if (combined.contains('nonce')) {
      return const AppFailure(
        code: 'auth_oidc_nonce_mismatch',
        message:
            'Google Sign-In security verification (nonce) failed. Please try again.',
      );
    }
    if (combined.contains('provider is not enabled') ||
        combined.contains('unsupported provider') ||
        code == 'provider_disabled') {
      return const AppFailure(
        code: 'auth_provider_disabled',
        message:
            'Google Sign-In is not enabled in Supabase Authentication settings.',
      );
    }
    if (combined.contains('already registered') ||
        code == 'user_already_exists') {
      return const AppFailure(
        code: 'auth_already_registered',
        message: 'An account already exists for this email. Try signing in.',
      );
    }
    if (combined.contains('email not confirmed') ||
        code == 'email_not_confirmed') {
      return const AppFailure(
        code: 'auth_email_unconfirmed',
        message: 'Confirm your email before signing in.',
      );
    }
    final errorSuffix = error.code ?? error.statusCode;
    return AppFailure(
      code: 'auth_failed',
      message: errorSuffix == null || errorSuffix.isEmpty
          ? 'Sign-in could not be completed. Check your details and try again.'
          : 'Sign-in could not be completed ($errorSuffix). Please try again.',
    );
  }

  String get actionLabel => switch (action) {
    AppFailureAction.retry => 'Try again',
    AppFailureAction.refreshSession => 'Refresh session',
    AppFailureAction.checkPaymentStatus => 'Check payment status',
  };

  @override
  String toString() => message;
}

bool _isGoogleDeveloperConfigError(String text) =>
    text.contains('28444') ||
    text.contains('developer console is not set up correctly') ||
    text.contains('developer_error') ||
    text.contains('apiexception: 10') ||
    text.contains('[10]') ||
    text.contains('status{statuscode=developer_error');

bool _isGoogleReauthFailure(String text) =>
    text.contains('reauth failed') || text.contains('[16]');

/// Returns `true` only when a [GoogleSignInException] represents a genuine
/// user-initiated cancellation rather than a provider abort wrapped as
/// [GoogleSignInExceptionCode.canceled] (for example Android Credential
/// Manager returning `[16] Account reauth failed.` or `[28444]`).
bool isUserGoogleSignInCancel(GoogleSignInException error) {
  if (error.code != GoogleSignInExceptionCode.canceled) return false;
  final desc = error.description?.trim() ?? '';
  final details = error.details?.toString().trim() ?? '';
  if (desc.isEmpty && details.isEmpty) return true;
  final combined = '$desc $details'.toLowerCase();
  if (_isGoogleDeveloperConfigError(combined) ||
      _isGoogleReauthFailure(combined) ||
      combined.contains('no credential') ||
      combined.contains('network') ||
      combined.contains('timeout') ||
      combined.contains('server client') ||
      combined.contains('client id') ||
      combined.contains('sha-1') ||
      combined.contains('provider') ||
      combined.contains('exception') ||
      combined.contains('failed') ||
      combined.contains('error')) {
    return false;
  }
  if (details.isNotEmpty) return false;
  final lowerDesc = desc.toLowerCase();
  return lowerDesc.contains('activity is cancelled by the user') ||
      lowerDesc.contains('activity is canceled by the user') ||
      lowerDesc.contains('cancelled by the user') ||
      lowerDesc.contains('canceled by the user') ||
      lowerDesc.contains('cancelled by user') ||
      lowerDesc.contains('canceled by user') ||
      lowerDesc == 'user canceled' ||
      lowerDesc == 'user cancelled' ||
      lowerDesc == 'canceled' ||
      lowerDesc == 'cancelled';
}

String _googleDiagnosticSuffix(GoogleSignInException error) {
  final desc = error.description?.trim() ?? '';
  final details = error.details?.toString().trim() ?? '';
  final includeDetails =
      details.isNotEmpty &&
      (kDebugMode ||
          (error.code == GoogleSignInExceptionCode.canceled &&
              !isUserGoogleSignInCancel(error)));
  final parts = <String>[
    if (desc.isNotEmpty) desc,
    if (includeDetails) 'details: $details',
  ];
  if (parts.isEmpty) return '';
  final text = parts.join(' | ');
  return text.length > 180 ? '${text.substring(0, 180)}...' : text;
}

bool _isNetworkFailure(String message) =>
    message.contains('socketexception') ||
    message.contains('network is unreachable') ||
    message.contains('failed to fetch') ||
    message.contains('connection refused') ||
    message.contains('connection reset') ||
    message.contains('connection terminated') ||
    message.contains('network request failed');

Future<void> recoverAppFailure(
  Object error, {
  required Future<void> Function() refreshSession,
  required VoidCallback retry,
}) async {
  if (AppFailure.from(error).action == AppFailureAction.refreshSession) {
    await refreshSession();
    return;
  }
  retry();
}

Future<T> runLogged<T>(
  Future<T> Function() action, {
  required String operation,
  Map<String, Object?> context = const {},
  bool includeCauseDetails = false,
}) async {
  try {
    return await action();
  } catch (error, stackTrace) {
    logAppError(
      error,
      stackTrace,
      operation: operation,
      context: context,
      includeCauseDetails: includeCauseDetails,
    );
    rethrow;
  }
}

void logAuthDiagnostic({
  required String operation,
  required String stage,
  Map<String, Object?> context = const {},
}) {
  final safeContext = _sanitizeLogContext(context);
  debugPrint(
    jsonEncode({
      'scope': 'PickApp',
      'operation': operation,
      'stage': stage,
      ...safeContext,
    }),
  );
}

Map<String, Object?> _sanitizeLogContext(Map<String, Object?> context) => {
  for (final entry in context.entries)
    if (const {
      'orderId',
      'vendorId',
      'riderId',
      'customerId',
      'productId',
      'reference',
      'searchRadiusKm',
      'provider',
      'stage',
      'failedStage',
      'platform',
      'hasWebClientId',
      'webClientIdPrefix',
      'webClientIdProjectNumber',
      'hasIdToken',
      'useBrowserOAuth',
      'needsOnboarding',
      'reusedInitialization',
      'code',
      'description',
      'details',
      'googleSignInCode',
      'googleSignInDescription',
      'googleSignInDetails',
    }.contains(entry.key))
      entry.key: entry.value,
};

String? _extractCauseCode(Object error) {
  if (error is PostgrestException) return error.code;
  if (error is AuthException) return error.code ?? error.statusCode;
  if (error is GoogleSignInException) return error.code.name;
  if (error is PlatformException) return error.code;
  return null;
}

void logAppError(
  Object error,
  StackTrace stackTrace, {
  required String operation,
  Map<String, Object?> context = const {},
  bool includeCauseDetails = false,
}) {
  final failure = AppFailure.from(error);
  final safeContext = _sanitizeLogContext(context);
  final causeCode = _extractCauseCode(error);
  debugPrint(
    jsonEncode({
      'scope': 'PickApp',
      'operation': operation,
      'errorType': error.runtimeType.toString(),
      if (causeCode != null) 'causeCode': causeCode,
      if (error is AuthException) ...{
        if (error.statusCode != null) 'authStatusCode': error.statusCode,
        if (error.code != null) 'authCode': error.code,
        if (includeCauseDetails) 'authMessage': error.message,
      },
      if (error is GoogleSignInException) ...{
        'googleSignInCode': error.code.name,
        if (error.description != null)
          'googleSignInDescription': error.description,
        if (error.details != null)
          'googleSignInDetails': error.details.toString(),
      },
      if (error is PlatformException) ...{
        'platformCode': error.code,
        if (error.message != null) 'platformMessage': error.message,
      },
      if (error is StorageException && kDebugMode) ...{
        'storageStatusCode': error.statusCode,
        'storageMessage': error.message,
        if (error.error != null) 'storageError': error.error,
      },
      if (includeCauseDetails) 'causeMessage': error.toString(),
      'code': failure.code,
      'message': failure.message,
      ...safeContext,
    }),
  );
  if (includeCauseDetails || kDebugMode) {
    debugPrintStack(
      label: '$operation stack',
      stackTrace: stackTrace,
      maxFrames: includeCauseDetails ? null : 1,
    );
  }
}

Stream<T> logStreamErrors<T>(
  Stream<T> source, {
  required String operation,
  Map<String, Object?> context = const {},
  bool includeCauseDetails = false,
}) {
  return source.transform(
    StreamTransformer<T, T>.fromHandlers(
      handleError: (Object error, StackTrace stackTrace, EventSink<T> sink) {
        logAppError(
          error,
          stackTrace,
          operation: operation,
          context: context,
          includeCauseDetails: includeCauseDetails,
        );
        sink.addError(error, stackTrace);
      },
    ),
  );
}
