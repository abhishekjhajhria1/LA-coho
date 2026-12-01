import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Badge;

import '../app.dart';
import '../rust/api/exercises.dart';
import '../rust/api/types.dart';
import '../services/workout_saver.dart';
import '../services/permissions.dart';
import '../ui/permission_gate.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_plan.dart';
import 'workout_screen.dart';
import '../ui/luxe.dart';
import '../l10n/i18n.dart';

class ProgramStep {
  const ProgramStep(this.exercise, this.plan, {this.restAfter = 30});
  final ExerciseKind exercise;
  final WorkoutPlan plan;

  /// Rest before the next step, in seconds.
  final int restAfter;
}

/// A guided, multi-exercise workout.
class Program {
  const Program({
    required this.name,
    required this.emoji,
    required this.description,
    required this.color,
    required this.steps,
  });
  final String name;
  final String emoji;
  final String description;
  final Color color;
  final List<ProgramStep> steps;

  /// [name] in the current language ([name] itself is the program's id).
  String get title => t(name);

  /// [description] in the current language.
  String get blurb => t(description);

  int get estimatedMinutes {
    var seconds = 0;
    for (final s in steps) {
      final p = s.plan;
      seconds += switch (p.mode) {
        WorkoutMode.target =>
          p.sets * (p.target * 3) + (p.sets - 1) * p.restSeconds,
        WorkoutMode.amrap => p.timeCapSeconds,
        WorkoutMode.tabata => p.rounds * (p.workSeconds + p.roundRestSeconds),
      };
      seconds += s.restAfter + p.countdownSeconds;
    }
    return (seconds / 60).ceil();
  }
}

const presetPrograms = [
  Program(
    name: 'Full Body Blast',
    emoji: '🔥',
    description: 'Five classics that hit everything. Great daily starter.',
    color: Color(0xFFFF7A45),
    steps: [
      ProgramStep(ExerciseKind.squat, WorkoutPlan(target: 15)),
      ProgramStep(ExerciseKind.pushUp, WorkoutPlan(target: 10)),
      ProgramStep(ExerciseKind.lunge, WorkoutPlan(target: 12)),
      ProgramStep(ExerciseKind.plank, WorkoutPlan(target: 30)),
      ProgramStep(
        ExerciseKind.jumpingJack,
        WorkoutPlan(target: 30),
        restAfter: 0,
      ),
    ],
  ),
  Program(
    name: 'Leg Day',
    emoji: '🦵',
    description: 'Squats, lunges, bridges and a wall sit finisher.',
    color: Color(0xFF00C2A8),
    steps: [
      ProgramStep(
        ExerciseKind.squat,
        WorkoutPlan(target: 12, sets: 3, restSeconds: 45),
        restAfter: 45,
      ),
      ProgramStep(ExerciseKind.lunge, WorkoutPlan(target: 12)),
      ProgramStep(ExerciseKind.gluteBridge, WorkoutPlan(target: 15)),
      ProgramStep(ExerciseKind.wallSit, WorkoutPlan(target: 45), restAfter: 0),
    ],
  ),
  Program(
    name: 'Upper Body Burn',
    emoji: '💪',
    description: 'Push, press and curl your way to a pump.',
    color: Color(0xFF5B8CFF),
    steps: [
      ProgramStep(ExerciseKind.pushUp, WorkoutPlan(target: 12)),
      ProgramStep(ExerciseKind.tricepDip, WorkoutPlan(target: 12)),
      ProgramStep(ExerciseKind.shoulderPress, WorkoutPlan(target: 10)),
      ProgramStep(ExerciseKind.bicepCurl, WorkoutPlan(target: 12)),
      ProgramStep(
        ExerciseKind.lateralRaise,
        WorkoutPlan(target: 12),
        restAfter: 0,
      ),
    ],
  ),
  Program(
    name: 'Core Crusher',
    emoji: '🧱',
    description: 'Sit-ups, climbers, bridges and a long plank.',
    color: Color(0xFFB37FEB),
    steps: [
      ProgramStep(ExerciseKind.sitUp, WorkoutPlan(target: 15)),
      ProgramStep(ExerciseKind.mountainClimber, WorkoutPlan(target: 30)),
      ProgramStep(ExerciseKind.gluteBridge, WorkoutPlan(target: 15)),
      ProgramStep(ExerciseKind.plank, WorkoutPlan(target: 45), restAfter: 0),
    ],
  ),
  Program(
    name: 'HIIT Inferno',
    emoji: '⚡',
    description: 'Intervals and AMRAPs. Bring a towel.',
    color: Color(0xFFFF4D4F),
    steps: [
      ProgramStep(
        ExerciseKind.highKnees,
        WorkoutPlan(target: 0, mode: WorkoutMode.tabata, rounds: 4),
      ),
      ProgramStep(
        ExerciseKind.burpee,
        WorkoutPlan(target: 0, mode: WorkoutMode.amrap, timeCapSeconds: 60),
      ),
      ProgramStep(
        ExerciseKind.mountainClimber,
        WorkoutPlan(target: 0, mode: WorkoutMode.tabata, rounds: 4),
      ),
      ProgramStep(
        ExerciseKind.jumpingJack,
        WorkoutPlan(target: 0, mode: WorkoutMode.amrap, timeCapSeconds: 45),
        restAfter: 0,
      ),
    ],
  ),
];

