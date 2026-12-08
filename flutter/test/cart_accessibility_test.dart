import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pickapp/features/customer/models/cart_item.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/screens/cart_screen.dart';
import 'package:pickapp/shared/models/user_model.dart';

void main() {
  testWidgets('cart remains usable with large text scaling', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final product = Product(
      id: 'product-1',
      vendorId: 'vendor-1',
      name: 'A product name that wraps over multiple lines',
      price: 12.5,
      stock: 5,
    );
    final item = CartItem(product: product, quantity: 2);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith((ref) => {item.lineId: item}),
        ],
        child: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: MaterialApp(home: CartScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Step 1 of 3 · Cart'), findsOneWidget);
    expect(find.text('Items subtotal'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Checkout'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Checkout'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid checkout taps push only one delivery form', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final observer = _CountingNavigatorObserver();
    final product = Product(
      id: 'product-1',
      vendorId: 'vendor-1',
      name: 'Test product',
      price: 12.5,
      stock: 5,
    );
    final item = CartItem(product: product, quantity: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith((ref) => {item.lineId: item}),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          navigatorObservers: [observer],
          home: const CartScreen(),
        ),
      ),
    );

    final pushesBeforeCheckout = observer.pushes;
    final checkoutButton = tester.widget<FilledButton>(
      find.byType(FilledButton),
    );
    checkoutButton.onPressed!();
    checkoutButton.onPressed!();

    expect(observer.pushes, pushesBeforeCheckout + 1);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('removing a cart line offers an undo action', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final product = Product(
      id: 'product-1',
      vendorId: 'vendor-1',
      name: 'Test product',
      price: 12.5,
      stock: 5,
    );
    final item = CartItem(product: product, quantity: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cartProvider.overrideWith((ref) => {item.lineId: item}),
        ],
        child: const MaterialApp(home: CartScreen()),
      ),
    );

    await tester.tap(find.byTooltip('Remove one'));
    await tester.pump();
    expect(find.text('Your cart is empty.'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(find.text('Test product'), findsOneWidget);
  });
}

class _CountingNavigatorObserver extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}
