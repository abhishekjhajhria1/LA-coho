import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/exercise_detail_screen.dart';
import 'package:rep_coach/src/screens/privacy_screen.dart';
import 'package:rep_coach/src/services/crew.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/permissions.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/reminders.dart';
import 'package:rep_coach/src/services/voice_coach.dart';
import 'package:rep_coach/src/ui/repup_mark.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(initRustForTests);

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
  }

  testWidgets('first launch walks through permissions and a name', (
    tester,
  ) async {
    phone(tester);
    final permissions = FakePermissions();
    final store = MemoryProfileStore();
    final notifications = FakeNotificationScheduler();
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: store,
      permissions: permissions,
      notifications: notifications,
    );
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();

    expect(find.text('Train with\nquiet precision.'), findsOneWidget);
    expect(find.byType(RepUpMark), findsOneWidget);
    await tester.tap(find.text('Begin'));
    await tester.pumpAndSettle();

    // Camera: asked in context, granted.
    expect(find.text('Your camera,\nyour coach.'), findsOneWidget);
    await tester.tap(find.text('Allow camera'));
    await tester.pumpAndSettle();

    // Bluetooth: skipped for now.
    expect(find.text('Your crew,\nin the room.'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    // Health: skipped.
    expect(find.text('Know when\nto push.'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    // Reminders: allowed, which turns on water and workout reminders.
    expect(find.text('Little nudges,\nright on time.'), findsOneWidget);
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('onboarding-name')), 'Alice');
    await tester.tap(find.text('Enter RepUp'));
    await tester.pumpAndSettle();

    expect(permissions.requested, [
      AppPermission.camera,
      AppPermission.notifications,
    ]);
    expect(services.reminders.settings.water, isTrue);
    expect(services.reminders.settings.workout, isTrue);
    expect(services.reminders.settings.meals, isFalse);
    expect(
      notifications.scheduled.map((r) => r.kind).toSet(),
      containsAll([ReminderKind.water, ReminderKind.workout]),
    );
    expect((await store.load()).onboarded, isTrue);
    expect((await store.load()).name, 'Alice');
    expect(find.byKey(const Key('quick-start')), findsOneWidget);
    expect(find.textContaining('Alice.'), findsOneWidget);
  });

  testWidgets('a refused camera points to Settings instead of starting', (
    tester,
  ) async {
    phone(tester);
    final permissions = FakePermissions(
      initial: {AppPermission.camera: Access.blocked},
    );
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      profileStore: MemoryProfileStore(const UserProfile(onboarded: true)),
      permissions: permissions,
    );
    await services.init();
    await tester.pumpWidget(
      Services(
        services: services,
        child: MaterialApp(
          theme: buildTheme(),
          home: ExerciseDetailScreen(
            info: exerciseInfo(kind: ExerciseKind.squat),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Start workout'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    expect(find.text('Turn it on\nin Settings.'), findsOneWidget);
    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();
    expect(permissions.settingsOpened, 1);
    // Still on the exercise screen: no workout without the camera.
    expect(find.text('Start workout'), findsOneWidget);
  });

  testWidgets('You tab shows permissions and erases everything', (
    tester,
  ) async {
    phone(tester);
    final history = MemoryHistoryStore([
      WorkoutRecord(
        exercise: ExerciseKind.squat,
        timestamp: DateTime.now(),
        reps: 10,
        holdMs: 0,
        averageQuality: 90,
        durationMs: 30000,
        target: 10,
      ),
    ]);
    final services = AppServices(
      history: history,
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: MemoryProfileStore(
        const UserProfile(name: 'Alice', onboarded: true),
      ),
      permissions: FakePermissions(
        initial: {AppPermission.camera: Access.granted},
      ),
    );
    await services.init();
    final friend = Crew(MemoryCrewStore());
    await friend.load();
    await services.crew.importText(friend.cardCode(name: 'Bob'));
    final oldId = services.crew.myId;

    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('You'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('permission-bluetooth')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('permission-camera')),
        matching: find.text('Allowed'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('permission-bluetooth')),
        matching: find.text('Not allowed yet'),
      ),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.byKey(const Key('erase-all')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('erase-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('erase-confirm')));
    await tester.pumpAndSettle();

    expect(await history.load(), isEmpty);
    expect(services.crew.members, isEmpty);
    expect(services.crew.myId, isNot(oldId));
    expect(services.user.profile.name, isEmpty);
    expect(services.user.profile.onboarded, isTrue);
  });

  testWidgets('You explains how RepUp handles data', (tester) async {
    phone(tester);
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: MemoryProfileStore(const UserProfile(onboarded: true)),
    );
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('You'));
    await tester.pumpAndSettle();
    // Scroll to the row below it, so the privacy row clears the tab bar.
    await tester.scrollUntilVisible(
      find.byKey(const Key('erase-all')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacy-row')));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyScreen), findsOneWidget);
    expect(find.text('Yours alone.'), findsOneWidget);
    expect(find.text('Health data'), findsOneWidget);
    expect(find.textContaining('never recorded'), findsOneWidget);
  });

  test('the launch route is used once', () {
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
    );
    // Tests launch at '/'; Health Connect would launch at '/privacy'.
    expect(services.takeLaunchRoute(), '/');
    expect(services.takeLaunchRoute(), '/');
    expect(PrivacyScreen.route, '/privacy');
  });

  test('old profiles with server fields still load', () {
    final p = UserProfile.fromJson({
      'name': 'Sam',
      'serverUrl': 'https://old.example',
      'authToken': 'x',
      'username': 'sam',
    });
    expect(p.name, 'Sam');
    expect(p.onboarded, isFalse);
    expect(p.toJson().containsKey('serverUrl'), isFalse);
  });
}
