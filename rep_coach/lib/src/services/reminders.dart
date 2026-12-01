import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/i18n.dart';
import '../rust/api/types.dart';
import 'history_store.dart';

/// Minutes after midnight.
typedef DayMinute = int;

String formatDayMinute(DayMinute m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

/// What the user wants to be reminded about, and when.
class ReminderSettings {
  const ReminderSettings({
    this.water = false,
    this.waterEvery = 120,
    this.dayStart = 8 * 60,
    this.dayEnd = 21 * 60,
    this.meals = false,
    this.breakfast = 8 * 60 + 30,
    this.lunch = 13 * 60,
    this.dinner = 19 * 60 + 30,
    this.move = false,
    this.moveEvery = 90,
    this.workStart = 10 * 60,
    this.workEnd = 18 * 60,
    this.moveWeekdaysOnly = true,
    this.workout = false,
    this.workoutAt = 18 * 60,
    this.refuelAt,
  });

  final bool water;
  final int waterEvery;
  final DayMinute dayStart;
  final DayMinute dayEnd;
  final bool meals;
  final DayMinute breakfast;
  final DayMinute lunch;
  final DayMinute dinner;
  final bool move;
  final int moveEvery;
  final DayMinute workStart;
  final DayMinute workEnd;
  final bool moveWeekdaysOnly;
  final bool workout;
  final DayMinute workoutAt;

  /// A one-off "time to refuel" reminder the user asked for.
  final DateTime? refuelAt;

  bool get any => water || meals || move || workout || refuelAt != null;

  ReminderSettings copyWith({
    bool? water,
    int? waterEvery,
    DayMinute? dayStart,
    DayMinute? dayEnd,
    bool? meals,
    DayMinute? breakfast,
    DayMinute? lunch,
    DayMinute? dinner,
    bool? move,
    int? moveEvery,
    DayMinute? workStart,
    DayMinute? workEnd,
    bool? moveWeekdaysOnly,
    bool? workout,
    DayMinute? workoutAt,
    DateTime? Function()? refuelAt,
  }) => ReminderSettings(
    water: water ?? this.water,
    waterEvery: waterEvery ?? this.waterEvery,
    dayStart: dayStart ?? this.dayStart,
    dayEnd: dayEnd ?? this.dayEnd,
    meals: meals ?? this.meals,
    breakfast: breakfast ?? this.breakfast,
    lunch: lunch ?? this.lunch,
    dinner: dinner ?? this.dinner,
    move: move ?? this.move,
    moveEvery: moveEvery ?? this.moveEvery,
    workStart: workStart ?? this.workStart,
    workEnd: workEnd ?? this.workEnd,
    moveWeekdaysOnly: moveWeekdaysOnly ?? this.moveWeekdaysOnly,
    workout: workout ?? this.workout,
    workoutAt: workoutAt ?? this.workoutAt,
    refuelAt: refuelAt != null ? refuelAt() : this.refuelAt,
  );

  Map<String, Object?> toJson() => {
    'water': water,
    'waterEvery': waterEvery,
    'dayStart': dayStart,
    'dayEnd': dayEnd,
    'meals': meals,
    'breakfast': breakfast,
    'lunch': lunch,
    'dinner': dinner,
    'move': move,
    'moveEvery': moveEvery,
    'workStart': workStart,
    'workEnd': workEnd,
    'moveWeekdaysOnly': moveWeekdaysOnly,
    'workout': workout,
    'workoutAt': workoutAt,
    'refuelAt': refuelAt?.millisecondsSinceEpoch,
  };

  static ReminderSettings fromJson(Object? json) {
    if (json is! Map) return const ReminderSettings();
    const d = ReminderSettings();
    bool b(String k, bool v) => json[k] is bool ? json[k] as bool : v;
    int i(String k, int v, int lo, int hi) =>
        json[k] is num ? (json[k] as num).toInt().clamp(lo, hi) : v;
    return ReminderSettings(
      water: b('water', d.water),
      waterEvery: i('waterEvery', d.waterEvery, 30, 240),
      dayStart: i('dayStart', d.dayStart, 0, 1439),
      dayEnd: i('dayEnd', d.dayEnd, 0, 1439),
      meals: b('meals', d.meals),
      breakfast: i('breakfast', d.breakfast, 0, 1439),
      lunch: i('lunch', d.lunch, 0, 1439),
      dinner: i('dinner', d.dinner, 0, 1439),
      move: b('move', d.move),
      moveEvery: i('moveEvery', d.moveEvery, 30, 240),
      workStart: i('workStart', d.workStart, 0, 1439),
      workEnd: i('workEnd', d.workEnd, 0, 1439),
      moveWeekdaysOnly: b('moveWeekdaysOnly', d.moveWeekdaysOnly),
      workout: b('workout', d.workout),
      workoutAt: i('workoutAt', d.workoutAt, 0, 1439),
      refuelAt: json['refuelAt'] is num
          ? DateTime.fromMillisecondsSinceEpoch(
              (json['refuelAt'] as num).toInt(),
            )
          : null,
    );
  }
}

enum ReminderKind { water, meal, move, workout, refuel }

class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.at,
    required this.kind,
    required this.title,
    required this.body,
  });
  final int id;
  final DateTime at;
  final ReminderKind kind;
  final String title;
  final String body;

  @override
  String toString() => '$kind @ $at: $title';
}

