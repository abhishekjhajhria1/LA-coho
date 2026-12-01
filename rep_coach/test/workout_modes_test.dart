// Workout timeline (countdown, sets, AMRAP, Tabata) driven by the real Rust
// engine through scripted synthetic frames.
import 'package:flutter_test/flutter_test.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/services/heart_rate.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/voice_coach.dart';
import 'package:rep_coach/src/workout/workout_controller.dart';
import 'package:rep_coach/src/workout/workout_plan.dart';

import 'test_helpers.dart';

Future<(WorkoutController, ScriptedPoseSource)> start(
  ExerciseKind kind,
  WorkoutPlan plan, {
  HeartRateMonitor? hr,
}) async {
  final source = ScriptedPoseSource(kind);
  final c = WorkoutController(
    info: exerciseInfo(kind: kind),
    plan: plan,
    source: source,
    voice: VoiceCoach.silent(),
    heartRate: hr,
    profile: const UserProfile(age: 30, weightKg: 70),
  );
  await c.start();
  return (c, source);
}

/// Lets the broadcast stream deliver the frames.
Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  setUpAll(initRustForTests);

  test('reps during the countdown do not count', () async {
    // The first demo rep finishes ~3.7 s in, inside a 5 s countdown.
    final (c, src) = await start(
      ExerciseKind.squat,
      const WorkoutPlan(target: 10, countdownSeconds: 5),
    );
    src.play(const Duration(milliseconds: 1500));
    await flush();
    expect(c.phase, WorkoutPhase.countdown);
    expect(c.secondsLeft, inInclusiveRange(3, 4));
    src.play(const Duration(milliseconds: 2600 * 4));
    await flush();
    expect(c.phase, WorkoutPhase.work);
    // The demo's 4th rep is a deliberately shallow one, so 3 count in
    // total; the first happened during the countdown.
    expect(c.totalReps, 3);
    expect(c.blockValue, 2);
    c.dispose();
  });

  test('sets with rest record each set and finish', () async {
    final (c, src) = await start(
      ExerciseKind.squat,
      const WorkoutPlan(
        target: 2,
        sets: 2,
        restSeconds: 2,
        countdownSeconds: 0,
      ),
    );
    src.play(const Duration(milliseconds: 1500 + 2600 * 2 + 300));
    await flush();
    expect(c.phase, WorkoutPhase.rest);
    expect(c.blockResults, [2]);
    src.play(const Duration(milliseconds: 2000 + 2600 * 2 + 300));
    await flush();
    expect(c.phase, WorkoutPhase.done);
    expect(c.targetReached, isTrue);
    expect(c.blockResults, [2, 2]);
    final r = c.finish();
    expect(r.reps, 4);
    expect(r.blockResults, [2, 2]);
    c.dispose();
  });

  test('AMRAP stops by itself when time is up', () async {
    final (c, src) = await start(
      ExerciseKind.squat,
      const WorkoutPlan(
        mode: WorkoutMode.amrap,
        target: 0,
        timeCapSeconds: 8,
        countdownSeconds: 0,
      ),
    );
    src.play(const Duration(seconds: 7));
    await flush();
    expect(c.autoFinished, isFalse);
    expect(c.secondsLeft, lessThanOrEqualTo(2));
    src.play(const Duration(seconds: 2));
    await flush();
    expect(c.autoFinished, isTrue);
    final r = c.finish();
    expect(r.blockResults.length, 1);
    // 8 s minus the 1.5 s lead-in fits two full 2.6 s squats.
    expect(r.reps, 2);
    c.dispose();
  });

  test('Tabata alternates work and rest and counts reps per round', () async {
    final (c, src) = await start(
      ExerciseKind.jumpingJack,
      const WorkoutPlan(
        mode: WorkoutMode.tabata,
        target: 0,
        rounds: 3,
        workSeconds: 5,
        roundRestSeconds: 2,
        countdownSeconds: 0,
      ),
    );
    src.play(const Duration(milliseconds: 5100));
    await flush();
    expect(c.phase, WorkoutPhase.rest);
    src.play(const Duration(milliseconds: 2000));
    await flush();
    expect(c.phase, WorkoutPhase.work);
    expect(c.block, 1);
    src.play(const Duration(milliseconds: 2 * 7000));
    await flush();
    expect(c.autoFinished, isTrue);
    final r = c.finish();
    expect(r.blockResults.length, 3);
    // Jumping jacks take 1.1 s each: several per 5 s round.
    expect(
      r.blockResults.skip(1).every((v) => v >= 3),
      isTrue,
      reason: '${r.blockResults}',
    );
    expect(r.reps, r.blockResults.reduce((a, b) => a + b));
    c.dispose();
  });

  test('timed holds count seconds per set', () async {
    final (c, src) = await start(
      ExerciseKind.plank,
      const WorkoutPlan(target: 5, countdownSeconds: 0),
    );
    src.play(const Duration(seconds: 7));
    await flush();
    expect(c.targetReached, isTrue);
    final r = c.finish();
    expect(r.holdMs, greaterThanOrEqualTo(5000));
    expect(r.reps, 0);
    expect(r.bestPose, isNotNull);
    c.dispose();
  });

  test('heart rate, calories and best pose in the result', () async {
    final hr = SimulatedHeartRateMonitor(tick: const Duration(days: 1));
    await hr.connect(hr.devices.first);
    final (c, src) = await start(
      ExerciseKind.squat,
      const WorkoutPlan(target: 50, countdownSeconds: 0),
      hr: hr,
    );
    for (var i = 0; i < 20; i++) {
      src.play(const Duration(milliseconds: 1000));
      await flush();
      hr.step();
    }
    final r = c.finish();
    expect(r.heartRate, isNotNull);
    expect(r.heartRate!.samples, greaterThan(10));
    expect(r.heartRate!.averageBpm, greaterThan(60));
    expect(r.calories, greaterThan(0));
    expect(r.bestPose, isNotNull);
    expect(r.bestPose!.landmarks, isNotNull);
    expect(r.durationMs, greaterThan(18000));
    c.dispose();
    await hr.disconnect();
  });
}
