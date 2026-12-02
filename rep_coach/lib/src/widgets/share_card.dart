import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Badge;

import '../pose/pose_source.dart';
import '../rust/api/types.dart';
import '../ui/luxe.dart';
import '../ui/repup_mark.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_controller.dart';
import '../l10n/i18n.dart';

enum ShareCardStyle { noir, ivory, mono }

enum ShareCardShape { story, square }

/// A poster of the workout: the number, form, stats, honours and a fine-line
/// drawing of the user's best rep.
class ShareCard extends StatelessWidget {
  const ShareCard({
    super.key,
    required this.result,
    this.rewards,
    this.style = ShareCardStyle.noir,
    this.shape = ShareCardShape.story,
    this.username,
  });

  final WorkoutResult result;
  final WorkoutRewards? rewards;
  final ShareCardStyle style;
  final ShareCardShape shape;
  final String? username;

  /// Logical size; captured at 3× for a 1080-pixel-wide image.
  Size get logicalSize => shape == ShareCardShape.story
      ? const Size(360, 640)
      : const Size(360, 360);

  ({Color bg, Color fg, Color muted, Color accent, Color line}) get _palette =>
      switch (style) {
        ShareCardStyle.noir => (
          bg: Luxe.ink,
          fg: Luxe.ivory,
          muted: Luxe.stone,
          accent: Luxe.gold,
          line: Luxe.line,
        ),
        ShareCardStyle.ivory => (
          bg: const Color(0xFFEFE9DE),
          fg: const Color(0xFF151413),
          muted: const Color(0xFF6E675C),
          accent: const Color(0xFF8C6D3D),
          line: const Color(0xFFD6CDBE),
        ),
        ShareCardStyle.mono => (
          bg: Colors.black,
          fg: Colors.white,
          muted: const Color(0xFF9A9A9A),
          accent: Colors.white,
          line: const Color(0xFF333333),
        ),
      };

