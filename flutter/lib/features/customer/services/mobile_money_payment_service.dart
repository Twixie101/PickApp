import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:pickapp/shared/errors/app_failure.dart';

class MobileMoneyPaymentService {
  const MobileMoneyPaymentService({
    required http.Client client,
    required String baseUrl,
  }) : _client = client,
       _baseUrl = baseUrl;

  final http.Client _client;
  final String _baseUrl;

  Future<Map<String, dynamic>> requestGoodsPayment({
    required String accessToken,
    required String orderId,
    required String provider,
    required String phone,
    required double goodsAmountZmw,
    required String idempotencyKey,
  }) async {
    if (!const {'airtel_money', 'mtn_momo'}.contains(provider) ||
        !goodsAmountZmw.isFinite ||
        goodsAmountZmw <= 0 ||
        accessToken.trim().isEmpty ||
        orderId.trim().isEmpty ||
        phone.trim().isEmpty ||
        idempotencyKey.trim().isEmpty) {
      throw const AppFailure(
        code: 'invalid_payment_request',
        message: 'Payment details are incomplete. Review checkout and retry.',
      );
    }

    final baseUri = Uri.tryParse(_baseUrl);
    if (baseUri == null ||
        baseUri.scheme != 'https' ||
        baseUri.host.isEmpty ||
        baseUri.userInfo.isNotEmpty) {
      throw const AppFailure(
        code: 'payment_service_configuration_invalid',
        message: 'The payment service is not configured securely.',
      );
    }

    final response = await _client
        .post(
          baseUri.resolve('/payments/$provider/collect'),
          headers: {
            'authorization': 'Bearer $accessToken',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'orderId': orderId,
            'phone': phone,
            'amount': goodsAmountZmw.toStringAsFixed(2),
            'idempotencyKey': idempotencyKey,
          }),
        )
        .timeout(const Duration(seconds: 25));

    Map<String, dynamic>? payload;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) payload = decoded;
    } on FormatException {
      payload = null;
    }

    if (response.statusCode != 202 || payload == null) {
      final code = payload?['code'];
      final message = payload?['error'];
      throw AppFailure(
        code: code is String ? code : 'payment_request_failed',
        message: message is String
            ? message
            : 'The goods payment could not be started. Check its status and retry.',
        action: response.statusCode >= 500
            ? AppFailureAction.checkPaymentStatus
            : AppFailureAction.retry,
      );
    }

    final acceptedAmount = double.tryParse(payload['amount']?.toString() ?? '');
    if (acceptedAmount == null ||
        !acceptedAmount.isFinite ||
        (acceptedAmount - goodsAmountZmw).abs() >= 0.005) {
      throw const AppFailure(
        code: 'payment_amount_mismatch',
        message:
            'The payment amount did not match the goods total. No rider fee was charged.',
        action: AppFailureAction.checkPaymentStatus,
      );
    }
    return payload;
  }
}
