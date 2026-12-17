import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/vendor/providers/vendor_providers.dart';
import 'package:pickapp/features/vendor/models/product_variant_schema.dart';
import 'package:pickapp/features/widgets/account_menu_drawer.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/services/supabase_storage_service.dart';
import 'package:pickapp/shared/utils/image_compressor.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class VendorHomeScreen extends ConsumerStatefulWidget {
  const VendorHomeScreen({super.key});

  @override
  ConsumerState<VendorHomeScreen> createState() => _VendorHomeScreenState();
}

class _VendorHomeScreenState extends ConsumerState<VendorHomeScreen> {
  bool _isUpdatingStatus = false;

  @override
  Widget build(BuildContext context) {
    final vendorState = ref.watch(currentVendorProvider);
    return vendorState.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Vendor portal')),
        body: const Center(
          child: PickAppTruckLoader(message: 'Opening your shop'),
        ),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('Vendor portal')),
        body: _LoadError(
          error: error,
          refreshSession: () =>
              ref.read(authProvider.notifier).refreshSession(),
          onRetry: () => ref.invalidate(currentVendorProvider),
        ),
      ),
      data: (vendor) {
        if (vendor == null) {
          final currentUserId = Supabase.instance.client.auth.currentUser?.id;
          return Scaffold(
            drawer: const AccountMenuDrawer(role: UserRole.vendor),
            appBar: AppBar(title: const Text('Vendor portal')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.storefront_outlined,
                      size: 48,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'No shop profile yet',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Set up your shop details to start listing items and '
                      'receiving orders on PickApp.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: currentUserId == null
                          ? null
                          : () => _showCreateShopSheet(currentUserId),
                      icon: const Icon(Icons.add_business_outlined),
                      label: const Text('Create shop profile'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return _buildPortal(context, vendor);
      },
    );
  }

  Widget _buildPortal(BuildContext context, Vendor vendor) {
    final approvalNotice = switch (vendor.approvalStatus) {
      'pending' =>
        'Your storefront is awaiting admin approval. Products become visible '
            'to customers after approval when the shop is open and items are in stock.',
      'suspended' =>
        'Your storefront is suspended and hidden from customers. Contact '
            'PickApp support for help.',
      _ => null,
    };
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        drawer: const AccountMenuDrawer(role: UserRole.vendor),
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                vendor.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                '${vendor.zone} · ${vendor.address}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Edit storefront',
              onPressed: () => _showEditStorefrontSheet(vendor),
              icon: const Icon(Icons.storefront_outlined),
            ),
            if (_isUpdatingStatus)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(vendor.isOpen ? 'Open' : 'Closed'),
                  Switch.adaptive(
                    value: vendor.isOpen,
                    onChanged: (value) => _setActive(vendor.id, value),
                  ),
                ],
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Orders', icon: Icon(Icons.receipt_long_outlined)),
              Tab(text: 'Inventory', icon: Icon(Icons.inventory_2_outlined)),
            ],
          ),
        ),
        body: Column(
          children: [
            if (approvalNotice != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 20,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        approvalNotice,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(
                            context,
                          ).colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  _OrdersTab(vendorId: vendor.id),
                  _InventoryTab(vendorId: vendor.id),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddProductSheet(vendor.id),
          icon: const Icon(Icons.add),
          label: const Text('Add item'),
        ),
      ),
    );
  }

  Future<void> _showCreateShopSheet(String ownerId) async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _CreateShopSheet(
        onSave:
            ({
              required name,
              required zone,
              required address,
              required isActive,
            }) async {
              await ref
                  .read(vendorRepositoryProvider)
                  .createVendorProfile(
                    ownerId: ownerId,
                    name: name,
                    zone: zone,
                    address: address,
                    isActive: isActive,
                  );
              ref.invalidate(currentVendorProvider);
            },
      ),
    );

    if (created == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Shop profile created')));
    }
  }

  Future<void> _setActive(String vendorId, bool isActive) async {
    setState(() => _isUpdatingStatus = true);
    try {
      await ref
          .read(vendorRepositoryProvider)
          .setVendorOpen(vendorId: vendorId, isOpen: isActive);
      ref.invalidate(currentVendorProvider);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'vendor.update_open',
        context: {'vendorId': vendorId},
      );
      if (mounted) _showError(AppFailure.from(error).message);
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  Future<void> _showAddProductSheet(String vendorId) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _AddProductSheet(
        onSave:
            ({
              required name,
              required category,
              required price,
              required stock,
              required imageFile,
              required variantSchema,
              description,
            }) async {
              final compressedPath = await ImageCompressor.compress(
                imageFile,
                maxWidth: 1024,
                maxHeight: 1024,
                quality: 85,
              );
              final imageUrl = await SupabaseStorageService.uploadProductImage(
                vendorId: vendorId,
                file: File(compressedPath),
              );
              await ref
                  .read(vendorRepositoryProvider)
                  .createProduct(
                    vendorId: vendorId,
                    name: name,
                    category: category,
                    price: price,
                    stock: stock,
                    imageUrl: imageUrl,
                    description: description,
                    variantSchema: variantSchema,
                  );
              ref.invalidate(vendorProductsProvider(vendorId));
            },
      ),
    );
  }

  Future<void> _showEditStorefrontSheet(Vendor vendor) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _EditStorefrontSheet(
        vendor: vendor,
        onSave: (logoFile, bannerFile, tagline, category) async {
          String? logoUrl;
          String? bannerUrl;
          if (logoFile != null) {
            final compressedPath = await ImageCompressor.compress(
              logoFile,
              maxWidth: 1024,
              maxHeight: 1024,
              quality: 85,
            );
            logoUrl = await SupabaseStorageService.uploadAvatar(
              userId: vendor.ownerId,
              file: File(compressedPath),
            );
          }
          if (bannerFile != null) {
            final compressedPath = await ImageCompressor.compress(
              bannerFile,
              maxWidth: 1600,
              maxHeight: 900,
              quality: 85,
            );
            bannerUrl = await SupabaseStorageService.uploadStoreBanner(
              vendorId: vendor.id,
              file: File(compressedPath),
            );
          }
          await ref
              .read(vendorRepositoryProvider)
              .updateVendorPresentation(
                vendorId: vendor.id,
                ownerId: vendor.ownerId,
                logoUrl: logoUrl,
                bannerUrl: bannerUrl,
                tagline: tagline,
                primaryCategory: category,
              );
          await ref.read(authProvider.notifier).reloadProfile();
          ref.invalidate(currentVendorProvider);
        },
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _OrdersTab extends ConsumerWidget {
  const _OrdersTab({required this.vendorId});

  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersState = ref.watch(vendorOrdersProvider(vendorId));
    return ordersState.when(
      loading: () => const Center(
        child: PickAppTruckLoader(message: 'Loading vendor orders'),
      ),
      error: (error, _) => _LoadError(
        error: error,
        refreshSession: () => ref.read(authProvider.notifier).refreshSession(),
        onRetry: () => ref.invalidate(vendorOrdersProvider(vendorId)),
      ),
      data: (orders) {
        final activeOrders = orders.where(_isActiveOrder).toList();
        final volume = orders
            .where((order) => order.status != OrderStatus.cancelled)
            .fold<double>(0, (total, order) => total + order.vendorAmountZmw);
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(vendorOrdersProvider(vendorId)),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'Active orders',
                      value: '${activeOrders.length}',
                      icon: Icons.pending_actions_outlined,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _MetricCard(
                      label: 'Vendor volume',
                      value: 'K ${volume.toStringAsFixed(2)}',
                      icon: Icons.account_balance_wallet_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (activeOrders.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 36),
                  child: Center(child: Text('No active orders right now.')),
                )
              else
                ...activeOrders.map((order) => _VendorOrderCard(order: order)),
            ],
          ),
        );
      },
    );
  }

  bool _isActiveOrder(Order order) =>
      order.status != OrderStatus.cancelled &&
      order.deliveryStatus != DeliveryStatus.delivered;
}

