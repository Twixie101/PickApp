import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/customer/models/cart_actions.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/screens/cart_screen.dart';
import 'package:pickapp/features/customer/screens/custom_delivery_screen.dart';
import 'package:pickapp/features/customer/screens/customer_orders_screen.dart';
import 'package:pickapp/features/customer/screens/payment_delivery_screen.dart';
import 'package:pickapp/features/customer/screens/stores_screen.dart';
import 'package:pickapp/features/customer/widgets/product_variant_options.dart';
import 'package:pickapp/features/widgets/account_menu_drawer.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, required this.customerId});

  final String customerId;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const _categories = ['All', 'Market', 'Food', 'Shops', 'Essentials'];
  final _searchController = TextEditingController();
  String _query = '';
  String _category = 'All';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(catalogProvider);
    final cart = ref.watch(cartProvider);
    final cartCount = cart.values.fold<int>(
      0,
      (total, item) => total + item.quantity,
    );
    final subtotal = ref.watch(cartTotalProvider);

    return Scaffold(
      drawer: AccountMenuDrawer(
        role: UserRole.customer,
        customerId: widget.customerId,
        onOrders: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CustomerOrdersScreen(customerId: widget.customerId),
          ),
        ),
        onCart: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const CartScreen())),
        onUnlistedStore: () => _openOrderMode(OrderType.externalMerchant),
        onHomeToHome: () => _openOrderMode(OrderType.peerToPeer),
      ),
      appBar: AppBar(
        title: Image.asset(
          'assets/branding/pickapp_wordmark.jpg',
          height: 44,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => const Text('PickApp'),
        ),
        actions: [
          IconButton(
            tooltip: 'Browse stores',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const StoresScreen()),
            ),
            icon: const Icon(Icons.storefront_outlined),
          ),
          IconButton(
            tooltip: 'My orders',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    CustomerOrdersScreen(customerId: widget.customerId),
              ),
            ),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
          IconButton(
            tooltip: 'Cart ($cartCount items)',
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const CartScreen())),
            icon: Badge(
              isLabelVisible: cartCount > 0,
              label: Text('$cartCount'),
              child: const Icon(Icons.shopping_bag_outlined),
            ),
          ),
        ],
      ),
      body: catalog.when(
        loading: () => const Center(
          child: PickAppTruckLoader(message: 'Loading the market'),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppErrorNotice(
              error: error,
              onAction: () => recoverAppFailure(
                error,
                refreshSession: () =>
                    ref.read(authProvider.notifier).refreshSession(),
                retry: () => ref.invalidate(catalogProvider),
              ),
            ),
          ),
        ),
        data: (products) {
          final filtered = products.where(_matchesFilter).toList();
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => ref.refresh(catalogProvider.future),
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Good things, close to home',
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Shop Lusaka markets and local stores.',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                              const SizedBox(height: 16),
                              SearchBar(
                                controller: _searchController,
                                hintText: 'Search products or shops',
                                leading: const Icon(Icons.search),
                                trailing: [
                                  if (_query.isNotEmpty)
                                    IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _query = '');
                                      },
                                      icon: const Icon(Icons.close),
                                    ),
                                ],
                                onChanged: (value) =>
                                    setState(() => _query = value.trim()),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: _QuickServiceCard(
                                      icon: Icons.store_mall_directory_outlined,
                                      title: 'Unlisted store',
                                      subtitle: 'Shop anywhere',
                                      onTap: () => _openOrderMode(
                                        OrderType.externalMerchant,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _QuickServiceCard(
                                      icon: Icons.home_outlined,
                                      title: 'Home-to-home',
                                      subtitle: 'Send a parcel',
                                      onTap: () =>
                                          _openOrderMode(OrderType.peerToPeer),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 42,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _categories.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (context, index) {
                                    final category = _categories[index];
                                    return ChoiceChip(
                                      label: Text(category),
                                      selected: _category == category,
                                      onSelected: (_) =>
                                          setState(() => _category = category),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                '${filtered.length} nearby finds',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (filtered.isEmpty)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Text('No products match your search.'),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          sliver: SliverLayoutBuilder(
                            builder: (context, constraints) {
                              final width = constraints.crossAxisExtent;
                              final columns = width >= 920
                                  ? 4
                                  : width >= 640
                                  ? 3
                                  : 2;
                              return SliverGrid(
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: columns,
                                      mainAxisSpacing: 12,
                                      crossAxisSpacing: 12,
                                      childAspectRatio: width < 380
                                          ? 0.58
                                          : 0.67,
                                    ),
                                delegate: SliverChildBuilderDelegate((
                                  context,
                                  index,
                                ) {
                                  final product = filtered[index];
                                  return _ProductCard(
                                    product: product,
                                    quantityInCart: cart.values
                                        .where(
                                          (item) =>
                                              item.product.id == product.id,
                                        )
                                        .fold<int>(
                                          0,
                                          (count, item) =>
                                              count + item.quantity,
                                        ),
                                    onAdd: () => _addToCart(product),
                                    onOrderNow: () => _orderNow(product),
                                  );
                                }, childCount: filtered.length),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (cartCount > 0)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _openPayment,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  '$cartCount items · Checkout',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'K ${subtotal.toStringAsFixed(2)}',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onPrimary,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  bool _matchesFilter(Product product) {
    final search = _query.toLowerCase();
    final matchesSearch =
        search.isEmpty ||
        product.name.toLowerCase().contains(search) ||
        (product.vendorName ?? '').toLowerCase().contains(search) ||
        (product.vendorZone ?? '').toLowerCase().contains(search) ||
        product.category.toLowerCase().contains(search);
    if (!matchesSearch || _category == 'All') return matchesSearch;

    final category = product.category.toLowerCase();
    final zone = (product.vendorZone ?? '').toLowerCase();
    return switch (_category) {
      'Market' =>
        category.contains('market') ||
            zone.contains('market') ||
            zone == 'soweto',
      'Food' => category.contains('food') || category.contains('grocery'),
      'Shops' =>
        category.contains('shop') ||
            category.contains('boutique') ||
            category.contains('clothing'),
      'Essentials' =>
        category.contains('essential') || category.contains('household'),
      _ => true,
    };
  }

  void _openOrderMode(OrderType mode) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomDeliveryScreen(initialMode: mode),
      ),
    );
  }

  Future<bool> _addToCart(Product product) async {
    final options = await chooseProductOptions(context, product.variantSchema);
    if (!mounted || options == null) return false;
    if (!addProductToCart(ref, product, selectedOptions: options)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No more stock is available')),
      );
      return false;
    }
    return true;
  }

  Future<void> _orderNow(Product product) async {
    if (!await _addToCart(product) || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PaymentDeliveryScreen()),
    );
  }

  void _openPayment() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PaymentDeliveryScreen()),
    );
  }
}

