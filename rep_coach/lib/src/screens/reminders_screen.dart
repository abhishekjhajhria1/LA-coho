import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../l10n/i18n.dart';
import '../services/permissions.dart';
import '../services/reminders.dart';
import '../ui/luxe.dart';
import '../ui/permission_gate.dart';

/// Water, meals, movement breaks and workout reminders.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  List<PlannedReminder> _upcoming = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preview();
  }

  Future<void> _preview() async {
    final services = Services.of(context);
    final ctx = await services.reminderContext();
    final s = services.reminders.settings;
    if (!mounted) return;
    setState(
      () =>
          _upcoming = s.any ? planReminders(s, ctx).take(3).toList() : const [],
    );
  }

  Future<void> _save(ReminderSettings next, {bool turningOn = false}) async {
    if (turningOn &&
        !await ensurePermission(context, AppPermission.notifications)) {
      return;
    }
    if (!mounted) return;
    final services = Services.of(context);
    await services.reminders.update(next, await services.reminderContext());
    await _preview();
  }

  Future<void> _pickTime(
    DayMinute current,
    ValueChanged<DayMinute> done,
  ) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked != null) done(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    final reminders = Services.of(context).reminders;
    return ListenableBuilder(
      listenable: reminders,
      builder: (context, _) {
        final s = reminders.settings;
        Widget toggle(
          String key,
          bool value,
          ReminderSettings Function(bool) apply,
        ) => Switch(
          key: Key('reminder-$key'),
          value: value,
          onChanged: (v) => _save(apply(v), turningOn: v),
        );
        Widget time(
          String label,
          DayMinute m,
          ReminderSettings Function(DayMinute) apply,
        ) => LuxeRow(
          title: label,
          trailing: Text(
            formatDayMinute(m),
            style: Luxe.display(22).copyWith(fontFeatures: Luxe.tabular),
          ),
          onTap: () => _pickTime(m, (v) => _save(apply(v))),
        );
        Widget every(
          int minutes,
          List<int> options,
          ReminderSettings Function(int) apply,
        ) => Padding(
          padding: const EdgeInsets.fromLTRB(Luxe.gutter, 4, Luxe.gutter, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in options)
                LuxeChoice(
                  label: o % 60 == 0
                      ? tp(o ~/ 60, 'Every hour', 'Every {0} hours')
                      : tf('Every {0} min', [o]),
                  selected: minutes == o,
                  onTap: () => _save(apply(o)),
                ),
            ],
          ),
        );

        return Scaffold(
          appBar: AppBar(title: Text(t('REMINDERS'))),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PageHeader(
                eyebrow: t('Reminders'),
                title: t('Gentle nudges.'),
                padding: const EdgeInsets.fromLTRB(
                  Luxe.gutter,
                  8,
                  Luxe.gutter,
                  8,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
                child: Text(
                  t(
                    'RepUp plans reminders around your day: more water after training, '
                    'protein after a workout, no move break right after one, and no '
                    'workout nudge once you have trained.',
                  ),
                  style: const TextStyle(color: Luxe.stone, height: 1.45),
                ),
              ),
              if (_upcoming.isNotEmpty) ...[
                SectionTitle(t('Coming up')),
                for (final r in _upcoming)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Luxe.gutter,
                      0,
                      Luxe.gutter,
                      12,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 64,
                          child: Text(
                            formatDayMinute(r.at.hour * 60 + r.at.minute),
                            style: Luxe.display(20, color: Luxe.gold),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                r.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Luxe.stone,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              SectionTitle(t('Water')),
              LuxeRow(
                leading: Icons.water_drop_outlined,
                title: t('Drink water'),
                subtitle: t('Through the day, and after you train.'),
                trailing: toggle('water', s.water, (v) => s.copyWith(water: v)),
              ),
              if (s.water) ...[
                every(s.waterEvery, const [
                  60,
                  90,
                  120,
                  180,
                ], (v) => s.copyWith(waterEvery: v)),
                time(t('From'), s.dayStart, (v) => s.copyWith(dayStart: v)),
                time(t('Until'), s.dayEnd, (v) => s.copyWith(dayEnd: v)),
              ],
              SectionTitle(t('Meals')),
              LuxeRow(
                leading: Icons.restaurant_outlined,
                title: t('Eat well'),
                subtitle: t('Regular meals, with protein after a workout.'),
                trailing: toggle('meals', s.meals, (v) => s.copyWith(meals: v)),
              ),
              if (s.meals) ...[
                time(
                  t('Breakfast'),
                  s.breakfast,
                  (v) => s.copyWith(breakfast: v),
                ),
                time(t('Lunch'), s.lunch, (v) => s.copyWith(lunch: v)),
                time(t('Dinner'), s.dinner, (v) => s.copyWith(dinner: v)),
              ],
              SectionTitle(t('Move breaks')),
              LuxeRow(
                leading: Icons.directions_walk_rounded,
                title: t('Stand up and move'),
                subtitle: t('Short breaks during long working hours.'),
                trailing: toggle('move', s.move, (v) => s.copyWith(move: v)),
              ),
              if (s.move) ...[
                every(s.moveEvery, const [
                  60,
                  90,
                  120,
                ], (v) => s.copyWith(moveEvery: v)),
                time(t('From'), s.workStart, (v) => s.copyWith(workStart: v)),
                time(t('Until'), s.workEnd, (v) => s.copyWith(workEnd: v)),
                LuxeRow(
                  title: t('Weekdays only'),
                  trailing: Switch(
                    value: s.moveWeekdaysOnly,
                    onChanged: (v) => _save(s.copyWith(moveWeekdaysOnly: v)),
                  ),
                ),
              ],
              SectionTitle(t('Training')),
              LuxeRow(
                leading: Icons.fitness_center_rounded,
                title: t('Workout reminder'),
                subtitle: t('Skipped on days you have already trained.'),
                trailing: toggle(
                  'workout',
                  s.workout,
                  (v) => s.copyWith(workout: v),
                ),
              ),
              if (s.workout)
                time(t('At'), s.workoutAt, (v) => s.copyWith(workoutAt: v)),
            ],
          ),
        );
      },
    );
  }
}