class _VendorOrderCard extends StatelessWidget {
  const _VendorOrderCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final shortId = order.id.length > 8 ? order.id.substring(0, 8) : order.id;
    final status = switch (order.deliveryStatus) {
      DeliveryStatus.pending => 'Pending',
      DeliveryStatus.accepted => 'Accepted',
      DeliveryStatus.pickingUp => 'Picking up',
      DeliveryStatus.inTransit => 'In transit',
      DeliveryStatus.delivered => 'Delivered',
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Order $shortId',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  'K ${order.vendorAmountZmw.toStringAsFixed(2)}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Status: $status'),
            const SizedBox(height: 4),
            Text(
              order.deliveryAddress.trim().isEmpty
                  ? 'No delivery address provided'
                  : order.deliveryAddress,
            ),
            const SizedBox(height: 4),
            Text(
              order.riderId == null ? 'Rider not assigned' : 'Rider assigned',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InventoryTab extends ConsumerWidget {
  const _InventoryTab({required this.vendorId});

  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsState = ref.watch(vendorProductsProvider(vendorId));
    return productsState.when(
      loading: () =>
          const Center(child: PickAppTruckLoader(message: 'Loading inventory')),
      error: (error, _) => _LoadError(
        error: error,
        refreshSession: () => ref.read(authProvider.notifier).refreshSession(),
        onRetry: () => ref.invalidate(vendorProductsProvider(vendorId)),
      ),
      data: (products) => RefreshIndicator(
        onRefresh: () async {
          final _ = await ref.refresh(vendorProductsProvider(vendorId).future);
        },
        child: products.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 100),
                  Center(child: Text('No inventory yet. Add your first item.')),
                ],
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                itemCount: products.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final product = products[index];
                  return Card(
                    child: ListTile(
                      title: Text(product.name),
                      subtitle: Text.rich(
                        TextSpan(
                          style: Theme.of(context).textTheme.bodyMedium,
                          children: [
                            TextSpan(
                              text: 'K ${product.price.toStringAsFixed(2)}',
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                            TextSpan(
                              text:
                                  ' · Stock: ${product.stock} · ${product.category}',
                            ),
                          ],
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Edit item',
                            onPressed: () =>
                                _showEditProductSheet(context, ref, product),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'Decrease stock',
                            onPressed: product.stock <= 0
                                ? null
                                : () => _changeStock(
                                    context,
                                    ref,
                                    product.id,
                                    product.stock - 1,
                                  ),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          IconButton(
                            tooltip: 'Increase stock',
                            onPressed: () => _changeStock(
                              context,
                              ref,
                              product.id,
                              product.stock + 1,
                            ),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _showEditProductSheet(
    BuildContext context,
    WidgetRef ref,
    Product product,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _EditProductSheet(
        product: product,
        onSave:
            ({
              required name,
              required category,
              required price,
              required stock,
              required variantSchema,
              newImageFile,
              description,
            }) async {
              var imageUrl = product.imageUrl?.trim() ?? '';
              if (newImageFile != null) {
                final compressedPath = await ImageCompressor.compress(
                  newImageFile,
                  maxWidth: 1024,
                  maxHeight: 1024,
                  quality: 85,
                );
                imageUrl = await SupabaseStorageService.uploadProductImage(
                  vendorId: product.vendorId,
                  file: File(compressedPath),
                );
              }

              if (imageUrl.isEmpty) {
                throw StateError('A product photo is required');
              }

              await ref
                  .read(vendorRepositoryProvider)
                  .updateProduct(
                    productId: product.id,
                    name: name,
                    category: category,
                    price: price,
                    stock: stock,
                    imageUrl: imageUrl,
                    description: description,
                    variantSchema: variantSchema,
                  );
              ref.invalidate(vendorProductsProvider(product.vendorId));
            },
      ),
    );
  }

  Future<void> _changeStock(
    BuildContext context,
    WidgetRef ref,
    String productId,
    int stock,
  ) async {
    try {
      await ref
          .read(vendorRepositoryProvider)
          .updateProductStock(productId: productId, stock: stock);
      ref.invalidate(vendorProductsProvider(vendorId));
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'vendor.update_stock',
        context: {'vendorId': vendorId, 'productId': productId},
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(error).message)));
      }
    }
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 10),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _SaveProduct =
    Future<void> Function({
      required String name,
      required String category,
      required double price,
      required int stock,
      required File imageFile,
      required Map<String, dynamic> variantSchema,
      String? description,
    });

class _AddProductSheet extends StatefulWidget {
  const _AddProductSheet({required this.onSave});

  final _SaveProduct onSave;

  @override
  State<_AddProductSheet> createState() => _AddProductSheetState();
}

class _AddProductSheetState extends State<_AddProductSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _priceController = TextEditingController();
  final _stockController = TextEditingController(text: '0');
  final _categoryController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _variantEditorController = _VariantSchemaEditorController();
  final ImagePicker _picker = ImagePicker();
  File? _selectedImage;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _stockController.dispose();
    _categoryController.dispose();
    _descriptionController.dispose();
    _variantEditorController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Add inventory item',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              const SizedBox(height: 16),
              _field(
                controller: _nameController,
                label: 'Name',
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a name'
                    : null,
              ),
              const SizedBox(height: 12),
              _field(
                controller: _priceController,
                label: 'Price (ZMW)',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) {
                  final price = double.tryParse(value?.trim() ?? '');
                  return price == null || price < 0
                      ? 'Enter a valid non-negative price'
                      : null;
                },
              ),
              const SizedBox(height: 12),
              _field(
                controller: _stockController,
                label: 'Stock',
                keyboardType: TextInputType.number,
                validator: (value) {
                  final stock = int.tryParse(value?.trim() ?? '');
                  return stock == null || stock < 0
                      ? 'Enter a whole number of 0 or more'
                      : null;
                },
              ),
              const SizedBox(height: 12),
              _field(
                controller: _categoryController,
                label: 'Category',
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a category'
                    : null,
              ),
              const SizedBox(height: 12),
              _field(
                controller: _descriptionController,
                label: 'Description (optional)',
                maxLines: 3,
              ),
              const SizedBox(height: 14),
              _VariantSchemaEditor(controller: _variantEditorController),
              const SizedBox(height: 14),
              _buildPhotoPicker(context),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save item'),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildPhotoPicker(BuildContext context) {
    final selectedImage = _selectedImage;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selectedImage == null
              ? Theme.of(context).colorScheme.outlineVariant
              : Theme.of(context).colorScheme.primary,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selectedImage != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                selectedImage,
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(
                  height: 100,
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _isSaving
                    ? null
                    : () => setState(() {
                        _selectedImage = null;
                        _errorMessage = null;
                      }),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove photo'),
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
            const Icon(Icons.add_photo_alternate_outlined, size: 36),
            const SizedBox(height: 6),
            const Text(
              'Item photo required',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isSaving
                      ? null
                      : () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: const Text('Camera'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isSaving
                      ? null
                      : () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Gallery'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      if (Platform.isLinux) {
        if (source == ImageSource.camera) {
          setState(() {
            _errorMessage =
                'Camera capture is not supported on Linux. Choose Gallery.';
          });
          return;
        }

        final result = await FilePicker.pickFile(type: FileType.image);
        if (result == null || !mounted) return;
        final path = result.path;
        if (path == null || path.isEmpty) {
          throw StateError('The selected image path is unavailable.');
        }
        setState(() {
          _selectedImage = File(path);
          _errorMessage = null;
        });
        return;
      }

      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _selectedImage = File(picked.path);
        _errorMessage = null;
      });
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'vendor.pick_product_image');
      if (mounted) {
        setState(() => _errorMessage = AppFailure.from(error).message);
      }
    }
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? helperText,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label, helperText: helperText),
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: validator,
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final selectedImage = _selectedImage;
    if (selectedImage == null) {
      setState(() => _errorMessage = 'Please add a photo of the item first.');
      return;
    }
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      final variantSchema = _variantEditorController.buildSchema();
      await widget.onSave(
        name: _nameController.text.trim(),
        category: _categoryController.text.trim(),
        price: double.parse(_priceController.text.trim()),
        stock: int.parse(_stockController.text.trim()),
        imageFile: selectedImage,
        variantSchema: variantSchema,
        description: _descriptionController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'vendor.create_product');
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = error is FormatException
              ? error.message
              : AppFailure.from(error).message;
        });
      }
    }
  }
}

