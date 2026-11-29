import 'package:material_ui/material_ui.dart' hide Badge;

import '../app.dart';
import '../rust/api/types.dart';
import '../util/exercise_ui.dart';
import 'history_screen.dart';
import 'summary_screen.dart' show recordLabel;
import '../ui/luxe.dart';
import '../l10n/i18n.dart';

/// Levels, streaks, badges, personal records and history.
class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key, required this.refresh});

  final ValueNotifier<int> refresh;

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  ProgressReport? _report;

  @override
  void initState() {
    super.initState();
    widget.refresh.addListener(_load);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void dispose() {
    widget.refresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final r = await Services.of(context).progress.report();
    if (mounted) setState(() => _report = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return SafeArea(
      bottom: false,
      child: r == null
          ? const Center(child: CircularProgressIndicator(strokeWidth: 1.5))
          : RefreshIndicator(
              color: Luxe.gold,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 48),
                children: [
                  PageHeader(eyebrow: t('Progress'), title: t('Your record.')),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Luxe.gutter,
                    ),
                    child: _LevelCard(report: r),
                  ),
                  const SizedBox(height: 28),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Luxe.gutter,
                    ),
                    child: Wrap(
                      runSpacing: 24,
                      children: [
                        _StatBox('${r.currentStreakDays}', t('Day streak')),
                        _StatBox('${r.totalReps}', t('Total reps')),
                        _StatBox('${r.totalWorkouts}', t('Workouts')),
                        _StatBox(
                          '${r.badges.where((b) => b.unlocked).length}/${r.badges.length}',
                          t('Badges'),
                        ),
                        _StatBox(formatClock(r.totalHoldMs), t('Time holding')),
                        _StatBox(
                          r.totalCalories.round().toString(),
                          t('Calories'),
                        ),
                      ],
                    ),
                  ),
                  SectionTitle(t('This week')),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Luxe.gutter,
                    ),
                    child: _WeekChart(values: r.last7DaysReps),
                  ),
                  SectionTitle(t('Personal records')),
                  if (r.records.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: Luxe.gutter),
                      child: T(
                        'Finish a workout to set your first records.',
                        style: TextStyle(color: Luxe.ash),
                      ),
                    )
                  else
                    for (final rec in r.records)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Luxe.gutter,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              exerciseIcon(rec.exercise),
                              color: Luxe.ash,
                              size: 20,
                            ),
                            const SizedBox(width: 16),
                            Expanded(child: Text(recordLabel(rec))),
                          ],
                        ),
                      ),
                  SectionTitle(t('Badges')),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Luxe.gutter,
                    ),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 116,
                            mainAxisExtent: 124,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                          ),
                      itemCount: r.badges.length,
                      itemBuilder: (context, i) =>
                          _BadgeTile(badge: r.badges[i]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  LuxeRow(
                    leading: Icons.history_rounded,
                    title: t('Workout history'),
                    showChevron: true,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HistoryScreen(),
                        ),
                      );
                      _load();
                    },
                  ),
                ],
              ),
            ),
    );
  }
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({required this.report});
  final ProgressReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final frac = r.xpForNextLevel == 0 ? 0.0 : r.xpIntoLevel / r.xpForNextLevel;
    return LuxeCard(
      borderColor: Luxe.goldDim,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${r.level}',
                key: const Key('level'),
                style: Luxe.display(64, color: Luxe.gold),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Eyebrow(t('Level')),
                      const SizedBox(height: 6),
                      Text(r.levelName, style: Luxe.display(28)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          HairlineProgress(value: frac),
          const SizedBox(height: 10),
          Text(
            tf('{0} of {1} XP to level {2}', [
              r.xpIntoLevel,
              r.xpForNextLevel,
              r.level + 1,
            ]),
            style: const TextStyle(color: Luxe.stone, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: 1 / 3,
    child: StatBlock(value: value, label: label, size: 30),
  );
}

class _WeekChart extends StatelessWidget {
  const _WeekChart({required this.values});
  final List<int> values;

  @override
  Widget build(BuildContext context) {
    final maxV = values.fold<int>(1, (a, b) => b > a ? b : a);
    final today = DateTime.now();
    const names = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, v) in values.indexed)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (v > 0)
                    Text(
                      '$v',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Luxe.stone,
                        fontFeatures: Luxe.tabular,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 17),
                    height: 3 + 92 * v / maxV,
                    decoration: BoxDecoration(
                      color: i == values.length - 1
                          ? Luxe.gold
                          : Luxe.lineStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    names[today
                            .subtract(Duration(days: values.length - 1 - i))
                            .weekday -
                        1],
                    style: TextStyle(
                      fontSize: 11,
                      color: i == values.length - 1 ? Luxe.ivory : Luxe.ash,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BadgeTile extends StatelessWidget {
  const _BadgeTile({required this.badge});
  final Badge badge;

  @override
  Widget build(BuildContext context) {
    final color = badgeTierColor(badge.tier);
    final on = badge.unlocked;
    return Tooltip(
      message:
          '${badge.description}${on ? '' : ' (${(badge.progress * 100).round()}%)'}',
      child: Column(
        children: [
          SizedBox.square(
            dimension: 64,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: badge.progress,
                  strokeWidth: 1.5,
                  color: on ? color : Luxe.ash,
                  backgroundColor: Luxe.line,
                ),
                Icon(
                  Icons.workspace_premium_outlined,
                  color: on ? color : Luxe.lineStrong,
                  size: 26,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            badge.name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: on ? Luxe.ivory : Luxe.ash,
            ),
          ),
        ],
      ),
    );
  }
}
