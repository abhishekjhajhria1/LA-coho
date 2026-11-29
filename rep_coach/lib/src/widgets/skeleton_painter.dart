import 'package:material_ui/material_ui.dart';

import '../pose/pose_source.dart';
import '../rust/api/types.dart';
import '../ui/luxe.dart';

// BlazePose landmark indices.
const _lShoulder = 11, _rShoulder = 12, _lElbow = 13, _rElbow = 14;
const _lWrist = 15, _rWrist = 16, _lHip = 23, _rHip = 24;
const _lKnee = 25, _rKnee = 26, _lAnkle = 27, _rAnkle = 28;
const _lHeel = 29, _rHeel = 30, _lToe = 31, _rToe = 32;

const _leftBones = [
  (_lShoulder, _lElbow),
  (_lElbow, _lWrist),
  (_lShoulder, _lHip),
  (_lHip, _lKnee),
  (_lKnee, _lAnkle),
  (_lAnkle, _lHeel),
  (_lHeel, _lToe),
  (_lAnkle, _lToe),
];
const _rightBones = [
  (_rShoulder, _rElbow),
  (_rElbow, _rWrist),
  (_rShoulder, _rHip),
  (_rHip, _rKnee),
  (_rKnee, _rAnkle),
  (_rAnkle, _rHeel),
  (_rHeel, _rToe),
  (_rAnkle, _rToe),
];
const _centerBones = [(_lShoulder, _rShoulder), (_lHip, _rHip)];

/// Joints to highlight in red for each form problem.
Set<int> jointsForIssue(CueKind kind) => switch (kind) {
  CueKind.hipsSagging || CueKind.hipsPiking => {_lHip, _rHip},
  CueKind.kneesCaving => {_lKnee, _rKnee},
  CueKind.elbowsDrifting => {_lElbow, _rElbow},
  CueKind.chestDropping ||
  CueKind.torsoLeaning ||
  CueKind.bodySwinging => {_lShoulder, _rShoulder, _lHip, _rHip},
  CueKind.unevenArms ||
  CueKind.raisedTooHigh => {_lElbow, _rElbow, _lWrist, _rWrist},
  CueKind.feetTooNarrow => {_lAnkle, _rAnkle},
  _ => const {},
};

/// Draws the detected skeleton over the camera preview.
class SkeletonPainter extends CustomPainter {
  SkeletonPainter({
    required this.frame,
    required this.issues,
    required this.accent,
    this.minLikelihood = 0.5,
  });

  final PoseFrame? frame;
  final List<CueKind> issues;
  final Color accent;
  final double minLikelihood;

  @override
  void paint(Canvas canvas, Size size) {
    final f = frame;
    final lm = f?.landmarks;
    if (f == null || lm == null) return;

    Offset? point(int i) {
      if (lm[i * 4 + 3] < minLikelihood) return null;
      return f.mapper(lm[i * 4], lm[i * 4 + 1], size);
    }

    final bad = <int>{for (final i in issues) ...jointsForIssue(i)};
    final scale = (size.shortestSide / 400).clamp(0.6, 2.5);
    final bone = Paint()
      ..strokeWidth = 2.5 * scale
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    void drawBones(List<(int, int)> bones, Color color) {
      for (final (a, b) in bones) {
        final pa = point(a);
        final pb = point(b);
        if (pa == null || pb == null) continue;
        final isBad = bad.contains(a) || bad.contains(b);
        bone.color = isBad ? Luxe.ember : color;
        canvas.drawLine(pa, pb, bone);
      }
    }

    drawBones(_centerBones, Luxe.stone);
    drawBones(_leftBones, accent);
    drawBones(_rightBones, Color.lerp(accent, Colors.white, 0.45)!);

    final joint = Paint()..style = PaintingStyle.fill;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * scale
      ..color = Colors.black54;
    for (final i in _jointIndices) {
      final p = point(i);
      if (p == null) continue;
      final isBad = bad.contains(i);
      joint.color = isBad ? Luxe.ember : Luxe.ivory;
      final r = (isBad ? 7.0 : 4.0) * scale;
      canvas.drawCircle(p, r, joint);
      canvas.drawCircle(p, r, ring);
    }

    // Head marker.
    final nose = point(0);
    if (nose != null) {
      canvas.drawCircle(
        nose,
        8 * scale,
        Paint()
          ..color = Luxe.ivory.withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 * scale,
      );
    }
  }

  static const _jointIndices = [
    _lShoulder, _rShoulder, _lElbow, _rElbow, _lWrist, _rWrist, //
    _lHip, _rHip, _lKnee, _rKnee, _lAnkle, _rAnkle,
  ];

  @override
  bool shouldRepaint(SkeletonPainter old) =>
      old.frame != frame || old.issues != issues || old.accent != accent;
}
