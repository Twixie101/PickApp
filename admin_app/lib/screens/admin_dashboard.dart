import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../admin_theme.dart';
import '../models/admin_models.dart';
import '../services/admin_repository.dart';
import 'cooperative_earnings_screen.dart';
import '../widgets/admin_order_inspection_sheet.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({required this.client, super.key});

  final SupabaseClient client;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  int _selectedIndex = 0;
  late final AdminRepository _repository;

  static const _titles = [
    'Live Ops',
    'Approvals',
    'Disputes & Payouts',
    'Cooperative Earnings',
  ];

  @override
  void initState() {
    super.initState();
    _repository = AdminRepository(widget.client);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_titles[_selectedIndex]),
      actions: [
        IconButton(
          tooltip: 'Sign out',
          onPressed: widget.client.auth.signOut,
          icon: const Icon(Icons.logout_rounded),
        ),
      ],
    ),
    body: IndexedStack(
      index: _selectedIndex,
      children: [
        _LiveOpsScreen(repository: _repository),
        _ApprovalsScreen(repository: _repository),
        _DisputesScreen(repository: _repository),
        CooperativeEarningsScreen(loadReport: _repository.loadEarnings),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _selectedIndex,
      onDestinationSelected: (index) => setState(() => _selectedIndex = index),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.monitor_heart_outlined),
          selectedIcon: Icon(Icons.monitor_heart_rounded),
          label: 'Live Ops',
        ),
        NavigationDestination(
          icon: Icon(Icons.fact_check_outlined),
          selectedIcon: Icon(Icons.fact_check_rounded),
          label: 'Approvals',
        ),
        NavigationDestination(
          icon: Icon(Icons.account_balance_wallet_outlined),
          selectedIcon: Icon(Icons.account_balance_wallet_rounded),
          label: 'Disputes',
        ),
        NavigationDestination(
          icon: Icon(Icons.insights_outlined),
          selectedIcon: Icon(Icons.insights_rounded),
          label: 'Earnings',
        ),
      ],
    ),
  );
}

class _LiveOpsScreen extends StatefulWidget {
  const _LiveOpsScreen({required this.repository});

  final AdminRepository repository;

  @override
  State<_LiveOpsScreen> createState() => _LiveOpsScreenState();
}

