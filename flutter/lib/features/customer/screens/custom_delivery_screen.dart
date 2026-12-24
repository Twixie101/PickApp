import 'package:material_ui/material_ui.dart';
import 'package:pickapp/shared/models/order_model.dart';

class CustomDeliveryScreen extends StatefulWidget {
  const CustomDeliveryScreen({
    super.key,
    this.initialMode = OrderType.externalMerchant,
  });

  final OrderType initialMode;

  @override
  State<CustomDeliveryScreen> createState() => _CustomDeliveryScreenState();
}

class _CustomDeliveryScreenState extends State<CustomDeliveryScreen> {
  final _shopNameController = TextEditingController();
  final _storeDirectionsController = TextEditingController();
  final _externalItemsController = TextEditingController();
  final _budgetController = TextEditingController();

  final _pickupInstructionsController = TextEditingController();
  final _dropoffInstructionsController = TextEditingController();
  final _recipientPhoneController = TextEditingController();
  final _declaredValueController = TextEditingController();

  late OrderType _mode;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode == OrderType.peerToPeer
        ? OrderType.peerToPeer
        : OrderType.externalMerchant;
  }

  @override
  void dispose() {
    _shopNameController.dispose();
    _storeDirectionsController.dispose();
    _externalItemsController.dispose();
    _budgetController.dispose();
    _pickupInstructionsController.dispose();
    _dropoffInstructionsController.dispose();
    _recipientPhoneController.dispose();
    _declaredValueController.dispose();
    super.dispose();
  }

  void _onRequestSubmitted() {
    final label = _mode == OrderType.externalMerchant
        ? 'Store Pickup'
        : 'Home-to-Home';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label requests will be enabled shortly.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isStorePickup = _mode == OrderType.externalMerchant;

    return Scaffold(
      appBar: AppBar(title: const Text('Custom delivery')),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text(
            'Send or pick up anywhere in Lusaka',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            'No catalog cart needed. Choose a service and share the details.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                avatar: Icon(
                  Icons.store_mall_directory_outlined,
                  size: 18,
                  color: isStorePickup
                      ? colorScheme.onPrimary
                      : colorScheme.onSurfaceVariant,
                ),
                label: const Text('Store Pickup'),
                showCheckmark: false,
                selected: isStorePickup,
                onSelected: (_) =>
                    setState(() => _mode = OrderType.externalMerchant),
              ),
              ChoiceChip(
                avatar: Icon(
                  Icons.home_outlined,
                  size: 18,
                  color: !isStorePickup
                      ? colorScheme.onPrimary
                      : colorScheme.onSurfaceVariant,
                ),
                label: const Text('Home-to-Home'),
                showCheckmark: false,
                selected: !isStorePickup,
                onSelected: (_) => setState(() => _mode = OrderType.peerToPeer),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: isStorePickup
                ? _StorePickupFormCard(
                    key: const ValueKey(OrderType.externalMerchant),
                    shopNameController: _shopNameController,
                    storeDirectionsController: _storeDirectionsController,
                    itemsController: _externalItemsController,
                    budgetController: _budgetController,
                  )
                : _HomeToHomeFormCard(
                    key: const ValueKey(OrderType.peerToPeer),
                    pickupInstructionsController: _pickupInstructionsController,
                    dropoffInstructionsController:
                        _dropoffInstructionsController,
                    recipientPhoneController: _recipientPhoneController,
                    declaredValueController: _declaredValueController,
                  ),
          ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: FilledButton(
            onPressed: _onRequestSubmitted,
            child: Text(
              isStorePickup
                  ? 'Request Store Pickup (coming soon)'
                  : 'Request Home-to-Home (coming soon)',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeHeader extends StatelessWidget {
  const _ModeHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: colorScheme.onPrimaryContainer),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoCallout extends StatelessWidget {
  const _InfoCallout({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class _StorePickupFormCard extends StatelessWidget {
  const _StorePickupFormCard({
    super.key,
    required this.shopNameController,
    required this.storeDirectionsController,
    required this.itemsController,
    required this.budgetController,
  });

  final TextEditingController shopNameController;
  final TextEditingController storeDirectionsController;
  final TextEditingController itemsController;
  final TextEditingController budgetController;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ModeHeader(
              icon: Icons.store_mall_directory_outlined,
              title: 'Unlisted store pickup',
              subtitle: 'Tell us where to shop and what to buy.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: shopNameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Shop name',
                prefixIcon: Icon(Icons.store_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: storeDirectionsController,
              decoration: const InputDecoration(
                labelText: 'Store landmark / directions',
                prefixIcon: Icon(Icons.signpost_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: itemsController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Items to buy',
                hintText: 'List items, brands, sizes, or quantities',
                alignLabelWithHint: true,
                prefixIcon: Padding(
                  padding: EdgeInsets.only(bottom: 44),
                  child: Icon(Icons.list_alt_outlined),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: budgetController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Estimated budget ceiling (ZMW)',
                prefixText: 'K ',
                prefixIcon: Icon(Icons.account_balance_wallet_outlined),
              ),
            ),
            const SizedBox(height: 14),
            const _InfoCallout(
              icon: Icons.receipt_long_outlined,
              message:
                  'Your rider pins the store and uploads a geo-tagged receipt photo before final escrow reconciliation.',
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeToHomeFormCard extends StatelessWidget {
  const _HomeToHomeFormCard({
    super.key,
    required this.pickupInstructionsController,
    required this.dropoffInstructionsController,
    required this.recipientPhoneController,
    required this.declaredValueController,
  });

  final TextEditingController pickupInstructionsController;
  final TextEditingController dropoffInstructionsController;
  final TextEditingController recipientPhoneController;
  final TextEditingController declaredValueController;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ModeHeader(
              icon: Icons.home_outlined,
              title: 'Home-to-home delivery',
              subtitle: 'Send a parcel directly between two locations.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: pickupInstructionsController,
              decoration: const InputDecoration(
                labelText: 'Pickup compound / plot & directions',
                prefixIcon: Icon(Icons.trip_origin_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: dropoffInstructionsController,
              decoration: const InputDecoration(
                labelText: 'Drop-off instructions',
                prefixIcon: Icon(Icons.flag_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: recipientPhoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Recipient phone number',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: declaredValueController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Declared value (ZMW)',
                prefixText: 'K ',
                prefixIcon: Icon(Icons.shield_outlined),
              ),
            ),
            const SizedBox(height: 14),
            const _InfoCallout(
              icon: Icons.pin_outlined,
              message:
                  'Requires a geo-tagged pickup photo plus a drop-off photo or 4-digit handoff OTP. A wait-and-return path applies if the recipient is unreachable.',
            ),
          ],
        ),
      ),
    );
  }
}
