import '../app.dart';
import '../rust/api/types.dart';
import '../workout/workout_controller.dart';
import 'history_store.dart';

WorkoutRecord recordFor(WorkoutResult r) => WorkoutRecord(
  exercise: r.info.kind,
  timestamp: r.startedAt,
  reps: r.reps,
  holdMs: r.holdMs,
  averageQuality: r.summary.averageQuality,
  durationMs: r.durationMs,
  target: r.plan.target,
  calories: r.calories,
  averageBpm: r.heartRate?.averageBpm,
  maxBpm: r.heartRate?.maxBpm,
  mode: r.plan.mode.name,
);

/// Saves a finished workout to history (and Apple Health / Health Connect
/// when enabled) and returns what it unlocked. Demo workouts are not saved
/// and earn nothing.
Future<WorkoutRewards?> saveWorkout(
  AppServices services,
  WorkoutResult result, {
  required bool demo,
}) async {
  if (demo || (result.reps == 0 && result.holdMs == 0)) return null;
  final record = recordFor(result);
  final before = await services.history.load();
  final rewards = await services.progress.rewardsFor(record, before: before);
  await services.history.add(record);
  final profile = services.social.profile;
  if (profile.healthConnected && profile.saveToHealth) {
    await services.health.saveWorkout(
      exercise: result.info.kind,
      title: 'Rep Coach · ${result.info.name}',
      start: result.startedAt,
      end: result.startedAt.add(Duration(milliseconds: result.durationMs)),
      calories: result.calories.round(),
    );
  }
  return rewards;
}