typedef _SaveEditedProduct =
    Future<void> Function({
      required String name,
      required String category,
      required double price,
      required int stock,
      File? newImageFile,
      required Map<String, dynamic> variantSchema,
      String? description,
    });

class _EditProductSheet extends StatefulWidget {
  const _EditProductSheet({required this.product, required this.onSave});

  final Product product;
  final _SaveEditedProduct onSave;

  @override
  State<_EditProductSheet> createState() => _EditProductSheetState();
}

class _EditProductSheetState extends State<_EditProductSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _stockController;
  late final TextEditingController _categoryController;
  late final TextEditingController _descriptionController;
  late final _VariantSchemaEditorController _variantEditorController;
  final ImagePicker _picker = ImagePicker();

  File? _newImageFile;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.product.name);
    _priceController = TextEditingController(
      text: widget.product.price.toStringAsFixed(2),
    );
    _stockController = TextEditingController(
      text: widget.product.stock.toString(),
    );
    _categoryController = TextEditingController(text: widget.product.category);
    _descriptionController = TextEditingController(
      text: widget.product.description ?? '',
    );
    _variantEditorController = _VariantSchemaEditorController.fromSchema(
      widget.product.variantSchema,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _stockController.dispose();
    _categoryController.dispose();
    _descriptionController.dispose();
    _variantEditorController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      if (Platform.isLinux) {
        if (source == ImageSource.camera) {
          setState(() {
            _errorMessage =
                'Camera capture is not supported on Linux. Choose Gallery.';
          });
          return;
        }

        final result = await FilePicker.pickFile(type: FileType.image);
        if (result == null || !mounted) return;
        final path = result.path;
        if (path == null || path.isEmpty) {
          throw StateError('The selected image path is unavailable.');
        }
        setState(() {
          _newImageFile = File(path);
          _errorMessage = null;
        });
        return;
      }

      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _newImageFile = File(picked.path);
        _errorMessage = null;
      });
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'vendor.pick_product_image');
      if (mounted) {
        setState(() => _errorMessage = AppFailure.from(error).message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final existingUrl = widget.product.imageUrl?.trim();
    final hasExistingImage = existingUrl != null && existingUrl.isNotEmpty;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit inventory item',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Name'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a name'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _priceController,
                decoration: const InputDecoration(labelText: 'Price (ZMW)'),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) {
                  final price = double.tryParse(value?.trim() ?? '');
                  return price == null || price < 0
                      ? 'Enter a valid non-negative price'
                      : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _stockController,
                decoration: const InputDecoration(labelText: 'Stock'),
                keyboardType: TextInputType.number,
                validator: (value) {
                  final stock = int.tryParse(value?.trim() ?? '');
                  return stock == null || stock < 0
                      ? 'Enter a whole number of 0 or more'
                      : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _categoryController,
                decoration: const InputDecoration(labelText: 'Category'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a category'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 14),
              _VariantSchemaEditor(controller: _variantEditorController),
              const SizedBox(height: 14),
              _buildPhotoPicker(context, existingUrl, hasExistingImage),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save changes'),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildPhotoPicker(
    BuildContext context,
    String? existingUrl,
    bool hasExistingImage,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_newImageFile != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                _newImageFile!,
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(
                  height: 100,
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ] else if (hasExistingImage) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                existingUrl!,
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const SizedBox(
                  height: 100,
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ] else ...[
            const Text(
              'Item photo required',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isSaving
                      ? null
                      : () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: const Text('Camera'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isSaving
                      ? null
                      : () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Gallery'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final hasImage =
        _newImageFile != null ||
        (widget.product.imageUrl?.trim().isNotEmpty ?? false);
    if (!hasImage) {
      setState(() => _errorMessage = 'Please add a photo of the item first.');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      final variantSchema = _variantEditorController.buildSchema();
      await widget.onSave(
        name: _nameController.text.trim(),
        category: _categoryController.text.trim(),
        price: double.parse(_priceController.text.trim()),
        stock: int.parse(_stockController.text.trim()),
        newImageFile: _newImageFile,
        variantSchema: variantSchema,
        description: _descriptionController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'vendor.update_product',
        context: {'productId': widget.product.id},
      );
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = error is FormatException
              ? error.message
              : AppFailure.from(error).message;
        });
      }
    }
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({
    required this.error,
    required this.onRetry,
    required this.refreshSession,
  });

  final Object error;
  final VoidCallback onRetry;
  final Future<void> Function() refreshSession;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: AppErrorNotice(
          error: error,
          onAction: () => recoverAppFailure(
            error,
            refreshSession: refreshSession,
            retry: onRetry,
          ),
        ),
      ),
    );
  }
}

