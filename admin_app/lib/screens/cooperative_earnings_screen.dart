import 'dart:async';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../admin_theme.dart';
import '../models/earnings_models.dart';

class CooperativeEarningsScreen extends StatefulWidget {
  const CooperativeEarningsScreen({required this.loadReport, super.key});

  final Future<EarningsReport> Function(String range) loadReport;

  @override
  State<CooperativeEarningsScreen> createState() =>
      _CooperativeEarningsScreenState();
}

class _CooperativeEarningsScreenState extends State<CooperativeEarningsScreen> {
  EarningsRange _range = EarningsRange.sevenDays;
  EarningsReport? _report;
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({EarningsRange? range, bool showLoader = true}) async {
    final requestId = ++_requestId;
    final selectedRange = range ?? _range;
    setState(() {
      _range = selectedRange;
      _error = null;
      _loading = _report == null && showLoader;
      _refreshing = _report != null && showLoader;
    });
    try {
      final report = await widget.loadReport(selectedRange.value);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _report = report;
        _loading = false;
        _refreshing = false;
      });
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          'Cooperative earnings load failed for ${selectedRange.value}: '
          '$error\n$stackTrace',
        );
      }
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = 'Earnings could not be loaded. Retry, and verify admin access if it persists.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return RefreshIndicator(
      onRefresh: () => _load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Completed order performance',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  tooltip: 'Refresh earnings',
                  onPressed: _refreshing || _loading ? null : () => _load(),
                  icon: _refreshing
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final range in EarningsRange.values)
                _RangeChip(
                  range: range,
                  selected: range == _range,
                  onSelected: () {
                    if (range != _range) _load(range: range);
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_error != null)
            _EarningsError(message: _error!, onRetry: () => _load())
          else if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (report != null) ...[
            _KpiGrid(summary: report.summary),
            const SizedBox(height: 16),
            const _PolicyNote(),
            const SizedBox(height: 20),
            _TrendCard(report: report),
            const SizedBox(height: 16),
            _ComparisonCard(report: report),
            const SizedBox(height: 16),
            _BreakdownCard(
              title: 'Store breakdown',
              subtitle: 'Commission and store payout by vendor',
              entries: report.vendors,
              showStorePayout: true,
            ),
            const SizedBox(height: 16),
            _BreakdownCard(
              title: 'Service zone breakdown',
              subtitle: 'Zones are grouped by the recorded pickup zone',
              entries: report.zones,
              showStorePayout: false,
            ),
          ],
        ],
      ),
    );
  }
}

class _RangeChip extends StatelessWidget {
  const _RangeChip({
    required this.range,
    required this.selected,
    required this.onSelected,
  });

  final EarningsRange range;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 50,
    child: ChoiceChip(
      label: Text(range.label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(),
      labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: selected ? AdminColors.canvas : AdminColors.text,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      selectedColor: AdminColors.accent,
      backgroundColor: AdminColors.elevated,
      side: BorderSide(
        color: selected ? AdminColors.accent : AdminColors.border,
      ),
    ),
  );
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.summary});

  final EarningsSummary summary;

  @override
  Widget build(BuildContext context) {
    final metrics = [
      ('Gross order subtotal', summary.grossOrderSubtotal),
      ('Gross delivery fees', summary.grossDeliveryFees),
      ('Store commission', summary.storeCommission),
      ('Delivery cut', summary.deliveryCut),
      ('Co-op gross take', summary.cooperativeGrossTake),
      ('Pending payables', summary.pendingPayables),
      ('Settled payouts', summary.settledPayouts),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 680 ? 3 : 2;
        return GridView.count(
          crossAxisCount: columns,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: columns == 3 ? 1.65 : 1.55,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var index = 0; index < metrics.length; index++)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        metrics[index].$1,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AdminColors.text),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'K ${metrics[index].$2.toStringAsFixed(2)}',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: index == 4
                                  ? AdminColors.accent
                                  : AdminColors.text,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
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

class _PolicyNote extends StatelessWidget {
  const _PolicyNote();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AdminColors.elevated,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AdminColors.border),
    ),
    child: Text(
      'Order splits are snapshotted using configurable basis-point rates and ngwee rounding. Vendor and rider shares are queued; PickApp commission is accrued to its ledger account. No external payout is sent until provider and recipient accounts are configured.',
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: AdminColors.text),
    ),
  );
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.report});

  final EarningsReport report;

  @override
  Widget build(BuildContext context) => _ChartCard(
    title: 'Cooperative earnings trend',
    subtitle: 'Gross store commission plus delivery cut',
    legend: const [
      _Legend(color: AdminColors.accent, label: 'Co-op gross take'),
    ],
    child: report.series.isEmpty
        ? const _NoChartData()
        : SizedBox(
            height: 238,
            child: LineChart(
              _lineChartData(context, report.series),
              duration: const Duration(milliseconds: 220),
            ),
          ),
  );
}