/// Program overview and runner.
class ProgramScreen extends StatelessWidget {
  const ProgramScreen({super.key, required this.program});
  final Program program;

  Future<void> _run(BuildContext context, {required bool demo}) async {
    if (!demo && !await ensurePermission(context, AppPermission.camera)) return;
    if (!context.mounted) return;
    final navigator = Navigator.of(context);
    final voice = Services.of(context).user.profile.voiceCoach;
    final results = <WorkoutResult>[];
    var lastDrinkAt = 0;
    for (final (i, step) in program.steps.indexed) {
      final info = exerciseInfo(kind: step.exercise);
      final result = await navigator.push<WorkoutResult>(
        MaterialPageRoute(
          builder: (_) => WorkoutScreen(
            info: info,
            plan: step.plan,
            demo: demo,
            voiceEnabled: voice,
            returnResult: true,
            programLabel: '${program.title} · ${i + 1}/${program.steps.length}',
          ),
        ),
      );
      if (result == null) break;
      results.add(result);
      final last = i == program.steps.length - 1;
      if (!last && step.restAfter > 0) {
        final next = exerciseInfo(kind: program.steps[i + 1].exercise);
        // Every ~8 minutes of program, suggest water during the rest.
        final elapsed = results.fold<int>(0, (s, r) => s + r.durationMs);
        final drink = elapsed - lastDrinkAt >= 8 * 60000;
        if (drink) lastDrinkAt = elapsed;
        final keepGoing = await navigator.push<bool>(
          MaterialPageRoute(
            builder: (_) =>
                RestScreen(seconds: step.restAfter, next: next, hydrate: drink),
          ),
        );
        if (keepGoing == false) break;
      }
    }
    if (results.isEmpty) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ProgramSummaryScreen(
          program: program,
          results: results,
          demo: demo,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cameraAvailable = Services.of(context).cameraAvailable;
    return Scaffold(
      appBar: AppBar(title: const T('PROGRAM')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Luxe.gutter, 8, Luxe.gutter, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Eyebrow(
                  tf('{0} movements · {1} min', [
                    program.steps.length,
                    program.estimatedMinutes,
                  ]),
                  color: Luxe.gold,
                ),
                const SizedBox(height: 14),
                Text(program.title, style: Luxe.display(48, height: 1.0)),
                const SizedBox(height: 14),
                Text(
                  program.blurb,
                  style: const TextStyle(
                    color: Luxe.stone,
                    fontSize: 16,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          SectionTitle(t('Sequence')),
          for (final (i, step) in program.steps.indexed) ...[
            _StepTile(index: i, step: step),
            if (step.restAfter > 0 && i < program.steps.length - 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Luxe.gutter + 46,
                  0,
                  Luxe.gutter,
                  6,
                ),
                child: Text(
                  tf('Rest {0} s', [step.restAfter]),
                  style: const TextStyle(color: Luxe.ash, fontSize: 12),
                ),
              ),
          ],
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (cameraAvailable) ...[
                  FilledButton(
                    onPressed: () => _run(context, demo: false),
                    child: const T('Start program'),
                  ),
                  const SizedBox(height: 12),
                ],
                OutlinedButton(
                  onPressed: () => _run(context, demo: true),
                  child: const T('Watch a demo'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({required this.index, required this.step});
  final int index;
  final ProgramStep step;

  @override
  Widget build(BuildContext context) {
    final info = exerciseInfo(kind: step.exercise);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Luxe.gutter,
        vertical: 10,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              '${index + 1}'.padLeft(2, '0'),
              style: Luxe.display(22, color: Luxe.gold),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${index + 1}. ${info.name}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  step.plan.describe(info),
                  style: const TextStyle(color: Luxe.stone, fontSize: 13),
                ),
              ],
            ),
          ),
          Icon(exerciseIcon(step.exercise), color: Luxe.ash, size: 20),
        ],
      ),
    );
  }
}