class _LiveOpsScreenState extends State<_LiveOpsScreen> {
  AdminSummary? _summary;
  List<AdminOrder> _orders = const [];
  bool _loading = true;
  String? _error;
  String _statusFilter = 'Active';
  String _zoneFilter = 'All zones';
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refresh(showLoader: false),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool showLoader = true}) async {
    if (showLoader && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final values = await Future.wait<Object>([
        widget.repository.loadSummary(),
        widget.repository.loadOrders(),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = values[0] as AdminSummary;
        _orders = values[1] as List<AdminOrder>;
        _loading = false;
        _error = null;
      });
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Live Ops refresh failed: $error\n$stackTrace');
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Operations data could not be refreshed. Pull down to retry.';
        });
      }
    }
  }

  List<AdminOrder> get _filteredOrders {
    return _orders
        .where((order) {
          final matchesStatus = switch (_statusFilter) {
            'Needs review' => order.requiresReview,
            'Delivered' => order.deliveryStatus == 'delivered',
            'Active' =>
              order.deliveryStatus != 'delivered' &&
                  order.status.toLowerCase() != 'cancelled',
            _ => true,
          };
          return matchesStatus &&
              (_zoneFilter == 'All zones' || order.zone == _zoneFilter);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final zones = _orders.map((order) => order.zone).toSet().toList()..sort();
    final availableZones = ['All zones', ...zones];
    if (!availableZones.contains(_zoneFilter)) _zoneFilter = 'All zones';

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (_summary != null) _KpiGrid(summary: _summary!),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Orders',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Text(
                'Live · refreshes every 30 sec',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final filter in [
                  'Active',
                  'Needs review',
                  'Delivered',
                  'All',
                ]) ...[
                  _FilterChip(
                    label: filter,
                    selected: _statusFilter == filter,
                    onSelected: () => setState(() => _statusFilter = filter),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          if (zones.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final zone in availableZones) ...[
                    _FilterChip(
                      label: zone,
                      selected: _zoneFilter == zone,
                      onSelected: () => setState(() => _zoneFilter = zone),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (_error != null)
            _LoadError(message: _error!, onRetry: _refresh)
          else if (_loading && _orders.isEmpty)
            const _LoadingIndicator()
          else if (_filteredOrders.isEmpty)
            const _EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No matching orders',
              subtitle: 'Try another status or zone filter.',
            )
          else
            for (final order in _filteredOrders) ...[
              _OrderCard(order: order, onTap: () => _showOrder(order)),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }

  Future<void> _showOrder(AdminOrder order) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => AdminOrderInspectionSheet(
        order: order,
        repository: widget.repository,
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.summary});

  final AdminSummary summary;

  @override
  Widget build(BuildContext context) {
    final metrics = [
      ('Active orders', summary.activeOrders, Icons.local_shipping_outlined),
      ('Delivered today', summary.deliveredToday, Icons.task_alt_rounded),
      (
        'Pending approvals',
        summary.pendingApprovals,
        Icons.verified_user_outlined,
      ),
      (
        'Open disputes',
        summary.openDisputes,
        Icons.report_gmailerrorred_outlined,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 680 ? 4 : 2;
        return GridView.count(
          crossAxisCount: columns,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: columns == 4 ? 1.65 : 1.85,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var index = 0; index < metrics.length; index++)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(
                        metrics[index].$3,
                        color: index == 2 && metrics[index].$2 > 0
                            ? AdminColors.accent
                            : AdminColors.accent.withValues(alpha: 0.75),
                      ),
                      Text(
                        '${metrics[index].$2}',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      Text(
                        metrics[index].$1,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ApprovalsScreen extends StatefulWidget {
  const _ApprovalsScreen({required this.repository});

  final AdminRepository repository;

  @override
  State<_ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<_ApprovalsScreen> {
  List<Map<String, dynamic>> _vendors = const [];
  List<Map<String, dynamic>> _riders = const [];
  bool _loading = true;
  String? _error;
  String _kind = 'Vendors';
  String _status = 'Pending';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.loadVendors(),
        widget.repository.loadRiders(),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0];
        _riders = results[1];
        _loading = false;
      });
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Approval list load failed: $error\n$stackTrace');
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Approval records could not be loaded. Pull down to retry.';
        });
      }
    }
  }

  List<Map<String, dynamic>> get _visibleRows {
    final rows = _kind == 'Vendors' ? _vendors : _riders;
    return rows
        .where((row) {
          final status =
              row[_kind == 'Vendors' ? 'approval_status' : 'admin_status']
                  as String? ??
              'pending';
          return switch (_status) {
            'Pending' => status == 'pending',
            'Suspended' => status == 'suspended',
            _ => true,
          };
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        Text('Review accounts', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final kind in ['Vendors', 'Riders'])
              _FilterChip(
                label: kind,
                selected: _kind == kind,
                onSelected: () => setState(() => _kind = kind),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            for (final status in ['Pending', 'All', 'Suspended'])
              _FilterChip(
                label: status,
                selected: _status == status,
                onSelected: () => setState(() => _status = status),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_error != null)
          _LoadError(message: _error!, onRetry: _load)
        else if (_loading)
          const _LoadingIndicator()
        else if (_visibleRows.isEmpty)
          _EmptyState(
            icon: Icons.verified_user_outlined,
            title: 'No ${_status.toLowerCase()}${_kind.toLowerCase()}',
            subtitle: 'New accounts waiting for review will appear here.',
          )
        else
          for (final row in _visibleRows) ...[
            _ApprovalCard(
              kind: _kind,
              row: row,
              repository: widget.repository,
              onChanged: _load,
            ),
            const SizedBox(height: 12),
          ],
      ],
    ),
  );
}

class _ApprovalCard extends StatefulWidget {
  const _ApprovalCard({
    required this.kind,
    required this.row,
    required this.repository,
    required this.onChanged,
  });

  final String kind;
  final Map<String, dynamic> row;
  final AdminRepository repository;
  final Future<void> Function() onChanged;

  @override
  State<_ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<_ApprovalCard> {
  bool _working = false;

  Future<void> _changeStatus(String status) async {
    final id = widget.row['id'] as String?;
    if (id == null) return;
    final reason = await _requestReason(
      context,
      title:
          '${status == 'approved' ? 'Approve' : 'Suspend'}${widget.kind.toLowerCase().substring(0, widget.kind.length - 1)}',
      subject: _title,
    );
    if (reason == null || !mounted) return;
    setState(() => _working = true);
    try {
      if (widget.kind == 'Vendors') {
        await widget.repository.setVendorStatus(
          vendorId: id,
          status: status,
          reason: reason,
        );
      } else {
        await widget.repository.setRiderStatus(
          riderId: id,
          status: status,
          reason: reason,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${widget.kind.substring(0, 1)}${widget.kind.substring(1).toLowerCase()}$status.',
            ),
          ),
        );
        await widget.onChanged();
      }
    } catch (error, stackTrace) {
      if (kDebugMode) debugPrint('Approval action failed: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The account could not be updated. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String get _title {
    if (widget.kind == 'Vendors') {
      return (widget.row['name'] as String?) ?? 'Storefront';
    }
    return (widget.row['full_name'] as String?)?.trim().isNotEmpty == true
        ? widget.row['full_name'] as String
        : (widget.row['email'] as String?) ?? 'Rider';
  }

  @override
  Widget build(BuildContext context) {
    final status =
        widget.row[widget.kind == 'Vendors'
                ? 'approval_status'
                : 'admin_status']
            as String? ??
        'pending';
    final zone = widget.row['market_zone'] as String?;
    final id = widget.row['id'] as String? ?? '';
    final statusTarget = status == 'approved' ? 'suspended' : 'approved';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: AdminColors.elevated,
                  foregroundColor: AdminColors.accent,
                  child: Icon(
                    widget.kind == 'Vendors'
                        ? Icons.storefront_outlined
                        : Icons.delivery_dining_rounded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (zone != null && zone.isNotEmpty)
                        Text(
                          zone,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      Text(
                        'ID · ${id.substring(0, id.length < 8 ? id.length : 8)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                _StatusBadge(label: status),
              ],
            ),
            const SizedBox(height: 16),
            if (status == 'pending')
              FilledButton(
                onPressed: _working ? null : () => _changeStatus('approved'),
                child: _working
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AdminColors.canvas,
                        ),
                      )
                    : const Text('Approve'),
              ),
            if (status == 'pending' || status == 'approved') ...[
              if (status == 'pending') const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _working ? null : () => _changeStatus(statusTarget),
                child: Text(
                  status == 'pending' ? 'Suspend' : 'Suspend account',
                ),
              ),
            ],
            if (status == 'suspended')
              FilledButton(
                onPressed: _working ? null : () => _changeStatus('approved'),
                child: const Text('Restore account'),
              ),
          ],
        ),
      ),
    );
  }
}

