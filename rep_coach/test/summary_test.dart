import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/programs.dart';
import 'package:rep_coach/src/screens/summary_screen.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/voice_coach.dart';
import 'package:rep_coach/src/widgets/share_card.dart';
import 'package:rep_coach/src/workout/workout_controller.dart';
import 'package:rep_coach/src/workout/workout_plan.dart';

import 'test_helpers.dart';

Future<WorkoutResult> squatResult() async {
  final source = ScriptedPoseSource(ExerciseKind.squat);
  final c = WorkoutController(
    info: exerciseInfo(kind: ExerciseKind.squat),
    plan: const WorkoutPlan(target: 3, countdownSeconds: 0),
    source: source,
    voice: VoiceCoach.silent(),
  );
  await c.start();
  source.play(const Duration(milliseconds: 1500 + 3 * 2600 + 600));
  await Future<void>.delayed(Duration.zero);
  final r = c.finish();
  c.dispose();
  return r;
}

void main() {
  setUpAll(initRustForTests);

  testWidgets('real workouts are saved and earn rewards; share card renders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final result = (await tester.runAsync(squatResult))!;
    expect(result.reps, 3);
    expect(result.bestPose, isNotNull);

    final history = MemoryHistoryStore();
    final services = AppServices(
      history: history,
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
    );
    await services.init();
    await tester.pumpWidget(
      Services(
        services: services,
        child: MaterialApp(
          theme: buildTheme(),
          home: SummaryScreen(result: result, demo: false, voiceEnabled: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('rewards-card')), findsOneWidget);
    expect(find.textContaining('XP'), findsWidgets);
    expect(find.text('First Rep'), findsOneWidget);
    final saved = await history.load();
    expect(saved.single.reps, 3);
    expect(saved.single.calories, greaterThan(0));

    await tester.scrollUntilVisible(
      find.text('Create share card'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Create share card'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create share card'));
    await tester.pumpAndSettle();
    expect(find.byType(ShareCard), findsOneWidget);
    expect(find.text('RepUp'), findsOneWidget);
    expect(find.text('REPS'), findsOneWidget);
    expect(find.text('FIRST REP'), findsOneWidget);

    // Other formats and styles render too.
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ivory'));
    await tester.pumpAndSettle();
    expect(find.byType(ShareCard), findsOneWidget);
  });

  testWidgets('program overview lists its steps', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
    );
    final program = presetPrograms.firstWhere((p) => p.name == 'HIIT Inferno');
    await tester.pumpWidget(
      Services(
        services: services,
        child: MaterialApp(
          theme: buildTheme(),
          home: ProgramScreen(program: program),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1. High knees'), findsOneWidget);
    expect(find.textContaining('Tabata'), findsWidgets);
    expect(find.textContaining('AMRAP'), findsWidgets);
    expect(find.text('Watch a demo'), findsOneWidget);
    expect(program.estimatedMinutes, greaterThan(3));
  });
}