/// Countdown between program steps.
class RestScreen extends StatefulWidget {
  const RestScreen({
    super.key,
    required this.seconds,
    required this.next,
    this.hydrate = false,
  });
  final int seconds;
  final ExerciseInfo next;

  /// Suggest a drink of water during this rest.
  final bool hydrate;

  @override
  State<RestScreen> createState() => _RestScreenState();
}

class _RestScreenState extends State<RestScreen> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_left <= 1) {
        _timer?.cancel();
        Navigator.of(context).pop(true);
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Luxe.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(child: Eyebrow(t('REST'), color: Luxe.gold)),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  formatClock(_left * 1000),
                  style: Luxe.display(120).copyWith(fontFeatures: Luxe.tabular),
                ),
              ),
              const SizedBox(height: 40),
              Center(child: Eyebrow(t('Next'))),
              const SizedBox(height: 10),
              Center(child: Text(widget.next.name, style: Luxe.display(34))),
              const SizedBox(height: 12),
              Text(
                widget.next.cameraTip,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Luxe.stone, height: 1.45),
              ),
              if (widget.hydrate) ...[
                const SizedBox(height: 28),
                const Row(
                  key: Key('rest-hydrate'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.water_drop_outlined, color: Luxe.gold, size: 18),
                    SizedBox(width: 8),
                    Flexible(
                      child: T(
                        'Good moment for a few sips of water.',
                        style: TextStyle(color: Luxe.gold),
                      ),
                    ),
                  ],
                ),
              ],
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const T('Skip rest'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const T('End program'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ProgramSummaryScreen extends StatefulWidget {
  const ProgramSummaryScreen({
    super.key,
    required this.program,
    required this.results,
    required this.demo,
  });
  final Program program;
  final List<WorkoutResult> results;
  final bool demo;

  @override
  State<ProgramSummaryScreen> createState() => _ProgramSummaryScreenState();
}

class _ProgramSummaryScreenState extends State<ProgramSummaryScreen> {
  int _xp = 0;
  final _badges = <Badge>[];
  bool _saved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved) return;
    _saved = true;
    _save();
  }

  Future<void> _save() async {
    final services = Services.of(context);
    for (final r in widget.results) {
      final rewards = await saveWorkout(services, r, demo: widget.demo);
      if (rewards == null) continue;
      _xp += rewards.xpGained;
      _badges.addAll(rewards.newBadges);
    }
    if (!widget.demo) unawaited(services.replanReminders());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final results = widget.results;
    final reps = results.fold<int>(0, (s, r) => s + r.reps);
    final holdMs = results.fold<int>(0, (s, r) => s + r.holdMs);
    final kcal = results.fold<double>(0, (s, r) => s + r.calories);
    final ms = results.fold<int>(0, (s, r) => s + r.durationMs);
    final complete = results.length == widget.program.steps.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.program.title.toUpperCase()),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Luxe.gutter, 16, Luxe.gutter, 0),
            child: Text(
              complete ? t('Program\ncomplete.') : t('Well done.'),
              style: Luxe.display(52, height: 1.0),
            ),
          ),
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            child: Wrap(
              runSpacing: 22,
              children: [
                _Stat('$reps', t('Reps')),
                if (holdMs > 0) _Stat(formatClock(holdMs), t('Holds')),
                _Stat(kcal.round().toString(), t('Calories')),
                _Stat(formatClock(ms), t('Time')),
                if (_xp > 0) _Stat('+$_xp', 'XP'),
              ],
            ),
          ),
          if (_badges.isNotEmpty) ...[
            SectionTitle(t('New badges')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
              child: Text(
                _badges.map((b) => b.name).join('  ·  '),
                style: const TextStyle(color: Luxe.gold),
              ),
            ),
          ],
          SectionTitle(t('Movements')),
          for (final r in results)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Luxe.gutter,
                vertical: 10,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.info.name,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          r.plan.describe(r.info),
                          style: const TextStyle(
                            color: Luxe.stone,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    r.info.isTimed ? formatClock(r.holdMs) : '${r.reps}',
                    style: Luxe.display(26),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            child: FilledButton(
              onPressed: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
              child: const T('Done'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: 0.5,
    child: StatBlock(value: value, label: label, size: 32),
  );
}
