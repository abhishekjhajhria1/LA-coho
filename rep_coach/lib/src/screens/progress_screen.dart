import 'package:material_ui/material_ui.dart' hide Badge;

import '../app.dart';
import '../rust/api/types.dart';
import '../util/exercise_ui.dart';
import 'history_screen.dart';
import 'summary_screen.dart' show recordLabel;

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
      child: r == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  const Text(
                    'Progress',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 12),
                  _LevelCard(report: r),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _StatBox('🔥', '${r.currentStreakDays}', 'day streak'),
                      const SizedBox(width: 10),
                      _StatBox(
                        '🏅',
                        '${r.badges.where((b) => b.unlocked).length}/${r.badges.length}',
                        'badges',
                      ),
                      const SizedBox(width: 10),
                      _StatBox('💪', '${r.totalReps}', 'total reps'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _StatBox('🏋️', '${r.totalWorkouts}', 'workouts'),
                      const SizedBox(width: 10),
                      _StatBox('⏱️', formatClock(r.totalHoldMs), 'holding'),
                      const SizedBox(width: 10),
                      _StatBox(
                        '🔥',
                        r.totalCalories.round().toString(),
                        'kcal',
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const _Heading('This week'),
                  _WeekChart(values: r.last7DaysReps),
                  const SizedBox(height: 20),
                  const _Heading('Badges'),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 120,
                          mainAxisExtent: 128,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                        ),
                    itemCount: r.badges.length,
                    itemBuilder: (context, i) => _BadgeTile(badge: r.badges[i]),
                  ),
                  const SizedBox(height: 20),
                  const _Heading('Personal records'),
                  if (r.records.isEmpty)
                    const Text(
                      'Finish a workout to set your first records.',
                      style: TextStyle(color: Colors.white60),
                    )
                  else
                    for (final rec in r.records)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          exerciseIcon(rec.exercise),
                          color: exerciseColor(rec.exercise),
                        ),
                        title: Text(recordLabel(rec)),
                      ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HistoryScreen(),
                        ),
                      );
                      _load();
                    },
                    icon: const Icon(Icons.history),
                    label: const Text('Workout history'),
                  ),
                ],
              ),
            ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({required this.report});
  final ProgressReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final frac = r.xpForNextLevel == 0 ? 0.0 : r.xpIntoLevel / r.xpForNextLevel;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF5B2EE5), Color(0xFF00C2A8)],
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: Colors.black26,
            child: Text(
              '${r.level}',
              key: const Key('level'),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.levelName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: frac.clamp(0.0, 1.0),
                    minHeight: 10,
                    color: Colors.white,
                    backgroundColor: Colors.white24,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${r.xpIntoLevel} / ${r.xpForNextLevel} XP to level ${r.level + 1}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox(this.emoji, this.value, this.label);
  final String emoji;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF161C22),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(emoji),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
        ],
      ),
    ),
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
                        fontSize: 10,
                        color: Colors.white70,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    height: 6 + 90 * v / maxV,
                    decoration: BoxDecoration(
                      color: i == values.length - 1
                          ? const Color(0xFF00C2A8)
                          : const Color(0x6600C2A8),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    names[today
                            .subtract(Duration(days: values.length - 1 - i))
                            .weekday -
                        1],
                    style: const TextStyle(fontSize: 11, color: Colors.white54),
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
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: on ? color.withValues(alpha: 0.15) : const Color(0xFF161C22),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: on ? color : Colors.white10),
        ),
        child: Column(
          children: [
            SizedBox.square(
              dimension: 52,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: badge.progress,
                    strokeWidth: 4,
                    color: on ? color : Colors.white38,
                    backgroundColor: Colors.white10,
                  ),
                  Icon(
                    Icons.military_tech,
                    color: on ? color : Colors.white24,
                    size: 30,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              badge.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: on ? Colors.white : Colors.white54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
