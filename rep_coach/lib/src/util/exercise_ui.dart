import 'package:material_ui/material_ui.dart';

import '../rust/api/exercises.dart';
import '../rust/api/types.dart';

/// Display name, e.g. "Push-up".
String exerciseName(ExerciseKind kind) => exerciseInfo(kind: kind).name;

/// Visual identity (icon + accent colour) for each exercise.
IconData exerciseIcon(ExerciseKind kind) => switch (kind) {
  ExerciseKind.squat => Icons.accessibility_new,
  ExerciseKind.pushUp => Icons.sports_gymnastics,
  ExerciseKind.bicepCurl => Icons.fitness_center,
  ExerciseKind.shoulderPress => Icons.keyboard_double_arrow_up,
  ExerciseKind.lunge => Icons.directions_walk,
  ExerciseKind.jumpingJack => Icons.directions_run,
  ExerciseKind.sitUp => Icons.airline_seat_recline_normal,
  ExerciseKind.lateralRaise => Icons.accessibility,
  ExerciseKind.plank => Icons.timer_outlined,
  ExerciseKind.pullUp => Icons.vertical_align_top,
  ExerciseKind.tricepDip => Icons.chair_alt_outlined,
  ExerciseKind.gluteBridge => Icons.landscape_outlined,
  ExerciseKind.highKnees => Icons.directions_run_outlined,
  ExerciseKind.burpee => Icons.bolt,
  ExerciseKind.mountainClimber => Icons.terrain,
  ExerciseKind.wallSit => Icons.event_seat_outlined,
};

Color exerciseColor(ExerciseKind kind) => switch (kind) {
  ExerciseKind.squat => const Color(0xFF00C2A8),
  ExerciseKind.pushUp => const Color(0xFFFF7A45),
  ExerciseKind.bicepCurl => const Color(0xFF5B8CFF),
  ExerciseKind.shoulderPress => const Color(0xFFB37FEB),
  ExerciseKind.lunge => const Color(0xFF36CFC9),
  ExerciseKind.jumpingJack => const Color(0xFFFFC53D),
  ExerciseKind.sitUp => const Color(0xFFFF85C0),
  ExerciseKind.lateralRaise => const Color(0xFF73D13D),
  ExerciseKind.plank => const Color(0xFFFF4D4F),
  ExerciseKind.pullUp => const Color(0xFF9254DE),
  ExerciseKind.tricepDip => const Color(0xFF13C2C2),
  ExerciseKind.gluteBridge => const Color(0xFFF759AB),
  ExerciseKind.highKnees => const Color(0xFFFFA940),
  ExerciseKind.burpee => const Color(0xFFFF4D4F),
  ExerciseKind.mountainClimber => const Color(0xFF95DE64),
  ExerciseKind.wallSit => const Color(0xFF597EF7),
};

String categoryLabel(ExerciseCategory? c) => switch (c) {
  null => 'All',
  ExerciseCategory.legs => 'Legs',
  ExerciseCategory.upperBody => 'Upper body',
  ExerciseCategory.core => 'Core',
  ExerciseCategory.cardio => 'Cardio',
};

/// Heart-rate zone colours, zone 1..5.
const hrZoneColors = [
  Color(0xFF8C8C8C),
  Color(0xFF4DA3FF),
  Color(0xFF52C41A),
  Color(0xFFFFA940),
  Color(0xFFFF4D4F),
];

const hrZoneNames = ['Warm up', 'Easy', 'Aerobic', 'Threshold', 'Max'];

Color badgeTierColor(BadgeTier tier) => switch (tier) {
  BadgeTier.bronze => const Color(0xFFD48C55),
  BadgeTier.silver => const Color(0xFFC0C9D4),
  BadgeTier.gold => const Color(0xFFFFC53D),
  BadgeTier.legendary => const Color(0xFFB37FEB),
};

/// "3 min ago", "2 h ago", "Mon".
String timeAgo(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  return '${t.day}/${t.month}/${t.year}';
}

/// "3 h", "2 days" until [t].
String timeLeft(DateTime t, {DateTime? now}) {
  final d = t.difference(now ?? DateTime.now());
  if (d.isNegative) return '0 min';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 48) return '${d.inHours} h';
  return '${d.inDays} days';
}

/// Shared avatar palette (server sends 0..11).
const avatarColors = [
  Color(0xFF00C2A8), Color(0xFFFF7A45), Color(0xFF5B8CFF), Color(0xFFB37FEB), //
  Color(0xFF36CFC9), Color(0xFFFFC53D), Color(0xFFFF85C0), Color(0xFF73D13D),
  Color(0xFFFF4D4F), Color(0xFF9254DE), Color(0xFF13C2C2), Color(0xFFF759AB),
];

Color severityColor(CueSeverity severity) => switch (severity) {
  CueSeverity.info => const Color(0xFF4DA3FF),
  CueSeverity.warning => const Color(0xFFFFA940),
  CueSeverity.positive => const Color(0xFF52C41A),
};

IconData severityIcon(CueSeverity severity) => switch (severity) {
  CueSeverity.info => Icons.info_outline,
  CueSeverity.warning => Icons.warning_amber_rounded,
  CueSeverity.positive => Icons.thumb_up_alt_outlined,
};

String cameraViewLabel(CameraView view) => switch (view) {
  CameraView.side => 'Side view',
  CameraView.front => 'Front view',
  CameraView.angled => 'Angled',
  CameraView.unknown => 'Unknown',
};

/// Short label describing where the user is in the movement.
String phaseLabel(RepPhase phase) => switch (phase) {
  RepPhase.waiting => 'Get into position',
  RepPhase.rest => 'Ready',
  RepPhase.moving => 'Going',
  RepPhase.peak => 'Hold & return',
  RepPhase.returning => 'Coming back',
  RepPhase.holding => 'Holding',
  RepPhase.holdPaused => 'Fix your form',
};

/// `75000` -> `1:15`.
String formatClock(int ms) {
  final totalSeconds = ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// `1850` -> `1.9 s`.
String formatSeconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

Color qualityColor(double quality) {
  if (quality >= 85) return const Color(0xFF52C41A);
  if (quality >= 65) return const Color(0xFFFFC53D);
  return const Color(0xFFFF7A45);
}

String qualityLabel(double quality) {
  if (quality >= 90) return 'Excellent';
  if (quality >= 75) return 'Good';
  if (quality >= 55) return 'Fair';
  return 'Needs work';
}
