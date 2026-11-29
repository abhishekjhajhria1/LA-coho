import '../rust/api/types.dart';
import '../l10n/i18n.dart';

enum WorkoutMode {
  /// Hit a rep (or seconds) target, optionally for several sets with rest.
  target,

  /// As many reps as possible before the clock runs out.
  amrap,

  /// Intervals: work hard, short rest, repeat (classic Tabata is 8 × 20/10).
  tabata,
}

/// How a workout is structured.
class WorkoutPlan {
  const WorkoutPlan({
    this.mode = WorkoutMode.target,
    required this.target,
    this.sets = 1,
    this.restSeconds = 60,
    this.timeCapSeconds = 120,
    this.rounds = 8,
    this.workSeconds = 20,
    this.roundRestSeconds = 10,
    this.countdownSeconds = 3,
  });

  final WorkoutMode mode;

  /// Reps per set, or seconds per set for timed exercises.
  final int target;
  final int sets;
  final int restSeconds;
  final int timeCapSeconds;
  final int rounds;
  final int workSeconds;
  final int roundRestSeconds;
  final int countdownSeconds;

  WorkoutPlan copyWith({
    WorkoutMode? mode,
    int? target,
    int? sets,
    int? restSeconds,
    int? timeCapSeconds,
    int? rounds,
    int? workSeconds,
    int? roundRestSeconds,
    int? countdownSeconds,
  }) => WorkoutPlan(
    mode: mode ?? this.mode,
    target: target ?? this.target,
    sets: sets ?? this.sets,
    restSeconds: restSeconds ?? this.restSeconds,
    timeCapSeconds: timeCapSeconds ?? this.timeCapSeconds,
    rounds: rounds ?? this.rounds,
    workSeconds: workSeconds ?? this.workSeconds,
    roundRestSeconds: roundRestSeconds ?? this.roundRestSeconds,
    countdownSeconds: countdownSeconds ?? this.countdownSeconds,
  );

  /// Number of work blocks (sets or rounds).
  int get blocks => switch (mode) {
    WorkoutMode.target => sets,
    WorkoutMode.amrap => 1,
    WorkoutMode.tabata => rounds,
  };

  String describe(ExerciseInfo info) {
    final amount = info.isTimed ? '${target}s' : tf('{0} reps', [target]);
    return switch (mode) {
      WorkoutMode.target =>
        sets > 1
            ? tf('{0} × {1} · {2}s rest', [sets, amount, restSeconds])
            : amount,
      WorkoutMode.amrap => 'AMRAP · ${_clock(timeCapSeconds)}',
      WorkoutMode.tabata => tf('Tabata · {0} × {1}s on / {2}s off', [
        rounds,
        workSeconds,
        roundRestSeconds,
      ]),
    };
  }

  static String _clock(int s) => s >= 60
      ? tf('{0} min', ['${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'])
      : '${s}s';
}

/// Where the workout timeline is.
enum WorkoutPhase { countdown, work, rest, done }
