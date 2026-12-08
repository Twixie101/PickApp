import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/notifications/order_push_service.dart';

class OrderPushInitializer extends ConsumerStatefulWidget {
  const OrderPushInitializer({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<OrderPushInitializer> createState() =>
      _OrderPushInitializerState();
}

class _OrderPushInitializerState extends ConsumerState<OrderPushInitializer> {
  late final OrderPushService _pushService;
  String? _userId;
  bool _hasSynced = false;

  @override
  void initState() {
    super.initState();
    _pushService = ref.read(orderPushServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncUser(ref.read(authProvider).valueOrNull?.id);
    });
  }

  void _syncUser(String? userId) {
    if (_hasSynced && _userId == userId) return;
    _hasSynced = true;
    _userId = userId;
    unawaited(_pushService.setUser(userId));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (_, next) => _syncUser(next.valueOrNull?.id));
    return widget.child;
  }

  @override
  void dispose() {
    unawaited(_pushService.setUser(null));
    super.dispose();
  }
}
