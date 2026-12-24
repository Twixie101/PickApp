import 'dart:async';

import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('maps database permission errors to session recovery guidance', () {
    final failure = AppFailure.from(
      const PostgrestException(message: 'permission denied', code: '42501'),
    );

    expect(failure.code, 'database_permission_denied');
    expect(failure.action, AppFailureAction.refreshSession);
    expect(failure.message, isNot(contains('permission denied')));
  });

  test('delivery confirmation diagnostics include Postgres error details', () {
    final logs = <String>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) logs.add(message);
    };
    try {
      logAppError(
        const PostgrestException(
          message: 'permission denied by rider approval guard',
          code: '42501',
        ),
        StackTrace.current,
        operation: 'orders.confirm_delivery',
        context: {'orderId': 'order-1'},
        includeCauseDetails: true,
      );
    } finally {
      debugPrint = previousDebugPrint;
    }

    final output = logs.join('\n');
    expect(output, contains('"operation":"orders.confirm_delivery"'));
    expect(output, contains('"causeCode":"42501"'));
    expect(output, contains('permission denied by rider approval guard'));
  });

  test('distinguishes missing profile references from permission errors', () {
    final failure = AppFailure.from(
      const PostgrestException(
        message: 'Key (sender_id) is not present in table profiles',
        code: '23503',
      ),
    );

    expect(failure.code, 'database_reference_missing');
    expect(failure.action, AppFailureAction.retry);
    expect(failure.message, isNot(contains('permission')));
  });

  test('maps database schema errors to safe retry guidance', () {
    final failure = AppFailure.from(
      const PostgrestException(
        message: 'column orders.order_batch_id does not exist',
        code: '42703',
      ),
    );

    expect(failure.code, 'database_request_failed');
    expect(failure.action, AppFailureAction.retry);
    expect(failure.message, isNot(contains('order_batch_id')));
  });

  test('maps PostgREST connectivity failures to offline retry guidance', () {
    final failure = AppFailure.from(
      const PostgrestException(
        message: 'Failed to fetch from the database',
        code: 'PGRST000',
      ),
    );

    expect(failure.code, 'network_unavailable');
    expect(failure.message, contains('offline'));
    expect(failure.action, AppFailureAction.retry);
  });

  test('maps insufficient stock errors to cart recovery guidance', () {
    final failures = [
      const PostgrestException(
        message: 'One or more products are unavailable or out of stock',
        code: 'P0001',
      ),
      const PostgrestException(
        message: 'Insufficient stock for product product-id',
        code: 'P0001',
      ),
    ].map(AppFailure.from);

    for (final failure in failures) {
      expect(failure.code, 'product_out_of_stock');
      expect(failure.message, contains('Review your cart'));
    }
  });

  test(
    'maps Storage RLS denial to permission guidance, not session expiry',
    () {
      final failure = AppFailure.from(
        const StorageException(
          'Unauthorized',
          error: 'new row violates row-level security policy',
          statusCode: '403',
        ),
      );

      expect(failure.code, 'storage_permission_denied');
      expect(failure.action, AppFailureAction.retry);
      expect(failure.message, isNot(contains('session')));
    },
  );

  test('maps an expired Storage JWT to session recovery', () {
    final failure = AppFailure.from(
      const StorageException('Invalid JWT: token expired', statusCode: '401'),
    );

    expect(failure.code, 'auth_session_expired');
    expect(failure.action, AppFailureAction.refreshSession);
  });

  test('maps timeouts to a safe retry message', () {
    final failure = AppFailure.from(TimeoutException('raw timeout details'));

    expect(failure.code, 'request_timeout');
    expect(failure.message, isNot(contains('raw timeout details')));
  });

  test('stream logging preserves errors for Riverpod error states', () async {
    final error = StateError('channel disconnected');
    final stream = logStreamErrors(
      Stream<int>.error(error),
      operation: 'test.stream',
      context: {'orderId': 'order-1'},
    );

    await expectLater(stream.first, throwsA(same(error)));
  });

  testWidgets('error notice invokes its recovery action', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppErrorNotice(
            error: const FormatException('invalid response'),
            onAction: () => retried = true,
          ),
        ),
      ),
    );

    expect(find.textContaining('unexpected data'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(retried, isTrue);
  });

  test('maps GoogleSignInException codes to clear actionable failures', () {
    final canceled = AppFailure.from(
      const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'User canceled',
      ),
    );
    expect(canceled.code, 'google_sign_in_canceled');
    expect(canceled.message, contains('canceled'));

    final devConfig = AppFailure.from(
      const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: '[28444] Developer console is not set up correctly.',
      ),
    );
    expect(devConfig.code, 'google_sign_in_developer_config');
    expect(devConfig.message, contains('SHA-1'));

    final noCred = AppFailure.from(
      const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'No credential available: no credentials found',
      ),
    );
    expect(noCred.code, 'google_sign_in_no_credential');
    expect(noCred.message, contains('Google account'));

    final providerCfg = AppFailure.from(
      const GoogleSignInException(
        code: GoogleSignInExceptionCode.providerConfigurationError,
        description: 'Provider error',
      ),
    );
    expect(providerCfg.code, 'google_sign_in_provider_config');
    expect(providerCfg.message, contains('Google Play Services'));

    final platformNet = AppFailure.from(
      PlatformException(code: 'network_error', message: 'Request timed out'),
    );
    expect(platformNet.code, 'auth_network_unavailable');
  });

  test('maps Supabase OAuth AuthException details cleanly', () {
    final nonceMismatch = AppFailure.from(
      const AuthException(
        'Passed nonce and nonce in id_token should either both exist or not',
        statusCode: '400',
        code: 'bad_oauth_callback',
      ),
    );
    expect(nonceMismatch.code, 'auth_oidc_nonce_mismatch');
    expect(nonceMismatch.message, contains('nonce'));

    final audienceMismatch = AppFailure.from(
      const AuthException(
        'Unacceptable audience in id_token',
        statusCode: '400',
      ),
    );
    expect(audienceMismatch.code, 'auth_oidc_audience_mismatch');
    expect(audienceMismatch.message, contains('client ID'));

    final disabled = AppFailure.from(
      const AuthException(
        'Unsupported provider: provider is not enabled',
        statusCode: '400',
        code: 'provider_disabled',
      ),
    );
    expect(disabled.code, 'auth_provider_disabled');
    expect(disabled.message, contains('Supabase'));
  });

  test('distinguishes genuine Google cancel from provider aborts', () {
    const emptyCancel = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
    );
    expect(isUserGoogleSignInCancel(emptyCancel), isTrue);
    expect(AppFailure.from(emptyCancel).code, 'google_sign_in_canceled');

    const userCancel = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'activity is cancelled by the user.',
    );
    expect(isUserGoogleSignInCancel(userCancel), isTrue);
    expect(AppFailure.from(userCancel).code, 'google_sign_in_canceled');

    const reauthFailure = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: '[16] Account reauth failed.',
    );
    expect(isUserGoogleSignInCancel(reauthFailure), isFalse);
    final reauthAppFailure = AppFailure.from(reauthFailure);
    expect(reauthAppFailure.code, 'google_sign_in_reauth_failed');
    expect(reauthAppFailure.message, contains('SHA-1'));
    expect(reauthAppFailure.message, contains('[16] Account reauth failed.'));

    const devConfigCancel = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: '[28444] Developer console is not set up correctly.',
    );
    expect(isUserGoogleSignInCancel(devConfigCancel), isFalse);
    expect(
      AppFailure.from(devConfigCancel).code,
      'google_sign_in_developer_config',
    );

    const unknownAbort = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'Credential provider aborted request',
      details: 'status=12500',
    );
    expect(isUserGoogleSignInCancel(unknownAbort), isFalse);
    final unknownFailure = AppFailure.from(unknownAbort);
    expect(unknownFailure.code, 'google_sign_in_provider_aborted');
    expect(unknownFailure.message, contains('Credential provider aborted'));
    expect(unknownFailure.message, contains('status=12500'));
  });

  test('logAuthDiagnostic retains Google Sign-In diagnostic fields', () {
    final logs = <String>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) logs.add(message);
    };
    try {
      logAuthDiagnostic(
        operation: 'auth.sign_in_google',
        stage: 'provider_exception',
        context: {
          'provider': 'google',
          'code': 'canceled',
          'description': '[16] Account reauth failed.',
          'details': 'status=16',
          'webClientIdProjectNumber': '35537532087',
          'reusedInitialization': true,
        },
      );
    } finally {
      debugPrint = previousDebugPrint;
    }

    final output = logs.join('\n');
    expect(output, contains('"code":"canceled"'));
    expect(output, contains('[16] Account reauth failed.'));
    expect(output, contains('"details":"status=16"'));
    expect(output, contains('"webClientIdProjectNumber":"35537532087"'));
    expect(output, contains('"reusedInitialization":true'));
  });

  test('logs detailed GoogleSignInException and AuthException metadata', () {
    final logs = <String>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) logs.add(message);
    };
    try {
      logAppError(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.providerConfigurationError,
          description: 'Credential Manager provider unavailable',
          details: 'status=16',
        ),
        StackTrace.current,
        operation: 'auth.sign_in_google',
        context: {'provider': 'google', 'stage': 'authenticate_google'},
        includeCauseDetails: true,
      );
      logAppError(
        const AuthException(
          'Unacceptable audience in id_token',
          statusCode: '400',
          code: 'validation_failed',
        ),
        StackTrace.current,
        operation: 'auth.sign_in_google',
        context: {
          'provider': 'google',
          'stage': 'supabase_sign_in_with_id_token',
        },
        includeCauseDetails: true,
      );
    } finally {
      debugPrint = previousDebugPrint;
    }

    final output = logs.join('\n');
    expect(output, contains('"googleSignInCode":"providerConfigurationError"'));
    expect(output, contains('Credential Manager provider unavailable'));
    expect(output, contains('"stage":"authenticate_google"'));
    expect(output, contains('"authStatusCode":"400"'));
    expect(output, contains('"authCode":"validation_failed"'));
    expect(output, contains('Unacceptable audience in id_token'));
    expect(output, contains('auth.sign_in_google stack'));
  });
}
