import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/features/notifications/order_notification_payload.dart';
import 'package:pickapp/shared/errors/app_failure.dart';

typedef OpenOrderNotification = void Function(OrderNotificationPayload payload);

final orderPushServiceProvider = Provider<OrderPushService>(
  (ref) => OrderPushService(),
);

class OrderPushService {
  OrderPushService({SupabaseClient? client}) : _client = client;

  static const _firebaseEnabled = bool.fromEnvironment(
    'FCM_ENABLED',
    defaultValue: false,
  );
  static final Map<String, int> _activeOrderScreens = {};

  static void activateOrderScreen(String orderId) {
    _activeOrderScreens.update(
      orderId,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }

  static void deactivateOrderScreen(String orderId) {
    final count = _activeOrderScreens[orderId];
    if (count == null) return;
    if (count <= 1) {
      _activeOrderScreens.remove(orderId);
    } else {
      _activeOrderScreens[orderId] = count - 1;
    }
  }

  final SupabaseClient? _client;
  SupabaseClient get client => _client ?? Supabase.instance.client;

  GlobalKey<NavigatorState>? _navigatorKey;
  OpenOrderNotification? _openOrder;
  RealtimeChannel? _notificationChannel;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  final Set<String> _presentedNotificationIds = {};
  String? _userId;
  String? _deviceToken;
  String? _startingUserId;

  void configure({
    required GlobalKey<NavigatorState> navigatorKey,
    required OpenOrderNotification openOrder,
  }) {
    _navigatorKey = navigatorKey;
    _openOrder = openOrder;
  }

  Future<void> setUser(String? userId) async {
    if (_userId == userId || _startingUserId == userId) return;
    _startingUserId = userId;
    try {
      await _stopCurrentUser();
      _userId = userId;
      if (userId == null) return;

      _listenForInAppNotifications(userId);
      if (_firebaseEnabled) await _startFirebase(userId);
    } finally {
      _startingUserId = null;
    }
  }

  Future<void> _stopCurrentUser() async {
    await _tokenRefreshSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _tokenRefreshSubscription = null;
    _foregroundSubscription = null;
    _openedSubscription = null;

    final oldToken = _deviceToken;
    _deviceToken = null;
    if (oldToken != null && _userId != null) {
      try {
        await client.rpc(
          'unregister_order_push_token',
          params: {'p_token': oldToken},
        );
      } catch (error, stackTrace) {
        logAppError(
          error,
          stackTrace,
          operation: 'notifications.unregister_token',
          context: {'userId': _userId!},
          includeCauseDetails: true,
        );
      }
    }

    final channel = _notificationChannel;
    _notificationChannel = null;
    if (channel != null) await client.removeChannel(channel);
    _userId = null;
  }

  void _listenForInAppNotifications(String userId) {
    _notificationChannel = client
        .channel('order-notifications-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'order_notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (payload) {
            final notification = payload.newRecord;
            final notificationPayload = OrderNotificationPayload.tryParse({
              'notificationId': notification['id'],
              'orderId': notification['order_id'],
              'targetScreen': notification['target_screen'],
            });
            if (notificationPayload == null) return;
            _presentInApp(
              notificationPayload,
              title: notification['title']?.toString() ?? 'Order update',
              body: notification['body']?.toString() ?? '',
            );
          },
        )
        .subscribe((status, error) {
          if (status == RealtimeSubscribeStatus.channelError && error != null) {
            logAppError(
              error,
              StackTrace.current,
              operation: 'notifications.realtime_subscribe',
              context: {'userId': userId},
              includeCauseDetails: true,
            );
          }
        });
  }

  Future<void> _startFirebase(String userId) async {
    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
        final payload = OrderNotificationPayload.tryParse(message.data);
        if (payload == null) return;
        _presentInApp(
          payload,
          title: message.notification?.title ?? 'Order update',
          body: message.notification?.body ?? '',
        );
      });
      _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
        _handleOpenedMessage,
      );
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) _handleOpenedMessage(initialMessage);

      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (permission.authorizationStatus == AuthorizationStatus.denied) return;

      _tokenRefreshSubscription = messaging.onRegistered.listen((token) {
        if (_userId == userId) unawaited(_registerToken(userId, token));
      });
      await messaging.register();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'notifications.firebase_initialize',
        context: {'userId': userId},
        includeCauseDetails: true,
      );
    }
  }

  Future<void> _registerToken(String userId, String token) async {
    try {
      final previousToken = _deviceToken;
      if (previousToken != null && previousToken != token) {
        await client.rpc(
          'unregister_order_push_token',
          params: {'p_token': previousToken},
        );
      }
      await client.rpc(
        'register_order_push_token',
        params: {'p_token': token, 'p_platform': _platformName},
      );
      _deviceToken = token;
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'notifications.register_token',
        context: {'userId': userId},
        includeCauseDetails: true,
      );
    }
  }

  String get _platformName {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'other',
    };
  }

  void _handleOpenedMessage(RemoteMessage message) {
    final payload = OrderNotificationPayload.tryParse(message.data);
    if (payload == null) return;
    unawaited(_markRead(payload.notificationId));
    _openOrder?.call(payload);
  }

  void _presentInApp(
    OrderNotificationPayload payload, {
    required String title,
    required String body,
  }) {
    unawaited(_markRead(payload.notificationId));
    if (!_presentedNotificationIds.add(payload.notificationId)) return;
    if (_presentedNotificationIds.length > 100) {
      _presentedNotificationIds.remove(_presentedNotificationIds.first);
    }
    if (!shouldShowOrderNotification(
      payload: payload,
      activeOrderId: _activeOrderScreens.containsKey(payload.orderId)
          ? payload.orderId
          : null,
    )) {
      return;
    }

    final context = _navigatorKey?.currentContext;
    if (context == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            if (body.isNotEmpty) Text(body),
          ],
        ),
        action: SnackBarAction(
          label: 'View',
          onPressed: () => _openOrder?.call(payload),
        ),
      ),
    );
  }

  Future<void> _markRead(String notificationId) async {
    final userId = _userId;
    if (userId == null) return;
    try {
      await client
          .from('order_notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', notificationId)
          .eq('user_id', userId)
          .isFilter('read_at', null);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'notifications.mark_read',
        context: {'notificationId': notificationId},
        includeCauseDetails: true,
      );
    }
  }
}
