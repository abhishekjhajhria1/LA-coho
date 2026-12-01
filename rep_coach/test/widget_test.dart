import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/workout_screen.dart';
import 'package:rep_coach/src/services/health_service.dart';
import 'package:rep_coach/src/services/heart_rate.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/permissions.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/voice_coach.dart';
import 'package:rep_coach/src/ui/luxe.dart';
import 'package:rep_coach/src/workout/workout_plan.dart';

import 'test_helpers.dart';

AppServices testServices({
  HistoryStore? history,
  ProfileStore? profile,
  HealthService health = const NoHealthService(),
  HeartRateMonitor? heartRate,
  Permissions? permissions,
  bool cameraAvailable = false,
}) => AppServices(
  history: history ?? MemoryHistoryStore(),
  createVoice: VoiceCoach.silent,
  cameraAvailable: cameraAvailable,
  profileStore:
      profile ?? MemoryProfileStore(const UserProfile(onboarded: true)),
  permissions: permissions,
  health: health,
  heartRate: heartRate,
  demoHeartRate: SimulatedHeartRateMonitor(tick: const Duration(days: 1)),
);

/// Stream events are delivered on one pump and rendered on the next.
Future<void> deliver(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Widget wrap(Widget child, AppServices services) => Services(
  services: services,
  child: MaterialApp(theme: buildTheme(), home: child),
);

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(initRustForTests);

  testWidgets('train tab lists exercises and opens the guide', (tester) async {
    phone(tester);
    final services = testServices();
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('quick-start')), findsOneWidget);
    expect(find.text('PROGRAMS'), findsOneWidget);
    expect(find.text('Full Body Blast'), findsWidgets);
    expect(find.text('Connect Health & wearables'), findsOneWidget);

    // Category filters narrow the list.
    final main = find.byType(Scrollable).first;
    // The movement list, before filtering.
    await tester.scrollUntilVisible(find.text('Squat'), 300, scrollable: main);
    expect(find.text('Squat'), findsOneWidget);
    // The chip row scrolls horizontally; bring Cardio into view first.
    await tester.scrollUntilVisible(
      find.widgetWithText(LuxeChoice, 'Cardio'),
      300,
      scrollable: main,
    );
    await tester.ensureVisible(find.widgetWithText(LuxeChoice, 'Cardio'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(LuxeChoice, 'Cardio'));
    await tester.pumpAndSettle();
    // Squat is gone from the filtered list.
    expect(find.text('Squat'), findsNothing);
    expect(find.text('Jumping jack'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Burpee'), 300, scrollable: main);
    expect(find.text('Burpee'), findsOneWidget);
    expect(find.text('Squat'), findsNothing);
    await tester.scrollUntilVisible(
      find.widgetWithText(LuxeChoice, 'All'),
      -300,
      scrollable: main,
    );
    await tester.ensureVisible(find.widgetWithText(LuxeChoice, 'All'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(LuxeChoice, 'All'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Squat'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Squat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Squat'));
    await tester.pumpAndSettle();
    expect(find.text('YOUR SESSION'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byTooltip('Increase Reps'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('12'), findsOneWidget);
    await tester.tap(find.byTooltip('Increase Reps'));
    await tester.pump();
    expect(find.text('13'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('HOW TO DO IT'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Start workout'), findsNothing);
    expect(find.text('Watch a demo'), findsOneWidget);
    expect(find.textContaining('CAMERA SETUP'), findsOneWidget);

    // Switching to AMRAP shows the time cap choices.
    await tester.scrollUntilVisible(
      find.text('AMRAP'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('AMRAP'));
    await tester.pumpAndSettle();
    expect(find.text('As many reps as possible in:'), findsOneWidget);
  });

  testWidgets('live workout counts reps and shows the summary', (tester) async {
    phone(tester);
    final history = MemoryHistoryStore();
    final services = testServices(history: history);
    final source = ScriptedPoseSource(ExerciseKind.squat);

    await tester.pumpWidget(
      wrap(
        WorkoutScreen(
          info: exerciseInfo(kind: ExerciseKind.squat),
          plan: const WorkoutPlan(target: 3, countdownSeconds: 0),
          demo: true,
          voiceEnabled: false,
          sourceOverride: source,
        ),
        services,
      ),
    );
    await tester.pump();

    // Lead-in plus three clean demo reps.
    source.play(const Duration(milliseconds: 1500 + 3 * 2600 + 600));
    await deliver(tester);

    expect(
      find.descendant(
        of: find.byKey(const Key('rep-ring')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    expect(find.text('Set complete.'), findsOneWidget);

    await tester.tap(find.text('See results'));
    await tester.pumpAndSettle();

    expect(find.text('SQUAT'), findsOneWidget);
    expect(find.byKey(const Key('summary-value')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('FORM, REP BY REP'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Create share card'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    // Demo workouts are not stored in history.
    expect(await history.load(), isEmpty);
  });

  testWidgets('countdown, multiple sets and rest', (tester) async {
    phone(tester);
    final source = ScriptedPoseSource(ExerciseKind.squat);
    await tester.pumpWidget(
      wrap(
        WorkoutScreen(
          info: exerciseInfo(kind: ExerciseKind.squat),
          plan: const WorkoutPlan(
            target: 2,
            sets: 2,
            restSeconds: 3,
            countdownSeconds: 2,
          ),
          demo: true,
          voiceEnabled: false,
          sourceOverride: source,
        ),
        testServices(),
      ),
    );
    await tester.pump();
    source.play(const Duration(milliseconds: 500));
    await deliver(tester);
    expect(find.text('GET READY'), findsOneWidget);

    // Countdown + lead-in + first set of 2 reps.
    source.play(const Duration(milliseconds: 1000 + 2 * 2600 + 400));
    await deliver(tester);
    expect(find.text('REST'), findsOneWidget);
    expect(find.textContaining('Next: set 2 of 2'), findsOneWidget);
  });

  testWidgets('shows a hint when nobody is in view', (tester) async {
    phone(tester);
    final source = ScriptedPoseSource(ExerciseKind.pushUp);
    await tester.pumpWidget(
      wrap(
        WorkoutScreen(
          info: exerciseInfo(kind: ExerciseKind.pushUp),
          plan: const WorkoutPlan(target: 10, countdownSeconds: 0),
          demo: true,
          voiceEnabled: false,
          sourceOverride: source,
        ),
        testServices(),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 45; i++) {
      source.emitNobody();
    }
    await deliver(tester);
    expect(find.text('Looking for you…'), findsOneWidget);
    expect(find.text('Step into view so I can see you'), findsOneWidget);
  });

  testWidgets('progress tab shows level, badges and history', (tester) async {
    phone(tester);
    final history = MemoryHistoryStore([
      WorkoutRecord(
        exercise: ExerciseKind.pushUp,
        timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
        reps: 55,
        holdMs: 0,
        averageQuality: 96,
        durationMs: 120000,
        target: 50,
      ),
    ]);
    final services = testServices(history: history);
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('level')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Push Machine'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Most Push-up reps: 55'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Workout history'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Workout history'));
    await tester.pumpAndSettle();
    expect(find.text('Push-up · 55 reps'), findsOneWidget);
    expect(find.text('96%'), findsOneWidget);
  });

  testWidgets('readiness uses health data', (tester) async {
    phone(tester);
    final services = testServices(
      profile: MemoryProfileStore(
        const UserProfile(healthConnected: true, onboarded: true),
      ),
      health: FakeHealthService(
        const HealthSnapshot(
          steps: 8421,
          restingHr: 52,
          restingHrBaseline: 56,
          hrvMs: 75,
          hrvBaselineMs: 65,
          sleepHours: 8.2,
        ),
      ),
    );
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    expect(find.text('Ready to push'), findsOneWidget);
    expect(find.byKey(const Key('readiness-score')), findsOneWidget);
    expect(find.textContaining('8421', findRichText: true), findsOneWidget);
    expect(find.text('Connect Health & wearables'), findsNothing);
  });

  testWidgets('pair a heart-rate sensor from the profile tab', (tester) async {
    phone(tester);
    final hr = SimulatedHeartRateMonitor(tick: const Duration(days: 1));
    final permissions = FakePermissions();
    final services = testServices(heartRate: hr, permissions: permissions);
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('You'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Pair a sensor'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Pair a sensor'));
    await tester.pumpAndSettle();
    // Bluetooth is explained before the system asks.
    await tester.tap(find.byKey(const Key('permission-allow')));
    await tester.pumpAndSettle();
    expect(permissions.requested, [AppPermission.bluetooth]);
    await tester.tap(find.text('Simulated sensor').last);
    await tester.pumpAndSettle();
    expect(hr.connection, HrConnection.connected);
    expect(find.textContaining('tap to disconnect'), findsOneWidget);
    await hr.disconnect();
  });

  test('workout records survive JSON round trips', () {
    final r = WorkoutRecord(
      exercise: ExerciseKind.plank,
      timestamp: DateTime(2026, 1, 2, 3, 4),
      reps: 0,
      holdMs: 45000,
      averageQuality: 0,
      durationMs: 50000,
      target: 30,
      calories: 12.5,
      averageBpm: 120,
      maxBpm: 150,
    );
    final back = WorkoutRecord.fromJson(r.toJson())!;
    expect(back.exercise, ExerciseKind.plank);
    expect(back.holdMs, 45000);
    expect(back.calories, 12.5);
    expect(back.maxBpm, 150);
    expect(back.timestamp, r.timestamp);
    expect(WorkoutRecord.fromJson({'exercise': 'nope'}), isNull);
    expect(WorkoutRecord.fromJson('garbage'), isNull);
    // Records saved before the new fields existed still load.
    final old = WorkoutRecord.fromJson({
      'exercise': 'squat',
      'timestamp': '2026-01-01T10:00:00.000',
      'reps': 10,
    })!;
    expect(old.calories, 0);
    expect(old.mode, 'target');
  });
}