class _DisputesScreen extends StatefulWidget {
  const _DisputesScreen({required this.repository});

  final AdminRepository repository;

  @override
  State<_DisputesScreen> createState() => _DisputesScreenState();
}

class _DisputesScreenState extends State<_DisputesScreen> {
  List<AdminOrder> _orders = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final orders = await widget.repository.loadOrders();
      if (!mounted) return;
      setState(() {
        _orders = orders.where((order) => order.requiresReview).toList();
        _loading = false;
      });
    } catch (error, stackTrace) {
      if (kDebugMode) debugPrint('Disputes load failed: $error\n$stackTrace');
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Dispute and payout records could not be loaded. Retry below.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        Text(
          'Manual intervention',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          'Inspect both delivery proofs and order items before resolving held funds.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AdminColors.accent),
        ),
        const SizedBox(height: 16),
        if (_error != null)
          _LoadError(message: _error!, onRetry: _load)
        else if (_loading)
          const _LoadingIndicator()
        else if (_orders.isEmpty)
          const _EmptyState(
            icon: Icons.verified_outlined,
            title: 'No orders need review',
            subtitle: 'Failed payments, payout issues, rejected proofs, and open disputes will appear here.',
          )
        else
          for (final order in _orders) ...[
            _OrderCard(order: order, onTap: () => _showOrder(order)),
            const SizedBox(height: 12),
          ],
      ],
    ),
  );

  Future<void> _showOrder(AdminOrder order) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => AdminOrderInspectionSheet(
        order: order,
        repository: widget.repository,
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.onTap});

  final AdminOrder order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    order.zone,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                _StatusBadge(label: order.deliveryStatus),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${order.vendorName} · ${order.customerName}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            for (final item in order.items.take(2))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${item.quantity} × ${item.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (order.items.length > 2)
              Text(
                '+ ${order.items.length - 2} more items',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _StatusBadge(label: 'Payment ${order.paymentStatus}'),
                      _StatusBadge(label: 'Payables ${order.payoutStatus}'),
                      if (order.requiresReview)
                        const _StatusBadge(label: 'Review required'),
                    ],
                  ),
                ),
                Text(
                  'K ${order.total.toStringAsFixed(2)}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Inspect order',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: AdminColors.accent),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final display = label
        .split(RegExp(r'[_\s]+'))
        .where((part) => part.isNotEmpty)
        .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
        .join(' ');
    final isUrgent =
        label == 'open' ||
        label == 'held' ||
        label == 'pending' ||
        label == 'rejected' ||
        label == 'Review required';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: isUrgent ? AdminColors.accent : AdminColors.elevated,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        display,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: isUrgent ? AdminColors.canvas : AdminColors.text,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => FilterChip(
    label: Text(label),
    selected: selected,
    showCheckmark: false,
    onSelected: (_) => onSelected(),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
      child: Column(
        children: [
          Icon(icon, size: 36, color: AdminColors.accent),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AdminColors.error),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class _LoadingIndicator extends StatelessWidget {
  const _LoadingIndicator();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(28),
    child: Center(child: CircularProgressIndicator()),
  );
}

Future<String?> _requestReason(
  BuildContext context, {
  required String title,
  required String subject,
}) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Record a reason for "$subject".'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'Required for the audit log',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final reason = controller.text.trim();
            if (reason.isNotEmpty) Navigator.pop(context, reason);
          },
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}
