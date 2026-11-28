import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Badge;

import '../pose/pose_source.dart';
import '../rust/api/types.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_controller.dart';

enum ShareCardStyle { aurora, neon, mono }

enum ShareCardShape { story, square }

/// A poster of the workout: big number, form score, stats, badges and the
/// skeleton of the user's best rep.
class ShareCard extends StatelessWidget {
  const ShareCard({
    super.key,
    required this.result,
    this.rewards,
    this.style = ShareCardStyle.aurora,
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

  List<Color> get _gradient {
    final c = exerciseColor(result.info.kind);
    return switch (style) {
      ShareCardStyle.aurora => [
        Color.lerp(c, Colors.black, 0.1)!,
        const Color(0xFF1B1F3B),
        const Color(0xFF090A0F),
      ],
      ShareCardStyle.neon => [
        const Color(0xFF0D0221),
        Color.lerp(c, const Color(0xFFFF00E5), 0.35)!,
        const Color(0xFF0D0221),
      ],
      ShareCardStyle.mono => [
        const Color(0xFF111111),
        const Color(0xFF1F1F1F),
        const Color(0xFF000000),
      ],
    };
  }

  Color get _accent => style == ShareCardStyle.mono
      ? Colors.white
      : exerciseColor(result.info.kind);

  @override
  Widget build(BuildContext context) {
    final r = result;
    final s = r.summary;
    final timed = r.info.isTimed;
    final big = timed ? formatClock(r.holdMs) : '${r.reps}';
    final unit = timed ? 'HOLD' : 'REPS';
    final story = shape == ShareCardShape.story;
    final quality = s.averageQuality;
    final hr = r.heartRate;
    final badges = rewards?.newBadges ?? const <Badge>[];
    final records = rewards?.newRecords ?? const <PersonalRecord>[];
    final streak = rewards?.streakDays ?? 0;

    final stats = <(String, String)>[
      if (!timed && s.averageRepMs > 0)
        ('TEMPO', formatSeconds(s.averageRepMs)),
      ('KCAL', r.calories.round().toString()),
      if (hr != null) ('AVG HR', hr.averageBpm.round().toString()),
      if (timed)
        ('BEST', formatClock(s.bestHoldMs))
      else
        ('FULL RANGE', '${s.fullRangeReps}'),
    ];

    return SizedBox.fromSize(
      size: logicalSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: _gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          children: [
            if (r.bestPose != null)
              Positioned(
                right: story ? -20 : -10,
                top: story ? 150 : 40,
                width: story ? 260 : 190,
                height: story ? 330 : 260,
                child: CustomPaint(
                  painter: PoseArtPainter(r.bestPose!, _accent),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.bolt, color: _accent, size: 18),
                      const SizedBox(width: 4),
                      const Text(
                        'REP COACH',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      if (streak > 1)
                        Text(
                          '🔥 $streak-day streak',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: story ? 36 : 14),
                  Text(
                    r.info.name.toUpperCase(),
                    style: TextStyle(
                      color: _accent,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    big,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: story ? 120 : 84,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -4,
                    ),
                  ),
                  Text(
                    unit,
                    style: const TextStyle(
                      color: Colors.white70,
                      letterSpacing: 6,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (!timed && s.reps > 0)
                    Row(
                      children: [
                        SizedBox.square(
                          dimension: 46,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              CircularProgressIndicator(
                                value: quality / 100,
                                strokeWidth: 5,
                                color: _accent,
                                backgroundColor: Colors.white24,
                              ),
                              Center(
                                child: Text(
                                  '${quality.round()}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'FORM SCORE\n${qualityLabel(quality).toUpperCase()}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                  const Spacer(),
                  if (records.isNotEmpty)
                    _Ribbon(text: '🏆 NEW PERSONAL RECORD', color: _accent),
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final b in badges.take(3))
                          _Ribbon(
                            text: '🏅 ${b.name}',
                            color: badgeTierColor(b.tier),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final (label, value) in stats.take(4))
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                value,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                label,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 9,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  if (story) ...[
                    const SizedBox(height: 14),
                    Text(
                      [
                        if (username != null) '@$username',
                        _date(r.startedAt),
                        r.plan.describe(r.info),
                      ].join('  ·  '),
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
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

  static String _date(DateTime t) {
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ];
    return '${t.day} ${months[t.month - 1]} ${t.year}';
  }
}

class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.2),
      border: Border.all(color: color),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

/// Glowing skeleton art of a pose, scaled to fit without distortion.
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
      ..color = color.withValues(alpha: 0.35)
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    final line = Paint()
      ..color = color
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    for (final paint in [glow, line]) {
      for (final (a, b) in _bones) {
        final pa = pts[a], pb = pts[b];
        if (pa != null && pb != null) canvas.drawLine(t(pa), t(pb), paint);
      }
    }
    final dot = Paint()..color = Colors.white;
    for (final i in const [11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28]) {
      final p = pts[i];
      if (p != null) canvas.drawCircle(t(p), 4.5, dot);
    }
    final nose = pts[0];
    if (nose != null) {
      canvas.drawCircle(
        t(nose),
        11,
        Paint()..color = color.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(PoseArtPainter old) =>
      old.frame != frame || old.color != color;
}