typedef _SaveShopProfile =
    Future<void> Function({
      required String name,
      required String zone,
      required String address,
      required bool isActive,
    });

class _CreateShopSheet extends StatefulWidget {
  const _CreateShopSheet({required this.onSave});

  final _SaveShopProfile onSave;

  @override
  State<_CreateShopSheet> createState() => _CreateShopSheetState();
}

class _CreateShopSheetState extends State<_CreateShopSheet> {
  static const _zones = ['Central Market', 'Soweto Market', 'Northmead'];

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  String _zone = 'Soweto Market';
  bool _isActive = true;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Create shop profile',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Shop or stall name',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a shop name'
                      : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _zone,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Market zone'),
                  items: _zones
                      .map(
                        (zone) =>
                            DropdownMenuItem(value: zone, child: Text(zone)),
                      )
                      .toList(),
                  onChanged: _isSaving
                      ? null
                      : (zone) {
                          if (zone != null) setState(() => _zone = zone);
                        },
                  validator: (value) =>
                      value == null ? 'Select a market zone' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _addressController,
                  decoration: const InputDecoration(
                    labelText: 'Location / address',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter an address or stall landmark'
                      : null,
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Open for orders immediately'),
                  value: _isActive,
                  onChanged: _isSaving
                      ? null
                      : (value) => setState(() => _isActive = value),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _isSaving ? null : _save,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Create shop'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      await widget.onSave(
        name: _nameController.text.trim(),
        zone: _zone,
        address: _addressController.text.trim(),
        isActive: _isActive,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'vendor.create_profile');
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = AppFailure.from(error).message;
        });
      }
    }
  }
}

