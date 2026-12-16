import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pickapp/shared/theme/app_colors.dart';

class PickAppTruckLoader extends StatefulWidget {
  const PickAppTruckLoader({
    super.key,
    this.width = 200,
    this.height = 100,
    this.message,
  });

  final double width;
  final double height;
  final String? message;

  @override
  State<PickAppTruckLoader> createState() => _PickAppTruckLoaderState();
}

class _PickAppTruckLoaderState extends State<PickAppTruckLoader>
    with TickerProviderStateMixin {
  late final AnimationController _bodyController;
  late final AnimationController _roadController;

  @override
  void initState() {
    super.initState();
    _bodyController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat();
    _roadController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _bodyController.dispose();
    _roadController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Semantics(
      liveRegion: true,
      label: widget.message ?? 'Loading PickApp',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: widget.width,
            height: widget.height,
            child: ClipRect(
              child: AnimatedBuilder(
                animation: Listenable.merge([_bodyController, _roadController]),
                builder: (context, _) {
                  final bodyProgress = _bodyController.value;
                  final suspension = 3 * (1 - (2 * bodyProgress - 1).abs());
                  return CustomPaint(
                    key: const ValueKey('pickapp-truck-loader-paint'),
                    size: Size(widget.width, widget.height),
                    painter: _TruckPainter(
                      suspension: suspension,
                      roadProgress: _roadController.value,
                      wheelRotation: _roadController.value * math.pi * 4,
                      outlineColor: isDark
                          ? AppColors.sageMint
                          : AppColors.obsidianGreen,
                      roadDashColor: isDark
                          ? AppColors.sageMint.withValues(alpha: 0.55)
                          : AppColors.forestEmerald.withValues(alpha: 0.45),
                      cargoColor: AppColors.paleHoneydew,
                      cabColor: AppColors.forestEmerald,
                      windowColor: isDark
                          ? AppColors.sageMint
                          : AppColors.paleHoneydew,
                      lampColor: AppColors.warmAmber,
                      wheelFillColor: isDark
                          ? AppColors.evergreenSlate
                          : AppColors.obsidianGreen,
                    ),
                  );
                },
              ),
            ),
          ),
          if (widget.message != null) ...[
            const SizedBox(height: 8),
            Text(
              widget.message!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TruckPainter extends CustomPainter {
  const _TruckPainter({
    required this.suspension,
    required this.roadProgress,
    required this.wheelRotation,
    required this.outlineColor,
    required this.roadDashColor,
    required this.cargoColor,
    required this.cabColor,
    required this.windowColor,
    required this.lampColor,
    required this.wheelFillColor,
  });

  final double suspension;
  final double roadProgress;
  final double wheelRotation;
  final Color outlineColor;
  final Color roadDashColor;
  final Color cargoColor;
  final Color cabColor;
  final Color windowColor;
  final Color lampColor;
  final Color wheelFillColor;

  static const _stageWidth = 200.0;
  static const _stageHeight = 100.0;
  static const _roadY = 94.0;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(
      size.width / _stageWidth,
      size.height / _stageHeight,
    );
    canvas
      ..save()
      ..translate(
        (size.width - _stageWidth * scale) / 2,
        (size.height - _stageHeight * scale) / 2,
      )
      ..scale(scale);

    _paintLamppost(canvas);
    _paintRoad(canvas);
    _paintTruck(canvas);

    canvas.restore();
  }

  void _paintLamppost(Canvas canvas) {
    final x = _stageWidth * 1.1 - roadProgress * 350;
    final stroke = Paint()
      ..color = outlineColor.withValues(alpha: 0.75)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas
      ..drawLine(Offset(x, 8), Offset(x, _roadY), stroke)
      ..drawLine(Offset(x - 9, 8), Offset(x + 2, 8), stroke)
      ..drawLine(Offset(x + 2, 8), Offset(x + 5, 13), stroke);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 11, 5, 8, 6),
        const Radius.circular(2),
      ),
      Paint()..color = lampColor,
    );
  }

  void _paintRoad(Canvas canvas) {
    final baseline = Paint()
      ..color = outlineColor.withValues(alpha: 0.65)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(0, _roadY),
      const Offset(_stageWidth, _roadY),
      baseline,
    );

    final dashPaint = Paint()
      ..color = roadDashColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < 7; index++) {
      final x = ((index * 48 - roadProgress * 350) % (_stageWidth + 48)) - 24;
      canvas.drawLine(
        Offset(x, _roadY - 5),
        Offset(x + 14, _roadY - 5),
        dashPaint,
      );
    }
  }

  void _paintTruck(Canvas canvas) {
    const cargoRect = Rect.fromLTWH(39, 38, 84, 27);
    final bodyOutline = Paint()
      ..color = outlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final cargo = RRect.fromRectAndRadius(cargoRect, const Radius.circular(4));
    canvas
      ..save()
      ..translate(0, suspension)
      ..drawRRect(cargo, Paint()..color = cargoColor)
      ..drawRRect(cargo, bodyOutline);

    final cargoStripe = Paint()
      ..color = cabColor
      ..strokeWidth = 4;
    canvas.drawLine(const Offset(45, 59), const Offset(116, 59), cargoStripe);

    final cabPath = Path()
      ..moveTo(123, 47)
      ..lineTo(147, 47)
      ..quadraticBezierTo(154, 47, 159, 56)
      ..lineTo(159, 65)
      ..lineTo(123, 65)
      ..close();
    canvas
      ..drawPath(cabPath, Paint()..color = cabColor)
      ..drawPath(cabPath, bodyOutline);

    final windshieldPath = Path()
      ..moveTo(147, 50)
      ..quadraticBezierTo(151, 51, 155, 57)
      ..lineTo(147, 57)
      ..close();
    canvas.drawPath(windshieldPath, Paint()..color = windowColor);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(153, 60, 6, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = lampColor,
    );
    canvas.drawLine(
      const Offset(39, 65),
      const Offset(160, 65),
      Paint()
        ..color = outlineColor
        ..strokeWidth = 2,
    );

    _paintWheel(canvas, const Offset(61, 82));
    _paintWheel(canvas, const Offset(137, 82));
    canvas.restore();
  }

  void _paintWheel(Canvas canvas, Offset center) {
    const radius = 12.0;
    final wheelPaint = Paint()..color = wheelFillColor;
    canvas.drawCircle(center, radius, wheelPaint);
    canvas.drawCircle(
      center,
      7,
      Paint()
        ..color = windowColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(wheelRotation);
    final spokePaint = Paint()
      ..color = cargoColor
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < 4; index++) {
      canvas.drawLine(const Offset(0, -5), const Offset(0, 5), spokePaint);
      canvas.rotate(math.pi / 4);
    }
    canvas
      ..restore()
      ..drawCircle(center, 2.2, Paint()..color = cargoColor);
  }

  @override
  bool shouldRepaint(covariant _TruckPainter oldDelegate) =>
      suspension != oldDelegate.suspension ||
      roadProgress != oldDelegate.roadProgress ||
      wheelRotation != oldDelegate.wheelRotation ||
      outlineColor != oldDelegate.outlineColor;
}
