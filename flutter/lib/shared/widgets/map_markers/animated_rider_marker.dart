import 'dart:math' as math;

// Import dart:ui Path before materialized_path shadows it
// See: https://github.com/flutter/flutter/issues/97553
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/theme/app_colors.dart';

/// Animated rider marker with heading rotation and pulsing animation.
class AnimatedRiderMarker {
  const AnimatedRiderMarker({
    required this.point,
    required this.headingRadians,
    this.avatarUrl,
    this.isMoving = true,
    this.size = 48,
  });

  final LatLng point;

  /// Bearing in radians (0 = North / up, clockwise).
  final double headingRadians;
  final String? avatarUrl;
  final bool isMoving;
  final double size;

  Marker build() {
    return Marker(
      point: point,
      width: size,
      height: size,
      alignment: Alignment.center,
      rotate: true,
      child: _RiderMarkerContent(
        headingRadians: headingRadians,
        avatarUrl: avatarUrl,
        isMoving: isMoving,
        size: size,
      ),
    );
  }
}

class _RiderMarkerContent extends StatefulWidget {
  const _RiderMarkerContent({
    required this.headingRadians,
    required this.avatarUrl,
    required this.isMoving,
    required this.size,
  });

  final double headingRadians;
  final String? avatarUrl;
  final bool isMoving;
  final double size;

  @override
  State<_RiderMarkerContent> createState() => _RiderMarkerContentState();
}

class _RiderMarkerContentState extends State<_RiderMarkerContent>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;
  double _previousHeading = 0;
  double _targetHeading = 0;

  @override
  void initState() {
    super.initState();
    _previousHeading = widget.headingRadians;
    _targetHeading = widget.headingRadians;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (widget.isMoving) {
      _pulseController.repeat(reverse: true);
    }

    _pulseAnimation = Tween<double>(begin: 0.9, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void didUpdateWidget(covariant _RiderMarkerContent oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.headingRadians != widget.headingRadians) {
      _previousHeading = _targetHeading;
      // Shortest angular path interpolation
      var delta = (widget.headingRadians - _previousHeading) % (2 * math.pi);
      if (delta > math.pi) delta -= 2 * math.pi;
      if (delta < -math.pi) delta += 2 * math.pi;
      _targetHeading = _previousHeading + delta;
    }

    if (widget.isMoving && !_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    } else if (!widget.isMoving && _pulseController.isAnimating) {
      _pulseController.stop();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    const badgeColor = AppColors.darkPine;
    final foregroundColor = isDarkMode
        ? AppColors.sageMint
        : AppColors.paleHoneydew;
    const borderColor = AppColors.sageMint;

    return Stack(
      alignment: Alignment.center,
      children: [
        // Pulsing sageMint halo
        AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, _) {
            return Transform.scale(
              scale: _pulseAnimation.value,
              child: Container(
                width: widget.size * 0.88,
                height: widget.size * 0.88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.sageMint.withValues(
                    alpha: isDarkMode ? 0.24 : 0.35,
                  ),
                ),
              ),
            );
          },
        ),
        // Heading-rotated rider marker
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: _previousHeading, end: _targetHeading),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          builder: (context, bearingRadians, child) {
            return Transform.rotate(angle: bearingRadians, child: child);
          },
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Directional heading pointer at top edge
                const Positioned(
                  top: 0,
                  child: CustomPaint(
                    size: Size(12, 8),
                    painter: _DirectionPointerPainter(
                      color: AppColors.sageMint,
                    ),
                  ),
                ),
                // Main rider badge
                Container(
                  width: widget.size * 0.74,
                  height: widget.size * 0.74,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: badgeColor,
                    border: Border.all(color: borderColor, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.obsidianGreen.withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Center(
                    child:
                        widget.avatarUrl != null && widget.avatarUrl!.isNotEmpty
                        ? CircleAvatar(
                            radius: widget.size * 0.28,
                            backgroundImage: NetworkImage(widget.avatarUrl!),
                            backgroundColor: AppColors.paleHoneydew,
                          )
                        : Icon(
                            Icons.delivery_dining,
                            color: foregroundColor,
                            size: widget.size * 0.42,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DirectionPointerPainter extends CustomPainter {
  const _DirectionPointerPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final path = ui.Path()
      ..moveTo(size.width / 2, 0)
      ..lineTo(0, size.height)
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _DirectionPointerPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