/// What the planner knows about the user's day.
class ReminderContext {
  const ReminderContext({
    required this.now,
    this.lastWorkout,
    this.streakDays = 0,
    this.readiness = ReadinessLevel.unknown,
  });
  final DateTime now;
  final WorkoutRecord? lastWorkout;
  final int streakDays;
  final ReadinessLevel readiness;

  DateTime? get lastWorkoutEnd => lastWorkout?.timestamp.add(
    Duration(milliseconds: lastWorkout!.durationMs),
  );

  bool get workedOutToday {
    final w = lastWorkout?.timestamp;
    return w != null &&
        w.year == now.year &&
        w.month == now.month &&
        w.day == now.day;
  }
}

/// iOS allows 64 pending notifications per app; stay below it.
const maxPendingReminders = 60;

/// Plans concrete reminders for the coming days. Rules:
///
/// * Water every N minutes in waking hours. Right after a workout it adds a
///   drink reminder at +20 minutes and skips the half hour before it; on
///   training days the message asks for a little more.
/// * Meals at their times. Within two hours after a workout the message is
///   about protein for recovery.
/// * Movement breaks in working hours (weekdays by default), but not in the
///   hour after a workout.
/// * The workout reminder is skipped today if you've trained already; its
///   message follows readiness and your streak.
/// * A refuel reminder 45 minutes after a long or demanding workout.
List<PlannedReminder> planReminders(
  ReminderSettings s,
  ReminderContext c, {
  int max = maxPendingReminders,
}) {
  final out = <PlannedReminder>[];
  final now = c.now;
  final end = c.lastWorkoutEnd;
  final today = DateTime(now.year, now.month, now.day);
  var seq = 0;

  void add(DateTime at, ReminderKind kind, String title, String body) {
    if (!at.isAfter(now)) return;
    out.add(
      PlannedReminder(id: 0, at: at, kind: kind, title: title, body: body),
    );
    seq++;
  }

  bool nearWorkout(DateTime at, Duration after) =>
      end != null && !at.isBefore(end) && at.isBefore(end.add(after));

  // After a workout.
  if (end != null && end.isAfter(now.subtract(const Duration(hours: 3)))) {
    final w = c.lastWorkout!;
    if (s.water) {
      add(
        end.add(const Duration(minutes: 20)),
        ReminderKind.water,
        t('Rehydrate'),
        t('You trained earlier. Drink a glass of water to recover.'),
      );
    }
    final long = w.durationMs >= 20 * 60000 || w.calories >= 120;
    if (long && (s.meals || s.water) && s.refuelAt == null) {
      add(
        end.add(const Duration(minutes: 45)),
        ReminderKind.refuel,
        t('Time to refuel'),
        t(
          'Eat something with protein and carbohydrates to help your muscles recover.',
        ),
      );
    }
  }

  // Asked for on the results screen.
  final refuel = s.refuelAt;
  if (refuel != null) {
    add(
      refuel,
      ReminderKind.refuel,
      t('Time to refuel'),
      t(
        'Eat something with protein and carbohydrates to help your muscles recover.',
      ),
    );
  }

  for (var day = 0; day < 7; day++) {
    final date = today.add(Duration(days: day));
    DateTime at(DayMinute m) => date.add(Duration(minutes: m));
    final trainingDay = day == 0 && c.workedOutToday;

    if (s.water && s.waterEvery > 0) {
      var i = 0;
      for (var m = s.dayStart; m <= s.dayEnd; m += s.waterEvery) {
        final when = at(m);
        // The post-workout reminder covers this slot.
        if (end != null &&
            when.isAfter(end.subtract(const Duration(minutes: 10))) &&
            when.isBefore(end.add(const Duration(minutes: 30)))) {
          continue;
        }
        add(
          when,
          ReminderKind.water,
          t('Water break'),
          trainingDay
              ? t('You trained today, so drink a little more than usual.')
              : [
                  t('A glass of water keeps your energy up.'),
                  t('Stay hydrated: take a few sips now.'),
                  t('Your muscles work better hydrated. Time for water.'),
                ][i++ % 3],
        );
      }
    }

    if (s.meals) {
      for (final (minute, title) in [
        (s.breakfast, t('Breakfast time')),
        (s.lunch, t('Lunch time')),
        (s.dinner, t('Dinner time')),
      ]) {
        final when = at(minute);
        add(
          when,
          ReminderKind.meal,
          title,
          nearWorkout(when, const Duration(hours: 2))
              ? t(
                  'Make it protein-rich to help your muscles recover from today’s workout.',
                )
              : t('Take a proper break and eat a balanced meal.'),
        );
      }
    }

    final weekday = date.weekday <= DateTime.friday;
    if (s.move && s.moveEvery > 0 && (weekday || !s.moveWeekdaysOnly)) {
      var i = 0;
      for (var m = s.workStart + s.moveEvery; m < s.workEnd; m += s.moveEvery) {
        final when = at(m);
        if (nearWorkout(when, const Duration(hours: 1))) continue;
        add(
          when,
          ReminderKind.move,
          t('Move break'),
          [
            t('Stand up, roll your shoulders and stretch for two minutes.'),
            t('You have been still for a while. Walk around for a minute.'),
            t('Ten slow squats or a short walk will wake you up.'),
          ][i++ % 3],
        );
      }
    }

    if (s.workout && !(day == 0 && c.workedOutToday)) {
      final when = at(s.workoutAt);
      String body;
      if (day == 0 && c.readiness == ReadinessLevel.recover) {
        body = t(
          'Your body is recovering. A light session or mobility work is perfect today.',
        );
      } else if (day == 0 && c.readiness == ReadinessLevel.push) {
        body = t('You are well recovered. A great day to push for a record.');
      } else if (c.streakDays > 0) {
        body = tf('Keep your {0}-day streak alive with a quick session.', [
          c.streakDays + day,
        ]);
      } else {
        body = t('A short session is better than none. Your coach is ready.');
      }
      add(when, ReminderKind.workout, t('Time to train'), body);
    }
  }

  out.sort((a, b) => a.at.compareTo(b.at));
  return [
    for (final (i, r) in out.take(math.min(max, seq)).indexed)
      PlannedReminder(
        id: 1000 + i,
        at: r.at,
        kind: r.kind,
        title: r.title,
        body: r.body,
      ),
  ];
}

