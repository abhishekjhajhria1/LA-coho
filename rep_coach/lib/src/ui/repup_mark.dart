import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'luxe.dart';
import 'repup_mark.g.dart';

/// The RepUp mark: a rep ring whose dot rises out of it, around a serif R.
/// Drawn from the same geometry as the launcher icon (tool/brand/brand.py).
class RepUpMark extends StatelessWidget {
  const RepUpMark({
    super.key,
    this.size = 64,
    this.ring = Luxe.gold,
    this.letter = Luxe.ivory,
  });

  final double size;
  final Color ring;
  final Color letter;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'RepUp',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _MarkPainter(ring, letter)),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.ring, this.letter);
  final Color ring;
  final Color letter;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / kMarkBox.width;
    canvas
      ..scale(scale)
      ..translate(-kMarkBox.left, -kMarkBox.top);
    const gap = kMarkGapDegrees * math.pi / 180;
    canvas.drawArc(
      Rect.fromCircle(center: kMarkCenter, radius: kMarkRingRadius),
      -math.pi / 2 + gap,
      2 * math.pi - 2 * gap,
      false,
      Paint()
        ..color = ring
        ..style = PaintingStyle.stroke
        ..strokeWidth = kMarkRingWidth
        ..strokeCap = StrokeCap.round,
    );
    canvas
      ..drawCircle(kMarkDot, kMarkDotRadius, Paint()..color = ring)
      ..drawPath(markLetterPath(), Paint()..color = letter);
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.ring != ring || old.letter != letter;
}

/// The mark beside the RepUp wordmark.
class RepUpLogo extends StatelessWidget {
  const RepUpLogo({super.key, this.height = 40, this.color = Luxe.ivory});

  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      RepUpMark(size: height, letter: color),
      SizedBox(width: height * 0.22),
      Text(
        'RepUp',
        style: Luxe.display(height * 0.78, color: color, height: 1),
      ),
    ],
  );
}
