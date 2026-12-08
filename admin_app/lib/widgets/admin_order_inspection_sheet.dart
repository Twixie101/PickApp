import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../admin_theme.dart';
import '../models/admin_models.dart';
import '../services/admin_repository.dart';

class AdminOrderInspectionSheet extends StatefulWidget {
  const AdminOrderInspectionSheet({
    required this.order,
    required this.repository,
    super.key,
  });

  final AdminOrder order;
  final AdminRepository repository;

  @override
  State<AdminOrderInspectionSheet> createState() =>
      _AdminOrderInspectionSheetState();
}

class _AdminOrderInspectionSheetState extends State<AdminOrderInspectionSheet> {
  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final textTheme = Theme.of(context).textTheme;
    return FractionallySizedBox(
      heightFactor: 0.94,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Order inspection', style: textTheme.titleLarge),
                        Text(
                          'ID · ${order.id}',
                          style: textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  _SectionCard(
                    title: 'Order overview',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _InfoRow(label: 'Storefront', value: order.vendorName),
                        _InfoRow(label: 'Customer', value: order.customerName),
                        _InfoRow(label: 'Rider', value: order.riderName),
                        _InfoRow(label: 'Pickup zone', value: order.zone),
                        _InfoRow(
                          label: 'Delivery address',
                          value: order.address,
                        ),
                        _InfoRow(
                          label: 'Order status',
                          value: _title(order.status),
                        ),
                        _InfoRow(
                          label: 'Delivery',
                          value: _title(order.deliveryStatus),
                        ),
                        _InfoRow(
                          label: 'Pickup verification',
                          value: _title(order.pickupStatus),
                        ),
                        _InfoRow(
                          label: 'Payment',
                          value: _title(order.paymentStatus),
                        ),
                        _InfoRow(
                          label: 'Payables',
                          value: _title(order.payoutStatus),
                        ),
                        const Divider(height: 22),
                        _MoneyRow(label: 'Items', amount: order.subtotal),
                        _MoneyRow(
                          label: 'Delivery fee',
                          amount: order.deliveryFee,
                        ),
                        _MoneyRow(
                          label: 'Total',
                          amount: order.total,
                          emphasized: true,
                        ),
                        const Divider(height: 22),
                        _MoneyRow(
                          label: 'PickApp store commission',
                          amount: order.platformStoreCommission,
                        ),
                        _MoneyRow(
                          label: 'PickApp delivery cut',
                          amount: order.platformDeliveryCut,
                        ),
                        _MoneyRow(
                          label: 'Vendor net share',
                          amount: order.vendorPayout,
                        ),
                        _MoneyRow(
                          label: 'Rider net share',
                          amount: order.riderPayout,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SectionCard(
                    title: 'Split ledger',
                    child: order.payouts.isEmpty
                        ? Text(
                            'Payables are queued after confirmed delivery. No payout entries exist yet.',
                            style: textTheme.bodyMedium,
                          )
                        : Column(
                            children: [
                              for (final payout in order.payouts)
                                _InfoRow(
                                  label: payout.payeeType == 'platform'
                                      ? 'PickApp commission'
                                      : '${_title(payout.payeeType)} share',
                                  value:
                                      'K ${payout.amount.toStringAsFixed(2)} · ${_title(payout.status)}',
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Ledger entries track amounts due and paid status. Transfers and refunds stay disabled until a payout provider and recipient accounts are configured.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  _SectionCard(
                    title: 'Order items',
                    child: order.items.isEmpty
                        ? Text(
                            'No item details were returned for this order.',
                            style: textTheme.bodyMedium,
                          )
                        : Column(
                            children: [
                              for (final item in order.items)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${item.quantity} × ${item.name}',
                                              style: textTheme.bodyMedium,
                                            ),
                                            if (item.options != null)
                                              Text(
                                                item.options!,
                                                style: textTheme.bodySmall,
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'K ${item.lineTotal.toStringAsFixed(2)}',
                                        style: textTheme.labelLarge?.copyWith(
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 16),
                  _SectionCard(
                    title: 'Delivery proof',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _ProofPreview(
                          title: 'Pickup photo',
                          path: order.pickupProofPath,
                          repository: widget.repository,
                        ),
                        const SizedBox(height: 14),
                        _ProofPreview(
                          title: 'Drop-off photo',
                          path: order.dropoffProofPath,
                          repository: widget.repository,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 124,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}

class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.label,
    required this.amount,
    this.emphasized = false,
  });

  final String label;
  final double amount;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final style = emphasized
        ? Theme.of(context).textTheme.titleMedium?.copyWith(
            color: AdminColors.text,
            fontFeatures: const [FontFeature.tabularFigures()],
          )
        : Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: emphasized
                  ? Theme.of(context).textTheme.titleMedium
                  : Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          Text('K ${amount.toStringAsFixed(2)}', style: style),
        ],
      ),
    );
  }
}

class _ProofPreview extends StatefulWidget {
  const _ProofPreview({
    required this.title,
    required this.path,
    required this.repository,
  });

  final String title;
  final String? path;
  final AdminRepository repository;

  @override
  State<_ProofPreview> createState() => _ProofPreviewState();
}

class _ProofPreviewState extends State<_ProofPreview> {
  late Future<String>? _signedUrl;

  @override
  void initState() {
    super.initState();
    _createUrl();
  }

  @override
  void didUpdateWidget(covariant _ProofPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _createUrl();
  }

  void _createUrl() {
    final path = widget.path;
    _signedUrl = path == null ? null : widget.repository.createProofUrl(path);
  }

  @override
  Widget build(BuildContext context) {
    if (_signedUrl == null) {
      return _UnavailableProof(title: widget.title);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: FutureBuilder<String>(
            future: _signedUrl,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                if (kDebugMode) {
                  debugPrint(
                    'Could not load ${widget.title.toLowerCase()} preview: ${snapshot.error}',
                  );
                }
                return const _UnavailableProof(
                  title: 'Preview unavailable. Check storage access and retry.',
                );
              }
              if (!snapshot.hasData) {
                return const SizedBox(
                  height: 150,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return Image.network(
                snapshot.data!,
                width: double.infinity,
                height: 210,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  if (kDebugMode) {
                    debugPrint('Proof image display failed: $error');
                  }
                  return const _UnavailableProof(
                    title: 'Photo could not be displayed.',
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _UnavailableProof extends StatelessWidget {
  const _UnavailableProof({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    height: 120,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AdminColors.elevated,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      title,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

String _title(String value) => value
    .split(RegExp(r'[_\s]+'))
    .where((part) => part.isNotEmpty)
    .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
    .join(' ');
