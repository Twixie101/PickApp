import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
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

    if (error is AuthException) {
      final message = error.message.toLowerCase();
      if (message.contains('timeout') ||
          message.contains('network') ||
          message.contains('socket')) {
        return const AppFailure(
          code: 'auth_network_unavailable',
          message:
              'Could not reach the sign-in service. Check your connection and try again.',
        );
      }
      if (message.contains('refresh token') ||
          message.contains('session expired') ||
          message.contains('invalid token')) {
        return const AppFailure(
          code: 'auth_session_expired',
          message: 'Your session needs refreshing. Please try again.',
          action: AppFailureAction.refreshSession,
        );
      }
      if (message.contains('already registered')) {
        return const AppFailure(
          code: 'auth_already_registered',
          message: 'An account already exists for this email. Try signing in.',
        );
      }
      if (message.contains('email not confirmed')) {
        return const AppFailure(
          code: 'auth_email_unconfirmed',
          message: 'Confirm your email before signing in.',
        );
      }
      return const AppFailure(
        code: 'auth_failed',
        message: 'Sign-in failed. Check your details and try again.',
      );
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

  String get actionLabel => switch (action) {
    AppFailureAction.retry => 'Try again',
    AppFailureAction.refreshSession => 'Refresh session',
    AppFailureAction.checkPaymentStatus => 'Check payment status',
  };

  @override
  String toString() => message;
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

void logAppError(
  Object error,
  StackTrace stackTrace, {
  required String operation,
  Map<String, Object?> context = const {},
  bool includeCauseDetails = false,
}) {
  final failure = AppFailure.from(error);
  final safeContext = <String, Object?>{
    for (final entry in context.entries)
      if (const {
        'orderId',
        'vendorId',
        'riderId',
        'customerId',
        'productId',
        'reference',
        'searchRadiusKm',
      }.contains(entry.key))
        entry.key: entry.value,
  };
  final causeCode = error is PostgrestException ? error.code : null;
  debugPrint(
    jsonEncode({
      'scope': 'PickApp',
      'operation': operation,
      'errorType': error.runtimeType.toString(),
      if (causeCode != null) 'causeCode': causeCode,
      if (error is StorageException && kDebugMode) ...{
        'storageStatusCode': error.statusCode,
        'storageMessage': error.message,
        if (error.error != null) 'storageError': error.error,
      },
      if (includeCauseDetails && kDebugMode) 'causeMessage': error.toString(),
      'code': failure.code,
      'message': failure.message,
      ...safeContext,
    }),
  );
  if (kDebugMode) {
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
