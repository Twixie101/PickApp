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
                    ),
                  );
                },
              ),
            ),
          ),
          if (widget.message != null) ...[
            const SizedBox(height: 4),
            Text(
              widget.message!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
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
  });

  final double suspension;
  final double roadProgress;
  final double wheelRotation;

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
      ..color = AppColors.darkBorder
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
      Paint()..color = AppColors.warmAmber,
    );
  }

  void _paintRoad(Canvas canvas) {
    final baseline = Paint()
      ..color = AppColors.darkBorder
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(0, _roadY),
      const Offset(_stageWidth, _roadY),
      baseline,
    );

    final dashPaint = Paint()
      ..color = AppColors.deepEmerald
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
      ..color = AppColors.darkBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final cargo = RRect.fromRectAndRadius(cargoRect, const Radius.circular(4));
    canvas
      ..save()
      ..translate(0, suspension)
      ..drawRRect(cargo, Paint()..color = AppColors.paleMint)
      ..drawRRect(cargo, bodyOutline);

    final cargoStripe = Paint()
      ..color = AppColors.primaryEmerald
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
      ..drawPath(cabPath, Paint()..color = AppColors.primaryEmerald)
      ..drawPath(cabPath, bodyOutline);

    final windshieldPath = Path()
      ..moveTo(147, 50)
      ..quadraticBezierTo(151, 51, 155, 57)
      ..lineTo(147, 57)
      ..close();
    canvas.drawPath(windshieldPath, Paint()..color = AppColors.brightEmerald);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(153, 60, 6, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = AppColors.deepEmerald,
    );
    canvas.drawLine(
      const Offset(39, 65),
      const Offset(160, 65),
      Paint()
        ..color = AppColors.darkBorder
        ..strokeWidth = 2,
    );

    _paintWheel(canvas, const Offset(61, 82));
    _paintWheel(canvas, const Offset(137, 82));
    canvas.restore();
  }

  void _paintWheel(Canvas canvas, Offset center) {
    const radius = 12.0;
    final wheelPaint = Paint()..color = AppColors.darkBorder;
    canvas.drawCircle(center, radius, wheelPaint);
    canvas.drawCircle(
      center,
      7,
      Paint()
        ..color = AppColors.brightEmerald
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(wheelRotation);
    final spokePaint = Paint()
      ..color = AppColors.paleMint
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < 4; index++) {
      canvas.drawLine(const Offset(0, -5), const Offset(0, 5), spokePaint);
      canvas.rotate(math.pi / 4);
    }
    canvas
      ..restore()
      ..drawCircle(center, 2.2, Paint()..color = AppColors.paleMint);
  }

  @override
  bool shouldRepaint(covariant _TruckPainter oldDelegate) =>
      suspension != oldDelegate.suspension ||
      roadProgress != oldDelegate.roadProgress ||
      wheelRotation != oldDelegate.wheelRotation;
}
