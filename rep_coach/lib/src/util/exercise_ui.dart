import 'package:material_ui/material_ui.dart';

import '../rust/api/types.dart';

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
};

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