class _QuickServiceCard extends StatelessWidget {
  const _QuickServiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge,
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.quantityInCart,
    required this.onAdd,
    required this.onOrderNow,
  });

  final Product product;
  final int quantityInCart;
  final VoidCallback onAdd;
  final VoidCallback onOrderNow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (product.imageUrl case final imageUrl?)
                  Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _imagePlaceholder(theme),
                  )
                else
                  _imagePlaceholder(theme),
                Positioned(
                  top: 8,
                  left: 8,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      child: Text(
                        '20–40 min',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
                if (quantityInCart > 0)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: CircleAvatar(
                      radius: 13,
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      child: Text(
                        '$quantityInCart',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  product.vendorName ?? 'Local vendor',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'K ${product.price.toStringAsFixed(2)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 7),
                FilledButton.icon(
                  onPressed: product.stock > quantityInCart ? onAdd : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.add_shopping_cart, size: 18),
                  label: Text(
                    product.stock == 0 ? 'Out of stock' : 'Add to cart',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: product.stock > 0 ? onOrderNow : null,
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.onSurfaceVariant,
                    minimumSize: const Size.fromHeight(40),
                  ),
                  child: const Text('Order now'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _imagePlaceholder(ThemeData theme) => ColoredBox(
    color: theme.colorScheme.surfaceContainerHigh,
    child: Icon(
      Icons.shopping_basket_outlined,
      size: 42,
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );
}
