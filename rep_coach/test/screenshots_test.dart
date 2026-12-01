// Renders key screens to PNGs with the real fonts, for design review:
//   REPUP_SHOTS=/some/dir flutter test test/screenshots_test.dart
// Skipped unless REPUP_SHOTS is set. REPUP_SHOTS_LANG=hi|es|fr|de renders a
// translation; REPUP_SHOTS_FALLBACK_FONT=/path/to/NotoSansDevanagari.ttf
// stands in for the phone's own fallback font (needed for Hindi);
// REPUP_SHOTS_SCALE=3 renders at 3x (store screenshots).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/l10n/i18n.dart';
import 'package:rep_coach/src/ui/luxe.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/exercise_detail_screen.dart';
import 'package:rep_coach/src/screens/reminders_screen.dart';
import 'package:rep_coach/src/screens/share_card_screen.dart';
import 'package:rep_coach/src/screens/summary_screen.dart';
import 'package:rep_coach/src/screens/workout_screen.dart';
import 'package:rep_coach/src/services/crew.dart';
import 'package:rep_coach/src/services/health_service.dart';
import 'package:rep_coach/src/services/heart_rate.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/permissions.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/reminders.dart';
import 'package:rep_coach/src/services/voice_coach.dart';
import 'package:rep_coach/src/workout/workout_plan.dart';

import 'crew_test.dart' show FakeAir, FakeRadio;
import 'summary_test.dart' show squatResult;
import 'test_helpers.dart';

