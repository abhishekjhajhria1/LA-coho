// End-to-end tests of the Dart <-> Rust bridge using the real engine.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/session.dart';
import 'package:rep_coach/src/rust/api/types.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(initRustForTests);

  test('lists all exercises with guidance', () {
    final all = listExercises();
    expect(all.map((e) => e.kind), ExerciseKind.values);
    for (final e in all) {
      expect(e.name, isNotEmpty);
      expect(e.steps, isNotEmpty);
      expect(e.cameraTip, isNotEmpty);
      expect(e.defaultTarget, greaterThan(0));
    }
    expect(exerciseInfo(kind: ExerciseKind.plank).isTimed, isTrue);
  });

  test('landmark layout matches ML Kit (33 x 4 floats)', () {
    expect(landmarkValuesLen(), 33 * 4);
    final f = demoFrame(exercise: ExerciseKind.squat, timestampMs: 0);
    expect(f.landmarks.length, 33 * 4);
    expect(f.imageWidth, greaterThan(0));
  });

  test('counts demo squats through the bridge and coaches mistakes', () {
    final session = RepSession(
      exercise: ExerciseKind.squat,
      config: defaultSessionConfig(),
    );
    final cues = <CueKind>{};
    final reps = <RepEvent>[];
    // Lead-in + 8 reps of 2.6 s each.
    for (var t = 0; t < 1500 + 8 * 2600 + 600; t += 33) {
      final f = demoFrame(exercise: ExerciseKind.squat, timestampMs: t);
      final fb = session.processPose(landmarks: f.landmarks, timestampMs: t);
      cues.addAll(fb.cues.map((c) => c.kind));
      if (fb.repEvent != null) reps.add(fb.repEvent!);
    }
    final summary = session.summary();
    // Every 4th demo rep is a mistake: rep 4 is shallow (not counted) and
    // rep 8 drops the chest (counted, lower score).
    expect(summary.reps, 7);
    expect(summary.partialReps, 1);
    expect(reps.map((r) => r.repNumber), [1, 2, 3, 4, 5, 6, 7]);
    expect(cues, containsAll([CueKind.ready, CueKind.notDeepEnough]));
    expect(summary.issues.map((i) => i.kind), contains(CueKind.notDeepEnough));
    expect(summary.tips, isNotEmpty);
    session.dispose();
  });

  test('handles nobody in frame and malformed input', () {
    final session = RepSession(
      exercise: ExerciseKind.pushUp,
      config: defaultSessionConfig(),
    );
    FrameFeedback? fb;
    for (var t = 0; t < 2000; t += 33) {
      fb = session.processEmptyFrame(timestampMs: t);
    }
    expect(fb!.tracking, TrackingState.noPerson);
    expect(session.summary().reps, 0);
    // Too few values: treated like "no pose" rather than crashing.
    fb = session.processPose(landmarks: Float32List(10), timestampMs: 2100);
    expect(fb.tracking, TrackingState.noPerson);
    session.reset();
    expect(session.summary().reps, 0);
    expect(session.exercise, ExerciseKind.pushUp);
    session.dispose();
  });

  test('plank accumulates hold time', () {
    final session = RepSession(
      exercise: ExerciseKind.plank,
      config: defaultSessionConfig(),
    );
    for (var t = 0; t < 6000; t += 33) {
      final f = demoFrame(exercise: ExerciseKind.plank, timestampMs: t);
      session.processPose(landmarks: f.landmarks, timestampMs: t);
    }
    final s = session.summary();
    expect(s.holdMs, greaterThan(4000));
    expect(s.reps, 0);
    session.dispose();
  });
}
