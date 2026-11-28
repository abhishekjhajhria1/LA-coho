import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/exercises.dart';
import '../rust/api/types.dart';
import '../util/exercise_ui.dart';
import '../widgets/readiness_card.dart';
import 'exercise_detail_screen.dart';
import 'programs.dart';

/// The Train tab: readiness, programs and the exercise library.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.refresh});

  final ValueNotifier<int> refresh;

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = Services.of(context).social.profile.name;
    final shown = _category == null
        ? _exercises
        : _exercises.where((e) => e.category == _category).toList();
    final p = _progress;
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            title: Text(
              name.isEmpty ? 'RepUp' : 'Hey $name 👋',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            actions: [
              if (p != null) ...[
                _Pill(
                  icon: '🔥',
                  text: '${p.currentStreakDays}',
                  tooltip: 'Day streak',
                ),
                const SizedBox(width: 6),
                _Pill(icon: '⚡', text: 'Lv ${p.level}', tooltip: p.levelName),
                const SizedBox(width: 12),
              ],
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: ReadinessCard(
                refresh: widget.refresh,
                onLevel: (l) {
                  if (l != _level) setState(() => _level = l);
                },
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverToBoxAdapter(
              child: _QuickStartCard(
                pick: quickPick(_level),
                onStart: (program) => _open(ProgramScreen(program: program)),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Programs',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 140,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: presetPrograms.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final program = presetPrograms[i];
                  return _ProgramCard(
                    program: program,
                    onTap: () => _open(ProgramScreen(program: program)),
                  );
                },
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Exercises',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final c in [null, ...ExerciseCategory.values])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(categoryLabel(c)),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 240,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 200,
              ),
              itemCount: shown.length,
              itemBuilder: (context, i) => _ExerciseCard(
                info: shown[i],
                onTap: () => _open(ExerciseDetailScreen(info: shown[i])),
              ),
            ),
          ),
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
      reason: "You're well recovered. Let's push the pace.",
    ),
    ReadinessLevel.steady => (
      program: named('Full Body Blast'),
      reason: 'A balanced session for a steady day.',
    ),
    ReadinessLevel.recover => (
      program: named('Core Crusher'),
      reason: 'Your body needs recovery: a lighter core session.',
    ),
    ReadinessLevel.unknown => (
      program: named('Full Body Blast'),
      reason: 'Five classics that hit everything. Just press start.',
    ),
  };
}

class _QuickStartCard extends StatelessWidget {
  const _QuickStartCard({required this.pick, required this.onStart});
  final ({Program program, String reason}) pick;
  final ValueChanged<Program> onStart;

  @override
  Widget build(BuildContext context) {
    final p = pick.program;
    return Material(
      key: const Key('quick-start'),
      color: const Color(0xFF161C22),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onStart(p),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.color.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(p.emoji, style: const TextStyle(fontSize: 26)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "TODAY'S PICK",
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.5,
                        color: Colors.white54,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${p.name} · ~${p.estimatedMinutes} min',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      pick.reason,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => onStart(p),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(72, 44),
                  backgroundColor: p.color,
                ),
                child: const Text('Go'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text, required this.tooltip});
  final String icon;
  final String text;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF161C22),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          '$icon $text',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _ProgramCard extends StatelessWidget {
  const _ProgramCard({required this.program, required this.onTap});
  final Program program;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          width: 220,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [program.color, program.color.withValues(alpha: 0.45)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(program.emoji, style: const TextStyle(fontSize: 26)),
              const Spacer(),
              Text(
                program.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              Text(
                '${program.steps.length} moves · ~${program.estimatedMinutes} min',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExerciseCard extends StatelessWidget {
  const _ExerciseCard({required this.info, required this.onTap});

  final ExerciseInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = exerciseColor(info.kind);
    return Material(
      color: const Color(0xFF161C22),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(exerciseIcon(info.kind), color: color, size: 30),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Flexible(
                      child: Text(
                        info.tagline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white60,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    info.cameraView == CameraView.side
                        ? Icons.switch_left
                        : Icons.person_outline,
                    size: 14,
                    color: Colors.white54,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      info.isTimed
                          ? 'Timed hold'
                          : cameraViewLabel(info.cameraView),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white54,
                      ),
                    ),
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