LineChartData _lineChartData(BuildContext context, List<EarningsPoint> points) {
  final values = points.map((point) => point.cooperativeTake).toList();
  final maxY = _axisMax(values);
  final xInterval = math.max(1, (points.length / 5).ceil()).toDouble();
  return LineChartData(
    minX: 0,
    maxX: math.max(1, points.length - 1).toDouble(),
    minY: 0,
    maxY: maxY,
    gridData: FlGridData(
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) => FlLine(
        color: AdminColors.border.withValues(alpha: 0.65),
        strokeWidth: 1,
      ),
    ),
    borderData: FlBorderData(show: false),
    titlesData: FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 52,
          interval: maxY / 4,
          getTitlesWidget: (value, meta) => SideTitleWidget(
            meta: meta,
            child: Text(
              _compactMoney(value),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 10,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 30,
          interval: xInterval,
          getTitlesWidget: (value, meta) {
            final index = value.round();
            if (index < 0 ||
                index >= points.length ||
                (index != points.length - 1 &&
                    index % xInterval.round() != 0)) {
              return const SizedBox.shrink();
            }
            return SideTitleWidget(
              meta: meta,
              child: Text(
                points[index].label,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontSize: 10),
              ),
            );
          },
        ),
      ),
    ),
    lineTouchData: LineTouchData(
      handleBuiltInTouches: true,
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (_) => AdminColors.elevated,
        tooltipBorderRadius: BorderRadius.circular(10),
        getTooltipItems: (spots) => spots
            .map((spot) {
              final index = spot.spotIndex;
              final point = points[index];
              return LineTooltipItem(
                '${point.label} · ${point.orderCount} orders\nK ${point.cooperativeTake.toStringAsFixed(2)}',
                Theme.of(context).textTheme.bodySmall!.copyWith(
                  color: AdminColors.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              );
            })
            .toList(growable: false),
      ),
    ),
    lineBarsData: [
      LineChartBarData(
        spots: [
          for (var index = 0; index < points.length; index++)
            FlSpot(index.toDouble(), points[index].cooperativeTake),
        ],
        isCurved: true,
        color: AdminColors.accent,
        barWidth: 3,
        isStrokeCapRound: true,
        dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(
          show: true,
          color: AdminColors.accent.withValues(alpha: 0.12),
        ),
      ),
    ],
  );
}

class _ComparisonCard extends StatelessWidget {
  const _ComparisonCard({required this.report});

  final EarningsReport report;

  @override
  Widget build(BuildContext context) => _ChartCard(
    title: 'Commission vs. delivery cut',
    subtitle: 'Cooperative revenue by source',
    legend: const [
      _Legend(color: AdminColors.accent, label: 'Store commission'),
      _Legend(color: AdminColors.text, label: 'Delivery cut'),
    ],
    child: report.series.isEmpty
        ? const _NoChartData()
        : SizedBox(
            height: 238,
            child: BarChart(
              _barChartData(context, report.series),
              duration: const Duration(milliseconds: 220),
            ),
          ),
  );
}

