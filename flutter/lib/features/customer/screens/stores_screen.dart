import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/customer/models/cart_actions.dart';
import 'package:pickapp/features/customer/providers/customer_providers.dart';
import 'package:pickapp/features/customer/screens/cart_screen.dart';
import 'package:pickapp/features/customer/screens/payment_delivery_screen.dart';
import 'package:pickapp/features/customer/widgets/product_variant_options.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';

class StoresScreen extends ConsumerStatefulWidget {
  const StoresScreen({super.key});

  @override
  ConsumerState<StoresScreen> createState() => _StoresScreenState();
}

class _StoresScreenState extends ConsumerState<StoresScreen> {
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
    final stores = ref.watch(storeDirectoryProvider);
    final cart = ref.watch(cartProvider);
    final cartCount = cart.values.fold<int>(
      0,
      (total, item) => total + item.quantity,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Stores'),
        actions: [
          IconButton(
            tooltip: 'Open cart',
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
      body: stores.when(
        loading: () => const Center(
          child: PickAppTruckLoader(message: 'Loading local stores'),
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
                retry: () => ref.invalidate(storeDirectoryProvider),
              ),
            ),
          ),
        ),
        data: (items) {
          final categories = <String>{
            'All',
            ...items
                .map((store) => store.primaryCategory?.trim())
                .whereType<String>()
                .where((category) => category.isNotEmpty),
          }.toList();
          final filtered = items.where((store) {
            final query = _query.toLowerCase();
            final matchesQuery =
                query.isEmpty ||
                store.name.toLowerCase().contains(query) ||
                (store.tagline ?? '').toLowerCase().contains(query) ||
                store.zone.toLowerCase().contains(query) ||
                (store.primaryCategory ?? '').toLowerCase().contains(query);
            return matchesQuery &&
                (_category == 'All' || store.primaryCategory == _category);
          }).toList();
          return RefreshIndicator(
            onRefresh: () => ref.refresh(storeDirectoryProvider.future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                SearchBar(
                  controller: _searchController,
                  hintText: 'Search stores or categories',
                  leading: const Icon(Icons.search),
                  onChanged: (value) => setState(() => _query = value.trim()),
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
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 42,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: categories.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final category = categories[index];
                      return ChoiceChip(
                        label: Text(category),
                        selected: _category == category,
                        onSelected: (_) => setState(() => _category = category),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                if (filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: Center(child: Text('No stores match your search.')),
                  )
                else
                  for (final store in filtered)
                    _StoreCard(
                      store: store,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => StorefrontScreen(store: store),
                        ),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class StorefrontScreen extends ConsumerStatefulWidget {
  const StorefrontScreen({super.key, required this.store});

  final Vendor store;

  @override
  ConsumerState<StorefrontScreen> createState() => _StorefrontScreenState();
}

class _StorefrontScreenState extends ConsumerState<StorefrontScreen> {
  String _category = 'All';

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(storeProductsProvider(widget.store.id));
    final cart = ref.watch(cartProvider);
    final cartCount = cart.values.fold<int>(
      0,
      (total, item) => total + item.quantity,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.store.name),
        actions: [
          IconButton(
            tooltip: 'Open cart',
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
      body: products.when(
        loading: () => const Center(
          child: PickAppTruckLoader(message: 'Loading storefront'),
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
                retry: () =>
                    ref.invalidate(storeProductsProvider(widget.store.id)),
              ),
            ),
          ),
        ),
        data: (items) {
          final categories = <String>{
            'All',
            ...items.map((product) => product.category),
          }.toList();
          final visible = _category == 'All'
              ? items
              : items
                    .where((product) => product.category == _category)
                    .toList();
          return RefreshIndicator(
            onRefresh: () =>
                ref.refresh(storeProductsProvider(widget.store.id).future),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _StoreHeader(store: widget.store)),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 50,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: categories.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final category = categories[index];
                        return ChoiceChip(
                          label: Text(category),
                          selected: _category == category,
                          onSelected: (_) =>
                              setState(() => _category = category),
                        );
                      },
                    ),
                  ),
                ),
                if (visible.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: Text('No products in this category.')),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.all(16),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 240,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.72,
                          ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _StoreProductCard(
                          product: visible[index],
                          isStoreOpen: widget.store.isOpen,
                          onAdd: () => _addToCart(visible[index]),
                        ),
                        childCount: visible.length,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
      bottomNavigationBar: cartCount == 0
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const PaymentDeliveryScreen(),
                    ),
                  ),
                  child: Text('Checkout · $cartCount items'),
                ),
              ),
            ),
    );
  }

  Future<void> _addToCart(Product product) async {
    final options = await chooseProductOptions(context, product.variantSchema);
    if (!mounted || options == null) return;
    if (!addProductToCart(ref, product, selectedOptions: options)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No more stock is available')),
      );
    }
  }
}

