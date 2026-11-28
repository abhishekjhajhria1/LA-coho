import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/workout_screen.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/voice_coach.dart';

import 'test_helpers.dart';

AppServices _services({HistoryStore? history}) => AppServices(
  history: history ?? MemoryHistoryStore(),
  createVoice: VoiceCoach.silent,
  cameraAvailable: false,
);

/// Stream events are delivered on one pump and rendered on the next.
Future<void> _deliver(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Widget _wrap(Widget child, AppServices services) => Services(
  services: services,
  child: MaterialApp(theme: buildTheme(), home: child),
);

void main() {
  setUpAll(initRustForTests);

  testWidgets('home lists exercises and opens the guide', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(RepCoachApp(services: _services()));
    await tester.pumpAndSettle();

    expect(find.text('Rep Coach'), findsOneWidget);
    expect(find.text('Squat'), findsOneWidget);
    expect(find.text('Push-up'), findsOneWidget);

    await tester.tap(find.text('Squat'));
    await tester.pumpAndSettle();
    expect(find.text('How to do it'), findsOneWidget);
    expect(find.textContaining('Camera setup'), findsOneWidget);
    // No camera in tests: only the demo button is offered.
    await tester.scrollUntilVisible(find.text('Watch a demo'), 300);
    expect(find.text('Watch a demo'), findsOneWidget);
    expect(find.text('Start workout'), findsNothing);

    expect(find.byKey(const Key('target-value')), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    await tester.tap(find.byTooltip('Increase'));
    await tester.pump();
    expect(find.text('13'), findsOneWidget);
  });

  testWidgets('live workout counts reps and shows the summary', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final history = MemoryHistoryStore();
    final services = _services(history: history);
    final info = exerciseInfo(kind: ExerciseKind.squat);
    final source = ScriptedPoseSource(ExerciseKind.squat);

    await tester.pumpWidget(
      _wrap(
        WorkoutScreen(
          info: info,
          target: 3,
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
    await _deliver(tester);

    final ring = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('rep-ring')),
        matching: find.text('3'),
      ),
    );
    expect(ring.data, '3');
    expect(find.text('Set complete!'), findsOneWidget);

    await tester.tap(find.text('See results'));
    await tester.pumpAndSettle();

    expect(find.text('Squat results'), findsOneWidget);
    expect(find.byKey(const Key('summary-value')), findsOneWidget);
    expect(find.text('Form score per rep'), findsOneWidget);
    expect(find.text('Coach tips for next time'), findsOneWidget);
    // Demo workouts are not stored in history.
    expect(await history.load(), isEmpty);
  });

  testWidgets('shows a hint when nobody is in view', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final source = ScriptedPoseSource(ExerciseKind.pushUp);
    await tester.pumpWidget(
      _wrap(
        WorkoutScreen(
          info: exerciseInfo(kind: ExerciseKind.pushUp),
          target: 10,
          demo: true,
          voiceEnabled: false,
          sourceOverride: source,
        ),
        _services(),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 45; i++) {
      source.emitNobody();
    }
    await _deliver(tester);
    expect(find.text('Looking for you…'), findsOneWidget);
    expect(find.text('Step into view so I can see you'), findsOneWidget);
  });

  testWidgets('history screen lists saved workouts', (tester) async {
    final history = MemoryHistoryStore([
      WorkoutRecord(
        exercise: ExerciseKind.pushUp,
        timestamp: DateTime(2026, 11, 27, 18, 30),
        reps: 15,
        holdMs: 0,
        averageQuality: 88,
        durationMs: 60000,
        target: 15,
      ),
    ]);
    await tester.pumpWidget(RepCoachApp(services: _services(history: history)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('Push-up · 15 reps'), findsOneWidget);
    expect(find.text('88%'), findsOneWidget);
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
    );
    final back = WorkoutRecord.fromJson(r.toJson())!;
    expect(back.exercise, ExerciseKind.plank);
    expect(back.holdMs, 45000);
    expect(back.timestamp, r.timestamp);
    expect(WorkoutRecord.fromJson({'exercise': 'nope'}), isNull);
    expect(WorkoutRecord.fromJson('garbage'), isNull);
  });
}