abstract class ReminderStore {
  Future<ReminderSettings> load();
  Future<void> save(ReminderSettings settings);
}

class PrefsReminderStore implements ReminderStore {
  static const _key = 'reminders_v1';
  late final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  @override
  Future<ReminderSettings> load() async {
    try {
      final raw = await _prefs.getString(_key);
      return raw == null
          ? const ReminderSettings()
          : ReminderSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      return const ReminderSettings();
    }
  }

  @override
  Future<void> save(ReminderSettings settings) =>
      _prefs.setString(_key, jsonEncode(settings.toJson()));
}

class MemoryReminderStore implements ReminderStore {
  MemoryReminderStore([this._settings = const ReminderSettings()]);
  ReminderSettings _settings;

  @override
  Future<ReminderSettings> load() async => _settings;

  @override
  Future<void> save(ReminderSettings settings) async => _settings = settings;
}

/// Delivers planned reminders as notifications.
abstract class NotificationScheduler {
  Future<void> init();

  /// Cancels everything pending and schedules [reminders].
  Future<void> replaceAll(List<PlannedReminder> reminders);
}

/// Local notifications (no server): flutter_local_notifications with
/// absolute times, so no timezone database is needed.
class LocalNotificationScheduler implements NotificationScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  @override
  Future<void> init() async {
    if (_ready) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_repup'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Notifications unavailable: $e');
    }
  }

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {
    await init();
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
      for (final r in reminders) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          scheduledDate: tz.TZDateTime.from(r.at.toUtc(), tz.UTC),
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              'repup_${r.kind.name}',
              switch (r.kind) {
                ReminderKind.water => t('Water'),
                ReminderKind.meal => t('Meals'),
                ReminderKind.move => t('Move breaks'),
                ReminderKind.workout => t('Workouts'),
                ReminderKind.refuel => t('Recovery'),
              },
              importance: Importance.defaultImportance,
              priority: Priority.defaultPriority,
              // The small icon's tint: Luxe.gold.
              color: const Color(0xFFCFB27C),
            ),
            iOS: const DarwinNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (e) {
      debugPrint('Scheduling reminders failed: $e');
    }
  }
}