typedef _SaveStorefront =
    Future<void> Function(
      File? logoFile,
      File? bannerFile,
      String tagline,
      String category,
    );

class _EditStorefrontSheet extends StatefulWidget {
  const _EditStorefrontSheet({required this.vendor, required this.onSave});

  final Vendor vendor;
  final _SaveStorefront onSave;

  @override
  State<_EditStorefrontSheet> createState() => _EditStorefrontSheetState();
}

class _EditStorefrontSheetState extends State<_EditStorefrontSheet> {
  final _taglineController = TextEditingController();
  final _categoryController = TextEditingController();
  final _picker = ImagePicker();
  File? _logoFile;
  File? _bannerFile;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _taglineController.text = widget.vendor.tagline ?? '';
    _categoryController.text = widget.vendor.primaryCategory ?? '';
  }

  @override
  void dispose() {
    _taglineController.dispose();
    _categoryController.dispose();
    super.dispose();
  }

  Future<void> _pickImage({
    required bool isBanner,
    required ImageSource source,
  }) async {
    try {
      File? file;
      if (Platform.isLinux) {
        if (source == ImageSource.camera) {
          throw UnsupportedError('Camera capture is not supported on Linux.');
        }
        final result = await FilePicker.pickFile(type: FileType.image);
        final path = result?.path;
        if (path == null || path.isEmpty) return;
        file = File(path);
      } else {
        final picked = await _picker.pickImage(
          source: source,
          maxWidth: 1800,
          maxHeight: 1200,
          imageQuality: 90,
        );
        if (picked == null) return;
        file = File(picked.path);
      }
      if (!mounted) return;
      setState(() {
        if (isBanner) {
          _bannerFile = file;
        } else {
          _logoFile = file;
        }
        _errorMessage = null;
      });
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'vendor.pick_storefront_image',
        context: {'vendorId': widget.vendor.id},
      );
      if (mounted) {
        setState(() => _errorMessage = AppFailure.from(error).message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Edit storefront',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            const SizedBox(height: 14),
            _imagePickerCard(
              title: 'Store logo',
              currentUrl: widget.vendor.logoUrl,
              selectedFile: _logoFile,
              isBanner: false,
              height: 110,
            ),
            const SizedBox(height: 12),
            _imagePickerCard(
              title: 'Store banner',
              currentUrl: widget.vendor.bannerUrl,
              selectedFile: _bannerFile,
              isBanner: true,
              height: 150,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _taglineController,
              decoration: const InputDecoration(labelText: 'Tagline'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _categoryController,
              decoration: const InputDecoration(labelText: 'Primary category'),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorMessage!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                onPressed: _isSaving ? null : _save,
                child: const Text('Retry'),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _isSaving ? null : _save,
              child: _isSaving
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save storefront'),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _imagePickerCard({
    required String title,
    required String? currentUrl,
    required File? selectedFile,
    required bool isBanner,
    required double height,
  }) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: height,
                child: selectedFile != null
                    ? Image.file(selectedFile, fit: BoxFit.cover)
                    : currentUrl?.isNotEmpty == true
                    ? Image.network(
                        currentUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => ColoredBox(
                          color: theme.colorScheme.surfaceContainerHigh,
                          child: Icon(
                            isBanner
                                ? Icons.image_outlined
                                : Icons.storefront_outlined,
                          ),
                        ),
                      )
                    : ColoredBox(
                        color: theme.colorScheme.surfaceContainerHigh,
                        child: Icon(
                          isBanner
                              ? Icons.image_outlined
                              : Icons.storefront_outlined,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isSaving
                        ? null
                        : () => _pickImage(
                            isBanner: isBanner,
                            source: ImageSource.gallery,
                          ),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Gallery'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isSaving
                        ? null
                        : () => _pickImage(
                            isBanner: isBanner,
                            source: ImageSource.camera,
                          ),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Camera'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    try {
      await widget.onSave(
        _logoFile,
        _bannerFile,
        _taglineController.text,
        _categoryController.text,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'vendor.update_storefront',
        context: {'vendorId': widget.vendor.id},
      );
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorMessage = AppFailure.from(error).message;
        });
      }
    }
  }
}