final _dir = Platform.environment['REPUP_SHOTS'];
final _lang = Platform.environment['REPUP_SHOTS_LANG'] ?? '';
final _fallback = Platform.environment['REPUP_SHOTS_FALLBACK_FONT'];
final _scale =
    double.tryParse(Platform.environment['REPUP_SHOTS_SCALE'] ?? '') ?? 2;

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
      );
    }
    await loader.load();
  }

  await load('Inter', ['assets/fonts/Inter-Variable.ttf']);
  await load('Instrument Serif', [
    'assets/fonts/InstrumentSerif-Regular.ttf',
    'assets/fonts/InstrumentSerif-Italic.ttf',
  ]);
  // Phones have a system font for scripts these fonts lack; tests don't.
  final fallback = _fallback;
  if (fallback != null) await load(Luxe.fallback.first, [fallback]);
  await load('MaterialIcons', [
    '/opt/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
}

final _root = GlobalKey();

Future<void> _shot(WidgetTester tester, String name) async {
  final boundary =
      _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final suffix = _lang.isEmpty ? '' : '-$_lang';
    File('$_dir/$name$suffix.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

WorkoutRecord _rec(ExerciseKind e, int daysAgo, int reps, double q) =>
    WorkoutRecord(
      exercise: e,
      timestamp: DateTime.now().subtract(Duration(days: daysAgo, hours: 2)),
      reps: reps,
      holdMs: 0,
      averageQuality: q,
      durationMs: 90000,
      target: reps,
      calories: reps * 0.5,
    );

Future<AppServices> _services({
  bool onboarded = true,
  ReminderSettings reminders = const ReminderSettings(),
}) async {
  final s = AppServices(
    reminderStore: MemoryReminderStore(reminders),
    history: MemoryHistoryStore([
      _rec(ExerciseKind.squat, 0, 30, 92),
      _rec(ExerciseKind.pushUp, 1, 24, 88),
      _rec(ExerciseKind.lunge, 2, 20, 81),
      _rec(ExerciseKind.squat, 3, 40, 90),
      _rec(ExerciseKind.burpee, 4, 15, 76),
    ]),
    createVoice: VoiceCoach.silent,
    cameraAvailable: true,
    profileStore: MemoryProfileStore(
      UserProfile(
        name: 'Abhishek',
        onboarded: onboarded,
        language: _lang,
        healthConnected: true,
      ),
    ),
    health: FakeHealthService(
      const HealthSnapshot(
        steps: 8421,
        restingHr: 52,
        restingHrBaseline: 56,
        hrvMs: 75,
        hrvBaselineMs: 65,
        sleepHours: 7.8,
        activeEnergyKcal: 412,
      ),
    ),
    permissions: FakePermissions(
      initial: {AppPermission.camera: Access.granted},
    ),
    nearbyRadio: FakeRadio(FakeAir(), 'me'),
    demoHeartRate: SimulatedHeartRateMonitor(tick: const Duration(days: 1)),
  );
  await s.init();
  return s;
}

Widget _app(AppServices s, {Widget? home}) => RepaintBoundary(
  key: _root,
  child: home == null
      ? RepUpApp(services: s)
      : Services(
          services: s,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: home,
          ),
        ),
);

void main() {
  setUpAll(() async {
    await initRustForTests();
    if (_dir != null) await _loadFonts();
  });

  final skip = _dir == null ? 'Set REPUP_SHOTS to render screenshots' : null;

  testWidgets('onboarding', skip: skip != null, (tester) async {
    _phone(tester);
    final s = await _services(onboarded: false);
    await tester.pumpWidget(_app(s));
    await tester.pumpAndSettle();
    await _shot(tester, '01-onboarding');
    await tester.tap(find.text(t('Begin')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('Allow camera')));
    await tester.pumpAndSettle();
    await _shot(tester, '02-onboarding-nearby');
  });

  testWidgets('train', skip: skip != null, (tester) async {
    _phone(tester);
    final s = await _services();
    await tester.pumpWidget(_app(s));
    await tester.pumpAndSettle();
    await _shot(tester, '03-train');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    await _shot(tester, '04-train-scrolled');
  });

  testWidgets('exercise', skip: skip != null, (tester) async {
    _phone(tester);
    final s = await _services();
    await tester.pumpWidget(
      _app(
        s,
        home: ExerciseDetailScreen(
          info: exerciseInfo(kind: ExerciseKind.squat),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, '05-exercise');
  });

  testWidgets('workout', skip: skip != null, (tester) async {
    _phone(tester);
    final s = await _services();
    final source = ScriptedPoseSource(ExerciseKind.squat);
    await tester.pumpWidget(
      _app(
        s,
        home: WorkoutScreen(
          info: exerciseInfo(kind: ExerciseKind.squat),
          plan: const WorkoutPlan(target: 12, countdownSeconds: 0),
          demo: true,
          voiceEnabled: false,
          sourceOverride: source,
        ),
      ),
    );
    await tester.pump();
    source.play(const Duration(milliseconds: 1500 + 4 * 2600 + 1200));
    await tester.pump();
    await tester.pump();
    await _shot(tester, '06-workout');
  });

  testWidgets('crew', skip: skip != null, (tester) async {
    _phone(tester);
    final s = await _services();
    await tester.runAsync(() async {
      for (final (name, reps) in [
        ('Riya', 640),
        ('Kabir', 410),
        ('Meera', 220),
      ]) {
        final f = Crew(MemoryCrewStore());
        await f.load();
        await s.crew.importText(f.cardCode(name: name));
        final c = await f.createChallenge(
          title: '500 squats this week',
          kind: CrewChallengeKind.goal,
          metric: CrewMetric.reps,
          exercise: ExerciseKind.squat,
          goal: 500,
          creatorName: name,
        );
        if (name == 'Riya') {
          await s.crew.importText(f.inviteCode(c));
          await s.crew.importText(
            f.resultCode(c, name: name, value: reps ~/ 2),
          );
        }
      }
    });
    await tester.pumpWidget(_app(s));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('Crew')));
    await tester.pumpAndSettle();
    await _shot(tester, '07-crew');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await _shot(tester, '08-crew-scrolled');
  });

  testWidgets('summary and share card', skip: skip != null, (tester) async {
    _phone(tester);
    final result = (await tester.runAsync(squatResult))!;
    final s = await _services();
    await tester.pumpWidget(
      _app(
        s,
        home: SummaryScreen(result: result, demo: false, voiceEnabled: false),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, '09-summary');
    await tester.pumpWidget(_app(s, home: ShareCardScreen(result: result)));
    await tester.pumpAndSettle();
    await _shot(tester, '10-share-card');
  });

  testWidgets('progress and you', skip: skip != null, (tester) async {
    _phone(tester);
    final s = await _services();
    await tester.pumpWidget(_app(s));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('Progress')));
    await tester.pumpAndSettle();
    await _shot(tester, '11-progress');
    await tester.tap(find.text(t('You')));
    await tester.pumpAndSettle();
    await _shot(tester, '12-you');
  });

  testWidgets('reminders', skip: skip != null, (tester) async {
    _phone(tester);
    final s = await _services(
      reminders: const ReminderSettings(
        water: true,
        meals: true,
        workout: true,
      ),
    );
    await tester.pumpWidget(_app(s, home: const RemindersScreen()));
    await tester.pumpAndSettle();
    await _shot(tester, '13-reminders');
  });
}