class FakeNotificationScheduler implements NotificationScheduler {
  List<PlannedReminder> scheduled = const [];
  var replacements = 0;

  @override
  Future<void> init() async {}

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {
    scheduled = reminders;
    replacements++;
  }
}

/// The user's reminder settings plus scheduling.
class Reminders extends ChangeNotifier {
  Reminders(this._store, this._scheduler);

  final ReminderStore _store;
  final NotificationScheduler _scheduler;
  ReminderSettings _settings = const ReminderSettings();

  ReminderSettings get settings => _settings;

  Future<void> load() async {
    _settings = await _store.load();
    notifyListeners();
  }

  Future<void> update(
    ReminderSettings settings,
    ReminderContext context,
  ) async {
    _settings = settings;
    notifyListeners();
    await _store.save(settings);
    await replan(context);
  }

  /// Schedules a one-off refuel reminder at [at].
  Future<void> remindToRefuel(DateTime at, ReminderContext context) =>
      update(_settings.copyWith(refuelAt: () => at), context);

  /// Re-plans upcoming notifications (after a workout, on launch, after a
  /// settings or language change).
  Future<List<PlannedReminder>> replan(ReminderContext context) async {
    // Forget a one-off refuel reminder once it has passed.
    final refuel = _settings.refuelAt;
    if (refuel != null && !refuel.isAfter(context.now)) {
      _settings = _settings.copyWith(refuelAt: () => null);
      await _store.save(_settings);
    }
    final plan = _settings.any
        ? planReminders(_settings, context)
        : <PlannedReminder>[];
    await _scheduler.replaceAll(plan);
    return plan;
  }
}