class _VariantRow {
  _VariantRow({String type = '', String options = ''})
    : typeController = TextEditingController(text: type),
      optionsController = TextEditingController(text: options);

  final TextEditingController typeController;
  final TextEditingController optionsController;

  void dispose() {
    typeController.dispose();
    optionsController.dispose();
  }
}

class _VariantSchemaEditorController extends ChangeNotifier {
  _VariantSchemaEditorController() : _rows = [];

  factory _VariantSchemaEditorController.fromSchema(
    Map<String, dynamic> schema,
  ) {
    final controller = _VariantSchemaEditorController();
    for (final row in parseProductVariantSchema(schema)) {
      controller._rows.add(
        _VariantRow(type: row.typeName, options: row.choices),
      );
    }
    return controller;
  }

  final List<_VariantRow> _rows;

  List<_VariantRow> get rows => List.unmodifiable(_rows);

  void addRow({String type = '', String options = ''}) {
    _rows.add(_VariantRow(type: type, options: options));
    notifyListeners();
  }

  void removeRowAt(int index) {
    if (index < 0 || index >= _rows.length) return;
    final removed = _rows.removeAt(index);
    removed.dispose();
    notifyListeners();
  }

  Map<String, List<String>> buildSchema() => buildProductVariantSchema(
    _rows.map(
      (row) => ProductVariantOptionDraft(
        typeName: row.typeController.text,
        choices: row.optionsController.text,
      ),
    ),
  );

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    _rows.clear();
    super.dispose();
  }
}

class _VariantSchemaEditor extends StatelessWidget {
  const _VariantSchemaEditor({required this.controller});

  final _VariantSchemaEditorController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final rows = controller.rows;
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Option types (optional)',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Add types like Size, Colour, Length, or Pack. Leave empty if not needed.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: () => controller.addRow(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add type'),
                  ),
                ],
              ),
              if (rows.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: rows[i].typeController,
                          decoration: const InputDecoration(
                            labelText: 'Type',
                            hintText: 'Size, Colour, Length',
                          ),
                          textCapitalization: TextCapitalization.words,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: rows[i].optionsController,
                          decoration: const InputDecoration(
                            labelText: 'Choices (comma-separated)',
                            hintText: 'S, M, L or 1m, 2m',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove type',
                        onPressed: () => controller.removeRowAt(i),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}
