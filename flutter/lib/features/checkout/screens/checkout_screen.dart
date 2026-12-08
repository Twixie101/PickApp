import 'package:material_ui/material_ui.dart';
import 'package:pickapp/shared/constants/app_constants.dart';
import 'package:pickapp/shared/models/order_model.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.order});

  final Order order;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  String _provider = AppConstants.paymentProviders.first;
  bool _submitting = false;
  final _phoneController = TextEditingController();

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _startPayment() async {
    if (_phoneController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter your mobile money number')),
      );
      return;
    }
    setState(() => _submitting = true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    setState(() => _submitting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Payment request submitted. Waiting for confirmation.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = widget.order.status.name
        .replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match.group(0)}')
        .trim();
    Widget currencyLine(
      String description,
      double amount, {
      int fractionDigits = 2,
      String suffix = '',
    }) {
      return Text.rich(
        TextSpan(
          style: theme.textTheme.bodyMedium,
          children: [
            TextSpan(text: description),
            TextSpan(
              text: 'K ${amount.toStringAsFixed(fractionDigits)}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (suffix.isNotEmpty) TextSpan(text: suffix),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'ZMW ${widget.order.customerTotalAmount.toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          currencyLine('Items: ', widget.order.vendorAmountZmw),
          if (widget.order.deliveryFeeZmw > 0) ...[
            currencyLine(
              'Standard delivery: ',
              widget.order.baseAndDistanceDeliveryFeeZmw,
              fractionDigits: 0,
            ),
            if (widget.order.outOfZonePickupFeeZmw > 0)
              currencyLine(
                'Extra out-of-zone pickup: ',
                widget.order.outOfZonePickupFeeZmw,
                fractionDigits: 0,
              ),
            currencyLine(
              'Delivery total: ',
              widget.order.deliveryFeeZmw,
              fractionDigits: 0,
              suffix:
                  ' (${widget.order.deliveryDistanceKm.toStringAsFixed(1)} km)',
            ),
          ],
          const SizedBox(height: 16),
          Text('Order status: $label'),
          const SizedBox(height: 24),
          DropdownButtonFormField<String>(
            initialValue: _provider,
            decoration: const InputDecoration(labelText: 'Payment provider'),
            items: AppConstants.paymentProviders
                .map(
                  (provider) => DropdownMenuItem(
                    value: provider,
                    child: Text(
                      provider == 'mtn_momo' ? 'MTN MoMo' : 'Airtel Money',
                    ),
                  ),
                )
                .toList(),
            onChanged: _submitting
                ? null
                : (value) {
                    if (value != null) setState(() => _provider = value);
                  },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            enabled: !_submitting,
            decoration: const InputDecoration(labelText: 'Mobile money number'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _submitting ? null : _startPayment,
            child: _submitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Pay securely'),
          ),
        ],
      ),
    );
  }
}