class _StoreCard extends StatelessWidget {
  const _StoreCard({required this.store, required this.onTap});

  final Vendor store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 132,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _networkImage(store.bannerUrl, Icons.storefront_outlined),
                  Positioned(
                    left: 12,
                    bottom: 12,
                    child: _StoreLogo(url: store.logoUrl, radius: 25),
                  ),
                  Positioned(
                    right: 12,
                    top: 12,
                    child: _OpenBadge(isOpen: store.isOpen),
                  ),
                ],
              ),
            ),
            ListTile(
              title: Text(store.name),
              subtitle: Text(
                [
                  if (store.primaryCategory?.isNotEmpty == true)
                    store.primaryCategory!,
                  if (store.tagline?.isNotEmpty == true) store.tagline!,
                  store.zone,
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }
}

class _StoreHeader extends StatelessWidget {
  const _StoreHeader({required this.store});

  final Vendor store;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 170,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: _networkImage(store.bannerUrl, Icons.storefront_outlined),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _StoreLogo(url: store.logoUrl, radius: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      store.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (store.tagline?.isNotEmpty == true)
                      Text(
                        store.tagline!,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                  ],
                ),
              ),
              _OpenBadge(isOpen: store.isOpen),
            ],
          ),
          if (store.primaryCategory?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text(
              '${store.primaryCategory} · ${store.zone}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StoreProductCard extends StatelessWidget {
  const _StoreProductCard({
    required this.product,
    required this.isStoreOpen,
    required this.onAdd,
  });

  final Product product;
  final bool isStoreOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: product.imageUrl == null
                ? ColoredBox(
                    color: theme.colorScheme.surfaceContainerHigh,
                    child: Icon(
                      Icons.shopping_basket_outlined,
                      color: theme.colorScheme.onSurfaceVariant,
                      size: 42,
                    ),
                  )
                : Image.network(
                    product.imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => ColoredBox(
                      color: theme.colorScheme.surfaceContainerHigh,
                      child: const Icon(Icons.broken_image_outlined),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${product.category} · ',
                        style: theme.textTheme.bodySmall,
                      ),
                      TextSpan(
                        text: 'K ${product.price.toStringAsFixed(2)}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                FilledButton.icon(
                  onPressed: product.stock > 0 && isStoreOpen ? onAdd : null,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    !isStoreOpen
                        ? 'Store closed'
                        : product.stock == 0
                        ? 'Out of stock'
                        : 'Add to cart',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StoreLogo extends StatelessWidget {
  const _StoreLogo({required this.url, required this.radius});

  final String? url;
  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    backgroundImage: url == null || url!.isEmpty ? null : NetworkImage(url!),
    child: url == null || url!.isEmpty
        ? Icon(
            Icons.storefront_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          )
        : null,
  );
}

class _OpenBadge extends StatelessWidget {
  const _OpenBadge({required this.isOpen});

  final bool isOpen;

  @override
  Widget build(BuildContext context) => Chip(
    visualDensity: VisualDensity.compact,
    avatar: Icon(
      isOpen ? Icons.check_circle_outline : Icons.do_not_disturb_on,
      size: 17,
      color: isOpen
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    label: Text(isOpen ? 'Open' : 'Closed'),
  );
}

Widget _networkImage(String? url, IconData fallback) {
  return url == null || url.isEmpty
      ? Builder(
          builder: (context) => ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: Icon(
              fallback,
              size: 42,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        )
      : Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: Icon(
              fallback,
              size: 42,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
}
