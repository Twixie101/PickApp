import 'dart:async';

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
}