BarChartData _barChartData(BuildContext context, List<EarningsPoint> points) {
  final maxY = _axisMax([
    for (final point in points) point.storeCommission,
    for (final point in points) point.deliveryCut,
  ]);
  final interval = math.max(1, (points.length / 5).ceil()).toDouble();
  return BarChartData(
    minY: 0,
    maxY: maxY,
    alignment: BarChartAlignment.spaceAround,
    barTouchData: BarTouchData(
      enabled: true,
      touchTooltipData: BarTouchTooltipData(
        getTooltipColor: (_) => AdminColors.elevated,
        tooltipBorderRadius: BorderRadius.circular(10),
        getTooltipItem: (group, groupIndex, rod, rodIndex) {
          final point = points[groupIndex];
          return BarTooltipItem(
            '${point.label}\n',
            Theme.of(context).textTheme.labelLarge!
                .copyWith(color: AdminColors.text),
            children: [
              TextSpan(
                text:
                    'Store commission  K ${point.storeCommission.toStringAsFixed(2)}\n',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AdminColors.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              TextSpan(
                text: 'Delivery cut  K ${point.deliveryCut.toStringAsFixed(2)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AdminColors.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          );
        },
      ),
    ),
    gridData: FlGridData(
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) => FlLine(
        color: AdminColors.border.withValues(alpha: 0.65),
        strokeWidth: 1,
      ),
    ),
    borderData: FlBorderData(show: false),
    titlesData: FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 52,
          interval: maxY / 4,
          getTitlesWidget: (value, meta) => SideTitleWidget(
            meta: meta,
            child: Text(
              _compactMoney(value),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 10,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 30,
          interval: interval,
          getTitlesWidget: (value, meta) {
            final index = value.round();
            if (index < 0 ||
                index >= points.length ||
                (index != points.length - 1 && index % interval.round() != 0)) {
              return const SizedBox.shrink();
            }
            return SideTitleWidget(
              meta: meta,
              child: Text(
                points[index].label,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontSize: 10),
              ),
            );
          },
        ),
      ),
    ),
    barGroups: [
      for (var index = 0; index < points.length; index++)
        BarChartGroupData(
          x: index,
          barsSpace: 4,
          barRods: [
            BarChartRodData(
              toY: points[index].storeCommission,
              color: AdminColors.accent,
              width: 7,
              borderRadius: BorderRadius.circular(3),
            ),
            BarChartRodData(
              toY: points[index].deliveryCut,
              color: AdminColors.text,
              width: 7,
              borderRadius: BorderRadius.circular(3),
            ),
          ],
        ),
    ],
  );
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.subtitle,
    required this.legend,
    required this.child,
  });

  final String title;
  final String subtitle;
  final List<_Legend> legend;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          Wrap(spacing: 16, runSpacing: 8, children: legend),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _NoChartData extends StatelessWidget {
  const _NoChartData();

  @override
  Widget build(BuildContext context) => Container(
    height: 150,
    alignment: Alignment.center,
    child: Text(
      'No completed orders in this period.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class _BreakdownCard extends StatelessWidget {
  const _BreakdownCard({
    required this.title,
    required this.subtitle,
    required this.entries,
    required this.showStorePayout,
  });

  final String title;
  final String subtitle;
  final List<EarningsBreakdown> entries;
  final bool showStorePayout;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          if (entries.isEmpty)
            Text(
              'No breakdown data for this period.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            for (final entry in entries) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.label,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${entry.orderCount} orders · commission K ${entry.storeCommission.toStringAsFixed(2)} · delivery cut K ${entry.deliveryCut.toStringAsFixed(2)}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                          if (showStorePayout)
                            Text(
                              'Store payout K ${entry.storePayout.toStringAsFixed(2)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'K ${entry.cooperativeTake.toStringAsFixed(2)}',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: AdminColors.accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    ),
  );
}

class _EarningsError extends StatelessWidget {
  const _EarningsError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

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

double _axisMax(List<double> values) {
  final value = values.fold<double>(0, math.max);
  if (value <= 0) return 1;
  return (value * 1.2).ceilToDouble();
}

String _compactMoney(double value) {
  if (value >= 1000000) return 'K${(value / 1000000).toStringAsFixed(1)}m';
  if (value >= 1000) return 'K${(value / 1000).toStringAsFixed(1)}k';
  return 'K${value.toStringAsFixed(0)}';
}
