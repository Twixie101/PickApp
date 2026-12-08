import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pickapp/features/customer/services/mobile_money_payment_service.dart';
import 'package:pickapp/shared/errors/app_failure.dart';

void main() {
  test(
    'collection sends the goods subtotal without adding rider fees',
    () async {
      http.Request? sentRequest;
      final service = MobileMoneyPaymentService(
        client: MockClient((request) async {
          sentRequest = request;
          return http.Response(
            jsonEncode({
              'paymentId': 'payment-1',
              'amount': 85.50,
              'status': 'pending',
            }),
            202,
          );
        }),
        baseUrl: 'https://api.pickapp.test',
      );

      await service.requestGoodsPayment(
        accessToken: 'session-token',
        orderId: 'order-1',
        provider: 'mtn_momo',
        phone: '+260971234567',
        goodsAmountZmw: 85.5,
        idempotencyKey: 'goods-payment-1',
      );

      expect(sentRequest!.url.path, '/payments/mtn_momo/collect');
      expect(sentRequest!.headers['authorization'], 'Bearer session-token');
      expect(jsonDecode(sentRequest!.body), {
        'orderId': 'order-1',
        'phone': '+260971234567',
        'amount': '85.50',
        'idempotencyKey': 'goods-payment-1',
      });
    },
  );

  test(
    'rejects a collection response with an amount that includes other fees',
    () async {
      final service = MobileMoneyPaymentService(
        client: MockClient(
          (_) async => http.Response(jsonEncode({'amount': 105.50}), 202),
        ),
        baseUrl: 'https://api.pickapp.test',
      );

      await expectLater(
        service.requestGoodsPayment(
          accessToken: 'session-token',
          orderId: 'order-1',
          provider: 'airtel_money',
          phone: '+260971234567',
          goodsAmountZmw: 85.5,
          idempotencyKey: 'goods-payment-2',
        ),
        throwsA(
          isA<AppFailure>().having(
            (failure) => failure.code,
            'code',
            'payment_amount_mismatch',
          ),
        ),
      );
    },
  );
}
