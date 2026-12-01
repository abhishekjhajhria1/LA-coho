import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/l10n/i18n.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/reminders_screen.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/permissions.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/reminders.dart';
import 'package:rep_coach/src/services/voice_coach.dart';

import 'test_helpers.dart';

/// Wednesday 2 December 2026.
DateTime wed(int hour, [int minute = 0]) => DateTime(2026, 12, 2, hour, minute);

WorkoutRecord workout({
  required DateTime start,
  Duration length = const Duration(minutes: 20),
  double calories = 90,
}) => WorkoutRecord(
  exercise: ExerciseKind.squat,
  timestamp: start,
  reps: 40,
  holdMs: 0,
  averageQuality: 85,
  durationMs: length.inMilliseconds,
  target: 20,
  calories: calories,
);

String hm(DateTime d) => formatDayMinute(d.hour * 60 + d.minute);

void main() {
  tearDown(() => setAppLanguage(AppLanguage.en));

  group('planner', () {
    test('plans nothing until something is switched on', () {
      expect(
        planReminders(const ReminderSettings(), ReminderContext(now: wed(7))),
        isEmpty,
      );
    });

    test('water every two hours in waking hours, for a week', () {
      final plan = planReminders(
        const ReminderSettings(water: true),
        ReminderContext(now: wed(7)),
      );
      expect(plan, hasLength(7 * 7));
      expect(plan.every((r) => r.kind == ReminderKind.water), isTrue);
      expect(plan.take(7).map((r) => hm(r.at)), [
        '08:00',
        '10:00',
        '12:00',
        '14:00',
        '16:00',
        '18:00',
        '20:00',
      ]);
      expect(plan.first.id, 1000);
      expect(plan.map((r) => r.id).toSet(), hasLength(plan.length));
    });

    test('only future times, sorted, and never more than 60', () {
      final plan = planReminders(
        const ReminderSettings(water: true, waterEvery: 60, meals: true),
        ReminderContext(now: wed(12, 30)),
      );
      expect(plan, hasLength(maxPendingReminders));
      expect(plan.first.at.isAfter(wed(12, 30)), isTrue);
      for (var i = 1; i < plan.length; i++) {
        expect(plan[i].at.isBefore(plan[i - 1].at), isFalse);
      }
      expect(plan.last.id, 1000 + maxPendingReminders - 1);
    });

    test('after a workout: rehydrate, drink more today, refuel', () {
      final plan = planReminders(
        const ReminderSettings(water: true, waterEvery: 15, dayStart: 6 * 60),
        ReminderContext(
          now: wed(6, 31),
          lastWorkout: workout(start: wed(6, 10)),
        ),
      );
      final first = plan.take(3).toList();
      expect(first.map((r) => (hm(r.at), r.kind)), [
        ('06:50', ReminderKind.water),
        ('07:00', ReminderKind.water),
        ('07:15', ReminderKind.refuel),
      ]);
      expect(first[0].title, 'Rehydrate');
      // The 06:45 slot is covered by the post-workout reminder.
      expect(plan.where((r) => hm(r.at) == '06:45' && r.at.day == 2), isEmpty);
      expect(
        first[1].body,
        'You trained today, so drink a little more than usual.',
      );
      // Tomorrow is a normal day.
      final tomorrow = plan.firstWhere(
        (r) => r.at.day == 3 && r.kind == ReminderKind.water,
      );
      expect(tomorrow.body, isNot(contains('trained today')));
    });

    test('a short, easy workout does not ask you to refuel', () {
      final plan = planReminders(
        const ReminderSettings(water: true),
        ReminderContext(
          now: wed(7, 10),
          lastWorkout: workout(
            start: wed(7),
            length: const Duration(minutes: 8),
            calories: 40,
          ),
        ),
      );
      expect(plan.where((r) => r.kind == ReminderKind.refuel), isEmpty);
    });

    test('meals after a workout are about protein', () {
      final plan = planReminders(
        const ReminderSettings(meals: true),
        ReminderContext(
          now: wed(12, 5),
          lastWorkout: workout(start: wed(11, 40)),
        ),
      );
      final lunch = plan.firstWhere((r) => r.title == 'Lunch time');
      expect(hm(lunch.at), '13:00');
      expect(lunch.body, contains('protein-rich'));
      final dinner = plan.firstWhere((r) => r.title == 'Dinner time');
      expect(dinner.at.day, 2);
      expect(dinner.body, 'Take a proper break and eat a balanced meal.');
    });

    test('no move break right after a workout, none at the weekend', () {
      final plan = planReminders(
        const ReminderSettings(move: true),
        ReminderContext(
          now: wed(14, 5),
          lastWorkout: workout(start: wed(13, 40)),
        ),
      );
      final today = plan.where((r) => r.at.day == 2).map((r) => hm(r.at));
      // 14:30 falls in the hour after the workout.
      expect(today, ['16:00', '17:30']);
      final thursday = plan.where((r) => r.at.day == 3).map((r) => hm(r.at));
      expect(thursday, ['11:30', '13:00', '14:30', '16:00', '17:30']);
      expect(plan.where((r) => r.at.weekday >= DateTime.saturday), isEmpty);

      final everyDay = planReminders(
        const ReminderSettings(move: true, moveWeekdaysOnly: false),
        ReminderContext(now: wed(14, 5)),
      );
      expect(
        everyDay.where((r) => r.at.weekday == DateTime.saturday),
        isNotEmpty,
      );
    });

    test('no workout nudge once you have trained today', () {
      const s = ReminderSettings(workout: true);
      final rested = planReminders(s, ReminderContext(now: wed(9)));
      expect(rested.first.at, wed(18));

      final trained = planReminders(
        s,
        ReminderContext(
          now: wed(9),
          lastWorkout: workout(start: wed(7)),
        ),
      );
      expect(trained.first.at, DateTime(2026, 12, 3, 18));
    });

    test('workout nudges follow readiness and the streak', () {
      const s = ReminderSettings(workout: true);
      final recovering = planReminders(
        s,
        ReminderContext(
          now: wed(9),
          streakDays: 4,
          readiness: ReadinessLevel.recover,
        ),
      );
      expect(recovering[0].body, contains('light session'));
      expect(
        recovering[1].body,
        'Keep your 5-day streak alive with a quick session.',
      );

      final fresh = planReminders(
        s,
        ReminderContext(now: wed(9), readiness: ReadinessLevel.push),
      );
      expect(fresh[0].body, contains('push for a record'));
      expect(fresh[1].body, contains('better than none'));
    });

    test('a refuel reminder you asked for', () {
      final plan = planReminders(
        ReminderSettings(refuelAt: wed(19, 45)),
        ReminderContext(now: wed(19)),
      );
      expect(plan, hasLength(1));
      expect(plan.single.kind, ReminderKind.refuel);
      expect(plan.single.at, wed(19, 45));
    });

    test('speaks the chosen language', () {
      setAppLanguage(AppLanguage.es);
      final plan = planReminders(
        const ReminderSettings(water: true, meals: true),
        ReminderContext(now: wed(7)),
      );
      expect(plan.first.title, 'Pausa para beber');
      expect(plan.map((r) => r.title), contains('Hora del desayuno'));
    });
  });

  test('settings survive a JSON round trip', () {
    final s = ReminderSettings(
      water: true,
      waterEvery: 90,
      dayStart: 7 * 60,
      meals: true,
      lunch: 12 * 60 + 15,
      move: true,
      moveWeekdaysOnly: false,
      workout: true,
      workoutAt: 6 * 60 + 30,
      refuelAt: wed(20),
    );
    final back = ReminderSettings.fromJson(s.toJson());
    expect(back.toJson(), s.toJson());
    // Bad values fall back to sane ones instead of crashing.
    final junk = ReminderSettings.fromJson({
      'water': 'yes',
      'waterEvery': -5,
      'lunch': 99999,
    });
    expect(junk.water, isFalse);
    expect(junk.waterEvery, inInclusiveRange(30, 240));
    expect(junk.lunch, inInclusiveRange(0, 1439));
  });

  test(
    'settings changes are saved and scheduled; old refuels expire',
    () async {
      final store = MemoryReminderStore();
      final scheduler = FakeNotificationScheduler();
      final reminders = Reminders(store, scheduler);
      await reminders.load();

      await reminders.update(
        reminders.settings.copyWith(workout: true),
        ReminderContext(now: wed(9)),
      );
      expect((await store.load()).workout, isTrue);
      expect(scheduler.scheduled.first.kind, ReminderKind.workout);

      await reminders.remindToRefuel(wed(9, 45), ReminderContext(now: wed(9)));
      expect(scheduler.scheduled.first.kind, ReminderKind.refuel);

      // Later that day the one-off reminder is gone.
      await reminders.replan(ReminderContext(now: wed(10)));
      expect(reminders.settings.refuelAt, isNull);
      expect((await store.load()).refuelAt, isNull);
      expect(
        scheduler.scheduled.any((r) => r.kind == ReminderKind.refuel),
        isFalse,
      );

      // Everything off: nothing pending.
      await reminders.update(
        const ReminderSettings(),
        ReminderContext(now: wed(10)),
      );
      expect(scheduler.scheduled, isEmpty);
    },
  );

  group('screen', () {
    setUpAll(initRustForTests);

    Future<(AppServices, FakePermissions, FakeNotificationScheduler)> open(
      WidgetTester tester, {
      bool grant = true,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final permissions = FakePermissions(grantOnRequest: grant);
      final scheduler = FakeNotificationScheduler();
      final services = AppServices(
        history: MemoryHistoryStore(),
        createVoice: VoiceCoach.silent,
        cameraAvailable: false,
        profileStore: MemoryProfileStore(const UserProfile(onboarded: true)),
        permissions: permissions,
        notifications: scheduler,
      );
      await services.init();
      await tester.pumpWidget(
        Services(
          services: services,
          child: MaterialApp(
            theme: buildTheme(),
            home: const RemindersScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (services, permissions, scheduler);
    }

    testWidgets('turning a reminder on asks for notifications first', (
      tester,
    ) async {
      final (services, permissions, scheduler) = await open(tester);
      await tester.tap(find.byKey(const Key('reminder-water')));
      await tester.pumpAndSettle();
      // Why, before the system prompt.
      expect(find.text('Little nudges,\nright on time.'), findsOneWidget);
      expect(permissions.requested, isEmpty);
      await tester.tap(find.byKey(const Key('permission-allow')));
      await tester.pumpAndSettle();
      expect(permissions.requested, [AppPermission.notifications]);
      expect(services.reminders.settings.water, isTrue);
      expect(scheduler.scheduled, isNotEmpty);
      // The preview shows what's coming.
      expect(find.text('COMING UP'), findsOneWidget);
      expect(find.text('Water break'), findsWidgets);
      // Interval choices appear once water is on.
      await tester.tap(find.text('Every 90 min'));
      await tester.pumpAndSettle();
      expect(services.reminders.settings.waterEvery, 90);
    });

    testWidgets('a refused permission leaves reminders off', (tester) async {
      final (services, permissions, scheduler) = await open(
        tester,
        grant: false,
      );
      await tester.tap(find.byKey(const Key('reminder-meals')));
      await tester.pumpAndSettle();
      // The explainer offers the system prompt; it is refused.
      await tester.tap(find.byKey(const Key('permission-allow')));
      await tester.pumpAndSettle();
      expect(permissions.requested, [AppPermission.notifications]);
      expect(services.reminders.settings.meals, isFalse);
      expect(scheduler.scheduled, isEmpty);
    });
  });
}
