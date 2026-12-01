import '../rust/api/progress.dart' as engine;
import '../rust/api/types.dart';
import 'history_store.dart';

/// Days since 1970-01-01 in local time (what the Rust progress engine uses).
int localDay(DateTime t) {
  final local = t.toLocal();
  return DateTime.utc(
    local.year,
    local.month,
    local.day,
  ).difference(DateTime.utc(1970)).inDays;
}

WorkoutStat toStat(WorkoutRecord r) => WorkoutStat(
  exercise: r.exercise,
  localDay: localDay(r.timestamp),
  localHour: r.timestamp.toLocal().hour,
  reps: r.reps,
  holdMs: r.holdMs,
  averageQuality: r.averageQuality,
  durationMs: r.durationMs,
  calories: r.calories,
  target: r.target,
);

/// Thin Dart façade over the Rust progress engine.
class ProgressService {
  const ProgressService(this.history);
  final HistoryStore history;

  Future<ProgressReport> report({DateTime? now}) async {
    final records = await history.load();
    return engine.progressReport(
      history: records.map(toStat).toList(),
      today: localDay(now ?? DateTime.now()),
    );
  }

  /// Rewards for [record] given everything saved before it.
  Future<WorkoutRewards> rewardsFor(
    WorkoutRecord record, {
    List<WorkoutRecord>? before,
  }) async {
    final prior = before ?? await history.load();
    return engine.workoutRewards(
      history: prior.map(toStat).toList(),
      workout: toStat(record),
      today: localDay(record.timestamp),
    );
  }

  Future<TargetSuggestion> suggestion(ExerciseKind exercise) async {
    final records = await history.load();
    return engine.suggestTarget(
      history: records.map(toStat).toList(),
      exercise: exercise,
    );
  }

  /// Training load (Edwards TRIMP approximated from workouts) for readiness:
  /// returns (last 7 days, average week over the last 28 days).
  static (double, double) trainingLoad(
    List<WorkoutRecord> records,
    DateTime now,
  ) {
    double load(WorkoutRecord r) {
      final minutes = r.durationMs / 60000;
      // Without heart-rate data assume a moderate zone-3 effort.
      final zone = r.averageBpm == null
          ? 3.0
          : (r.averageBpm! / 40).clamp(1.0, 5.0);
      return minutes * zone;
    }

    final today = localDay(now);
    var week = 0.0;
    var month = 0.0;
    for (final r in records) {
      final age = today - localDay(r.timestamp);
      if (age < 0) continue;
      if (age < 7) week += load(r);
      if (age < 28) month += load(r);
    }
    return (week, month / 4);
  }
}
