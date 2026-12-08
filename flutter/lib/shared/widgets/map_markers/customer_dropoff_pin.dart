// Import dart:ui Path before materialized_path shadows it
// See: https://github.com/flutter/flutter/issues/97553
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/theme/app_colors.dart';

/// Custom Customer Drop-off Pin in obsidianGreen / paleHoneydew with pulsing sageMint halo.
class CustomerDropoffPin {
  const CustomerDropoffPin({
    required this.point,
    this.size = 48,
    this.showHalo = true,
  });

  final LatLng point;
  final double size;
  final bool showHalo;

  Marker build(BuildContext context) {
    return Marker(
      point: point,
      width: size * 1.4,
      height: size * 1.4,
      alignment: Alignment.center,
      rotate: false,
      child: _CustomerDropoffPinWidget(size: size, showHalo: showHalo),
    );
  }
}

class _CustomerDropoffPinWidget extends StatefulWidget {
  const _CustomerDropoffPinWidget({required this.size, required this.showHalo});

  final double size;
  final bool showHalo;

  @override
  State<_CustomerDropoffPinWidget> createState() =>
      _CustomerDropoffPinWidgetState();
}

class _CustomerDropoffPinWidgetState extends State<_CustomerDropoffPinWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _haloController;

  @override
  void initState() {
    super.initState();
    _haloController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    if (widget.showHalo) {
      _haloController.repeat(reverse: false);
    }
  }

  @override
  void didUpdateWidget(covariant _CustomerDropoffPinWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showHalo && !_haloController.isAnimating) {
      _haloController.repeat(reverse: false);
    } else if (!widget.showHalo && _haloController.isAnimating) {
      _haloController.stop();
    }
  }

  @override
  void dispose() {
    _haloController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pinFill = isDark ? AppColors.paleHoneydew : AppColors.obsidianGreen;
    final pinIconColor = isDark
        ? AppColors.obsidianGreen
        : AppColors.paleHoneydew;

    return Stack(
      alignment: Alignment.center,
      children: [
        if (widget.showHalo)
          AnimatedBuilder(
            animation: _haloController,
            builder: (context, _) {
              final t = _haloController.value;
              final scale = 0.75 + t * 0.65;
              final opacity = (1.0 - t) * 0.55;
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.sageMint.withValues(alpha: opacity),
                    border: Border.all(
                      color: AppColors.sageMint.withValues(
                        alpha: opacity * 1.2,
                      ),
                      width: 2,
                    ),
                  ),
                ),
              );
            },
          ),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: widget.size * 0.76,
              height: widget.size * 0.76,
              decoration: BoxDecoration(
                color: pinFill,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.sageMint, width: 2.5),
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
                  Icons.location_on,
                  color: pinIconColor,
                  size: widget.size * 0.40,
                ),
              ),
            ),
            SizedBox(
              width: widget.size * 0.30,
              height: widget.size * 0.20,
              child: CustomPaint(painter: _DropoffCapPainter(color: pinFill)),
            ),
          ],
        ),
      ],
    );
  }
}

class _DropoffCapPainter extends CustomPainter {
  const _DropoffCapPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final path = ui.Path()
      ..moveTo(size.width / 2, size.height)
      ..lineTo(0, 0)
      ..lineTo(size.width, 0)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _DropoffCapPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
