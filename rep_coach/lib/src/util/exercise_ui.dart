import 'package:material_ui/material_ui.dart';

import '../rust/api/exercises.dart';
import '../rust/api/types.dart';
import '../ui/luxe.dart';

/// Display name, e.g. "Push-up".
String exerciseName(ExerciseKind kind) => exerciseInfo(kind: kind).name;

/// Visual identity (icon + accent colour) for each exercise.
IconData exerciseIcon(ExerciseKind kind) => switch (kind) {
  ExerciseKind.squat => Icons.accessibility_new_rounded,
  ExerciseKind.pushUp => Icons.sports_gymnastics_rounded,
  ExerciseKind.bicepCurl => Icons.fitness_center_rounded,
  ExerciseKind.shoulderPress => Icons.keyboard_double_arrow_up_rounded,
  ExerciseKind.lunge => Icons.directions_walk_rounded,
  ExerciseKind.jumpingJack => Icons.directions_run_rounded,
  ExerciseKind.sitUp => Icons.airline_seat_recline_normal_rounded,
  ExerciseKind.lateralRaise => Icons.accessibility_rounded,
  ExerciseKind.plank => Icons.timer_outlined,
  ExerciseKind.pullUp => Icons.vertical_align_top_rounded,
  ExerciseKind.tricepDip => Icons.chair_alt_outlined,
  ExerciseKind.gluteBridge => Icons.landscape_outlined,
  ExerciseKind.highKnees => Icons.directions_run_outlined,
  ExerciseKind.burpee => Icons.bolt_outlined,
  ExerciseKind.mountainClimber => Icons.terrain_outlined,
  ExerciseKind.wallSit => Icons.event_seat_outlined,
};

/// One accent across the app keeps it calm; kept per exercise for call sites.
Color exerciseColor(ExerciseKind kind) => Luxe.gold;

String categoryLabel(ExerciseCategory? c) => switch (c) {
  null => 'All',
  ExerciseCategory.legs => 'Legs',
  ExerciseCategory.upperBody => 'Upper body',
  ExerciseCategory.core => 'Core',
  ExerciseCategory.cardio => 'Cardio',
};

/// Heart-rate zone colours, zone 1..5.
const hrZoneColors = [
  Color(0xFF6D6961),
  Color(0xFF8FA3B5),
  Color(0xFF9CB9A0),
  Color(0xFFCFB27C),
  Color(0xFFD98E72),
];

const hrZoneNames = ['Warm up', 'Easy', 'Aerobic', 'Threshold', 'Max'];

Color badgeTierColor(BadgeTier tier) => switch (tier) {
  BadgeTier.bronze => const Color(0xFFB98D6A),
  BadgeTier.silver => const Color(0xFFBFC2C4),
  BadgeTier.gold => Luxe.gold,
  BadgeTier.legendary => const Color(0xFFEBDDBA),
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

/// Muted avatar palette for crew members.
const avatarColors = [
  Color(0xFFCFB27C), Color(0xFF9CB9A0), Color(0xFF8FA3B5), Color(0xFFC9A2A0), //
  Color(0xFFB5ABC9), Color(0xFFD7C8A8), Color(0xFFA8C2C0), Color(0xFFC2B49A),
];

Color severityColor(CueSeverity severity) => switch (severity) {
  CueSeverity.info => Luxe.ivory,
  CueSeverity.warning => Luxe.ember,
  CueSeverity.positive => Luxe.sage,
};

IconData severityIcon(CueSeverity severity) => switch (severity) {
  CueSeverity.info => Icons.info_outline_rounded,
  CueSeverity.warning => Icons.warning_amber_rounded,
  CueSeverity.positive => Icons.check_rounded,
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
  if (quality >= 85) return Luxe.sage;
  if (quality >= 65) return Luxe.gold;
  return Luxe.ember;
}

String qualityLabel(double quality) {
  if (quality >= 90) return 'Excellent';
  if (quality >= 75) return 'Good';
  if (quality >= 55) return 'Fair';
  return 'Needs work';
}
