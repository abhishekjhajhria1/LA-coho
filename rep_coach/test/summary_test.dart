import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/programs.dart';
import 'package:rep_coach/src/screens/summary_screen.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/permissions.dart';
import 'package:rep_coach/src/services/reminders.dart';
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
    // A short set: water, no meal needed.
    expect(find.byKey(const Key('recovery-card')), findsOneWidget);
    expect(find.text('A glass of water will do.'), findsOneWidget);
    expect(find.byKey(const Key('refuel-remind')), findsNothing);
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

  testWidgets('after a long workout you can ask to be reminded to eat', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final short = (await tester.runAsync(squatResult))!;
    final result = WorkoutResult(
      info: short.info,
      plan: short.plan,
      summary: short.summary,
      reps: short.reps,
      holdMs: short.holdMs,
      blockResults: short.blockResults,
      durationMs: 32 * 60000,
      startedAt: short.startedAt,
      heartRate: null,
      calories: 260,
      bestPose: short.bestPose,
    );
    final permissions = FakePermissions();
    final scheduler = FakeNotificationScheduler();
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      permissions: permissions,
      notifications: scheduler,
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

    expect(find.text('Refuel within the hour.'), findsOneWidget);
    expect(find.text('300 ml'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('refuel-remind')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('refuel-remind')));
    await tester.pumpAndSettle();
    // Explained first, then the system prompt.
    await tester.tap(find.byKey(const Key('permission-allow')));
    await tester.pumpAndSettle();

    expect(permissions.requested, [AppPermission.notifications]);
    final at = services.reminders.settings.refuelAt;
    expect(at, isNotNull);
    expect(at!.difference(DateTime.now()).inMinutes, inInclusiveRange(43, 45));
    expect(
      scheduler.scheduled.where((r) => r.kind == ReminderKind.refuel),
      hasLength(1),
    );
    expect(find.text('Reminder set'), findsOneWidget);
  });
}
