import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/theme/app_colors.dart';

/// Route Polyline Layer with forestEmerald remaining route and sageMint traveled portion.
class RoutePolylineLayer extends StatelessWidget {
  const RoutePolylineLayer({
    super.key,
    required this.points,
    this.traveledPoints = const [],
    this.strokeWidth = 5.5,
  });

  final List<LatLng> points;
  final List<LatLng> traveledPoints;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2 && traveledPoints.length < 2) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    const remainingColor = AppColors.forestEmerald;
    final remainingBorder = isDark
        ? AppColors.sageMint.withValues(alpha: 0.75)
        : AppColors.paleHoneydew;
    final traveledColor = AppColors.sageMint.withValues(alpha: 0.45);
    final traveledBorder = isDark
        ? AppColors.obsidianGreen
        : AppColors.forestEmerald;

    return PolylineLayer(
      polylines: [
        if (points.length >= 2)
          Polyline(
            points: points,
            color: remainingColor,
            strokeWidth: strokeWidth,
            borderColor: remainingBorder,
            borderStrokeWidth: 2.0,
          ),
        if (traveledPoints.length >= 2)
          Polyline(
            points: traveledPoints,
            color: traveledColor,
            strokeWidth: strokeWidth * 0.9,
            borderColor: traveledBorder,
            borderStrokeWidth: 1.5,
          ),
      ],
    );
  }
}