  @override
  Widget build(BuildContext context) {
    final r = result;
    final s = r.summary;
    final c = _palette;
    final timed = r.info.isTimed;
    final big = timed ? formatClock(r.holdMs) : '${r.reps}';
    final story = shape == ShareCardShape.story;
    final quality = s.averageQuality;
    final hr = r.heartRate;
    final badges = rewards?.newBadges ?? const <Badge>[];
    final records = rewards?.newRecords ?? const <PersonalRecord>[];
    final streak = rewards?.streakDays ?? 0;

    TextStyle serif(double size, [Color? color]) => TextStyle(
      fontFamily: Luxe.serif,
      fontFamilyFallback: Luxe.fallback,
      fontSize: size,
      height: 1,
      color: color ?? c.fg,
      letterSpacing: -0.5,
    );
    TextStyle label([Color? color]) => TextStyle(
      fontFamily: Luxe.sans,
      fontFamilyFallback: Luxe.fallback,
      fontSize: 8.5,
      fontWeight: FontWeight.w600,
      letterSpacing: Luxe.tracking(1.8),
      color: color ?? c.muted,
    );

    final stats = <(String, String)>[
      if (!timed && s.reps > 0) (t('FORM'), '${quality.round()}'),
      (t('KCAL'), r.calories.round().toString()),
      if (hr != null) (t('AVG HR'), hr.averageBpm.round().toString()),
      if (timed)
        (t('BEST'), formatClock(s.bestHoldMs))
      else
        (t('FULL RANGE'), '${s.fullRangeReps}'),
    ];

    return SizedBox.fromSize(
      size: logicalSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.bg,
          gradient: style == ShareCardStyle.noir
              ? const RadialGradient(
                  center: Alignment(0.7, -0.4),
                  radius: 1.1,
                  colors: [Color(0xFF1E1A12), Luxe.ink],
                )
              : null,
        ),
        child: Stack(
          children: [
            if (r.bestPose != null)
              Positioned(
                right: story ? -6 : 0,
                top: story ? 170 : 56,
                width: story ? 230 : 170,
                height: story ? 300 : 230,
                child: CustomPaint(
                  painter: PoseArtPainter(r.bestPose!, c.accent),
                ),
              ),
            Padding(
              padding: EdgeInsets.all(story ? 28 : 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      RepUpMark(size: 22, ring: c.accent, letter: c.fg),
                      const SizedBox(width: 8),
                      Text(
                        'RepUp',
                        style: serif(18).copyWith(fontStyle: FontStyle.italic),
                      ),
                      const Spacer(),
                      if (streak > 1)
                        Text(
                          tp(streak, '{0}-DAY STREAK', '{0}-DAY STREAK'),
                          style: label(),
                        ),
                    ],
                  ),
                  SizedBox(height: story ? 64 : 18),
                  Text(r.info.name.toUpperCase(), style: label(c.accent)),
                  const SizedBox(height: 10),
                  Text(
                    big,
                    style: serif(story ? 150 : 96).copyWith(letterSpacing: -4),
                  ),
                  const SizedBox(height: 6),
                  Text(timed ? t('HELD') : t('REPS'), style: label()),
                  if (!timed && s.reps > 0) ...[
                    const SizedBox(height: 18),
                    Text(
                      qualityLabel(quality),
                      style: serif(
                        22,
                        c.accent,
                      ).copyWith(fontStyle: FontStyle.italic),
                    ),
                  ],
                  const Spacer(),
                  if (records.isNotEmpty || badges.isNotEmpty) ...[
                    if (records.isNotEmpty)
                      T('PERSONAL RECORD', style: label(c.accent)),
                    for (final b in badges.take(2))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(b.name.toUpperCase(), style: label(c.fg)),
                      ),
                    const SizedBox(height: 16),
                  ],
                  Container(height: 1, color: c.line),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      for (final (name, value) in stats.take(4))
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(value, style: serif(24)),
                              const SizedBox(height: 6),
                              Text(name, style: label()),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (story) ...[
                    const SizedBox(height: 18),
                    Text(
                      [
                        if (username != null && username!.isNotEmpty)
                          username!.toUpperCase(),
                        _date(r.startedAt),
                        r.plan.describe(r.info).toUpperCase(),
                      ].join('   ·   '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: label(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _date(DateTime day) => formatDate(day).toUpperCase();
}

/// Fine-line drawing of a pose, scaled to fit without distortion.
class PoseArtPainter extends CustomPainter {
  PoseArtPainter(this.frame, this.color);
  final PoseFrame frame;
  final Color color;

  static const _bones = [
    (11, 12),
    (11, 13),
    (13, 15),
    (12, 14),
    (14, 16),
    (11, 23),
    (12, 24),
    (23, 24), //
    (23, 25), (25, 27), (24, 26), (26, 28), (27, 31), (28, 32),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final lm = frame.landmarks;
    if (lm == null) return;
    final pts = <int, Offset>{};
    for (var i = 0; i < 33; i++) {
      if (lm[i * 4 + 3] < 0.5) continue;
      pts[i] = frame.mapper(lm[i * 4], lm[i * 4 + 1], frame.imageSize);
    }
    if (pts.length < 6) return;
    final xs = pts.values.map((p) => p.dx);
    final ys = pts.values.map((p) => p.dy);
    final minX = xs.reduce(math.min), maxX = xs.reduce(math.max);
    final minY = ys.reduce(math.min), maxY = ys.reduce(math.max);
    final w = math.max(maxX - minX, 1.0), h = math.max(maxY - minY, 1.0);
    final scale = math.min(size.width / w, size.height / h) * 0.9;
    final offset = Offset(
      (size.width - w * scale) / 2 - minX * scale,
      (size.height - h * scale) / 2 - minY * scale,
    );
    Offset t(Offset p) => p * scale + offset;

    final glow = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final paint in [glow, line]) {
      for (final (a, b) in _bones) {
        final pa = pts[a], pb = pts[b];
        if (pa != null && pb != null) canvas.drawLine(t(pa), t(pb), paint);
      }
    }
    final dot = Paint()..color = color;
    for (final i in const [11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28]) {
      final p = pts[i];
      if (p != null) canvas.drawCircle(t(p), 2.6, dot);
    }
    final nose = pts[0];
    if (nose != null) {
      canvas.drawCircle(
        t(nose),
        9,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(PoseArtPainter old) =>
      old.frame != frame || old.color != color;
}
