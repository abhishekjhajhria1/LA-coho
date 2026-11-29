import 'package:material_ui/material_ui.dart';

import '../rust/api/exercises.dart';
import '../rust/api/types.dart';
import '../ui/luxe.dart';
import '../l10n/i18n.dart';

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
  null => t('All'),
  ExerciseCategory.legs => t('Legs'),
  ExerciseCategory.upperBody => t('Upper body'),
  ExerciseCategory.core => t('Core'),
  ExerciseCategory.cardio => t('Cardio'),
};

/// Heart-rate zone colours, zone 1..5.
const hrZoneColors = [
  Color(0xFF6D6961),
  Color(0xFF8FA3B5),
  Color(0xFF9CB9A0),
  Color(0xFFCFB27C),
  Color(0xFFD98E72),
];

List<String> get hrZoneNames => [
  t('Warm up'),
  t('Easy'),
  t('Aerobic'),
  t('Threshold'),
  t('Max'),
];

Color badgeTierColor(BadgeTier tier) => switch (tier) {
  BadgeTier.bronze => const Color(0xFFB98D6A),
  BadgeTier.silver => const Color(0xFFBFC2C4),
  BadgeTier.gold => Luxe.gold,
  BadgeTier.legendary => const Color(0xFFEBDDBA),
};

/// "3 min ago", "2 h ago", "Mon".
String timeAgo(DateTime when, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(when);
  if (d.inMinutes < 1) return t('just now');
  if (d.inMinutes < 60) return tf('{0} min ago', [d.inMinutes]);
  if (d.inHours < 24) return tf('{0} h ago', [d.inHours]);
  if (d.inDays < 7) return tf('{0} d ago', [d.inDays]);
  return '${when.day}/${when.month}/${when.year}';
}

/// "3 h", "2 days" until [end].
String timeLeft(DateTime end, {DateTime? now}) {
  final d = end.difference(now ?? DateTime.now());
  if (d.isNegative) return t('0 min');
  if (d.inMinutes < 60) return tf('{0} min', [d.inMinutes]);
  if (d.inHours < 48) return tf('{0} h', [d.inHours]);
  return tp(d.inDays, '{0} day', '{0} days');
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
  CameraView.side => t('Side view'),
  CameraView.front => t('Front view'),
  CameraView.angled => t('Angled'),
  CameraView.unknown => t('Unknown'),
};

/// Short label describing where the user is in the movement.
String phaseLabel(RepPhase phase) => switch (phase) {
  RepPhase.waiting => t('Get into position'),
  RepPhase.rest => t('Ready'),
  RepPhase.moving => t('Going'),
  RepPhase.peak => t('Hold & return'),
  RepPhase.returning => t('Coming back'),
  RepPhase.holding => t('Holding'),
  RepPhase.holdPaused => t('Fix your form'),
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
  if (quality >= 90) return t('Excellent');
  if (quality >= 75) return t('Good');
  if (quality >= 55) return t('Fair');
  return t('Needs work');
}
