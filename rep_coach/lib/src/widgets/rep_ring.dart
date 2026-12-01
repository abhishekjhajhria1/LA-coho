import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/luxe.dart';

/// Circular counter: the arc shows how far into the current rep the user is
/// (or the hold progress), the centre shows the count.
class RepRing extends StatelessWidget {
  const RepRing({
    super.key,
    required this.value,
    required this.label,
    required this.progress,
    required this.color,
    this.size = 150,
  });

  final String value;
  final String label;

  /// 0..1 arc fill.
  final double progress;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(progress.clamp(0, 1), color),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                child: Text(
                  value,
                  style: Luxe.display(size * 0.42)
                      .copyWith(fontFeatures: Luxe.tabular),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: size * 0.085,
                  color: Luxe.stone,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.018;
    final rect = Offset.zero & size;
    final inner = rect.deflate(stroke / 2);
    canvas.drawCircle(
      rect.center,
      size.width / 2,
      Paint()..color = Luxe.ink.withValues(alpha: 0.62),
    );
    final track = Paint()
      ..color = Luxe.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(inner, 0, math.pi * 2, false, track);
    if (progress > 0) {
      final arc = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke;
      canvas.drawArc(inner, -math.pi / 2, math.pi * 2 * progress, false, arc);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}
