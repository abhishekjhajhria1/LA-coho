import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/exercises.dart';
import '../rust/api/types.dart';
import '../ui/luxe.dart';
import '../util/exercise_ui.dart';
import '../widgets/readiness_card.dart';
import 'exercise_detail_screen.dart';
import 'programs.dart';

/// The Train tab: greeting, readiness, today's session, programs and the
/// movement library.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.refresh, this.onOpenCrew});

  final ValueNotifier<int> refresh;
  final VoidCallback? onOpenCrew;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final List<ExerciseInfo> _exercises = listExercises();
  ExerciseCategory? _category;
  ProgressReport? _progress;
  ReadinessLevel _level = ReadinessLevel.unknown;

  @override
  void initState() {
    super.initState();
    widget.refresh.addListener(_loadProgress);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadProgress();
  }

  @override
  void dispose() {
    widget.refresh.removeListener(_loadProgress);
    super.dispose();
  }

  Future<void> _loadProgress() async {
    final report = await Services.of(context).progress.report();
    if (mounted) setState(() => _progress = report);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    widget.refresh.value++;
  }

  static String _greeting(DateTime now) {
    final h = now.hour;
    if (h < 5) return 'Good night';
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  static String _date(DateTime t) {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June', //
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    return '${days[t.weekday - 1]}, ${t.day} ${months[t.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final user = Services.of(context).user.profile;
    final now = DateTime.now();
    final shown = _category == null
        ? _exercises
        : _exercises.where((e) => e.category == _category).toList();
    final p = _progress;
    final name = user.name.trim().split(' ').first;
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Luxe.gutter,
                28,
                Luxe.gutter,
                24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Eyebrow(_date(now)),
                  const SizedBox(height: 14),
                  Text(
                    name.isEmpty
                        ? '${_greeting(now)}.'
                        : '${_greeting(now)},\n$name.',
                    style: Luxe.display(44, height: 1.04),
                  ),
                  if (p != null && p.totalWorkouts > 0) ...[
                    const SizedBox(height: 14),
                    Text(
                      [
                        'Level ${p.level} · ${p.levelName}',
                        if (p.currentStreakDays > 0)
                          '${p.currentStreakDays}-day streak',
                      ].join('   ·   '),
                      style: const TextStyle(color: Luxe.stone, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            sliver: SliverToBoxAdapter(
              child: _TodayCard(
                pick: quickPick(_level),
                onStart: (program) => _open(ProgramScreen(program: program)),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            sliver: SliverToBoxAdapter(
              child: ReadinessCard(
                refresh: widget.refresh,
                onLevel: (l) {
                  if (l != _level) setState(() => _level = l);
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SectionTitle('Programs')),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 168,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
                scrollDirection: Axis.horizontal,
                itemCount: presetPrograms.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final program = presetPrograms[i];
                  return _ProgramCard(
                    index: i + 1,
                    program: program,
                    onTap: () => _open(ProgramScreen(program: program)),
                  );
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SectionTitle('Movements')),
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
              child: Row(
                children: [
                  for (final c in [null, ...ExerciseCategory.values])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: LuxeChoice(
                        label: categoryLabel(c),
                        selected: _category == c,
                        onTap: () => setState(() => _category = c),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          SliverList.separated(
            itemCount: shown.length,
            separatorBuilder: (_, _) => const Padding(
              padding: EdgeInsets.only(left: Luxe.gutter + 64),
              child: Divider(),
            ),
            itemBuilder: (context, i) => _ExerciseRow(
              info: shown[i],
              onTap: () => _open(ExerciseDetailScreen(info: shown[i])),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }
}

/// Today's one-tap workout, chosen from readiness.
({Program program, String reason}) quickPick(ReadinessLevel level) {
  Program named(String name) =>
      presetPrograms.firstWhere((p) => p.name == name);
  return switch (level) {
    ReadinessLevel.push => (
      program: named('HIIT Inferno'),
      reason: "You're well recovered. A day to push the pace.",
    ),
    ReadinessLevel.steady => (
      program: named('Full Body Blast'),
      reason: 'A balanced session for a steady day.',
    ),
    ReadinessLevel.recover => (
      program: named('Core Crusher'),
      reason: 'Your body is asking for recovery. Something lighter.',
    ),
    ReadinessLevel.unknown => (
      program: named('Full Body Blast'),
      reason: 'Five classics that work everything.',
    ),
  };
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.pick, required this.onStart});
  final ({Program program, String reason}) pick;
  final ValueChanged<Program> onStart;

  @override
  Widget build(BuildContext context) {
    final p = pick.program;
    return Material(
      key: const Key('quick-start'),
      color: Luxe.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Luxe.radius),
        side: const BorderSide(color: Luxe.goldDim),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onStart(p),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x1FCFB27C), Color(0x00CFB27C)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Eyebrow("Today's session", color: Luxe.gold),
              const SizedBox(height: 12),
              Text(p.name, style: Luxe.display(34, height: 1.05)),
              const SizedBox(height: 8),
              Text(
                pick.reason,
                style: const TextStyle(color: Luxe.stone, height: 1.4),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${p.steps.length} movements   ·   ${p.estimatedMinutes} min',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Luxe.stone, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () => onStart(p),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(96, 44),
                    ),
                    child: const Text('Begin'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgramCard extends StatelessWidget {
  const _ProgramCard({
    required this.index,
    required this.program,
    required this.onTap,
  });
  final int index;
  final Program program;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      child: LuxeCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              index.toString().padLeft(2, '0'),
              style: Luxe.display(22, color: Luxe.gold),
            ),
            const Spacer(),
            Text(
              program.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Luxe.display(24, height: 1.1),
            ),
            const SizedBox(height: 8),
            Text(
              '${program.steps.length} movements · ${program.estimatedMinutes} min',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Luxe.stone, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({required this.info, required this.onTap});

  final ExerciseInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Luxe.gutter,
          vertical: 14,
        ),
        child: Row(
          children: [
            Emblem(exerciseIcon(info.kind), size: 46),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    info.tagline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: Luxe.stone),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              info.isTimed
                  ? 'HOLD'
                  : (info.countsPerSide ? 'PER SIDE' : 'REPS'),
              style: Luxe.eyebrow.copyWith(color: Luxe.ash, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}
