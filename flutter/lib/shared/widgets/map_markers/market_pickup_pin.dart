// Import dart:ui Path before materialized_path shadows it
// See: https://github.com/flutter/flutter/issues/97553
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/theme/app_colors.dart';

/// Custom Market Pickup Pin - Forest Emerald pin with storefront icon.
class MarketPickupPin {
  const MarketPickupPin({required this.point, this.size = 40});

  final LatLng point;
  final double size;

  Marker build(BuildContext context) {
    return Marker(
      point: point,
      width: size,
      height: size * 1.25,
      alignment: Alignment.topCenter,
      rotate: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Pin body with icon
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: AppColors.forestEmerald,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.paleHoneydew, width: 2),
              boxShadow: [
                BoxShadow(
                  color: AppColors.obsidianGreen.withValues(alpha: 0.35),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Center(
              child: Icon(
                Icons.storefront_rounded,
                color: AppColors.paleHoneydew,
                size: size * 0.52,
              ),
            ),
          ),
          // Pin tail - simple triangle using a rotated triangle container
          SizedBox(
            width: size * 0.38,
            height: size * 0.25,
            child: const CustomPaint(
              painter: _TrianglePainter(AppColors.forestEmerald),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrianglePainter extends CustomPainter {
  const _TrianglePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Draw a simple triangle at the bottom using a Path
    final path = ui.Path()
      ..moveTo(size.width / 2, size.height)
      ..lineTo(0, 0)
      ..lineTo(size.width, 0)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _TrianglePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
