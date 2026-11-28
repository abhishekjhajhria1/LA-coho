import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Badge;

import '../app.dart';
import '../rust/api/exercises.dart';
import '../rust/api/types.dart';
import '../services/workout_saver.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_plan.dart';
import 'workout_screen.dart';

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
    final navigator = Navigator.of(context);
    final results = <WorkoutResult>[];
    for (final (i, step) in program.steps.indexed) {
      final info = exerciseInfo(kind: step.exercise);
      final result = await navigator.push<WorkoutResult>(
        MaterialPageRoute(
          builder: (_) => WorkoutScreen(
            info: info,
            plan: step.plan,
            demo: demo,
            voiceEnabled: true,
            returnResult: true,
            programLabel: '${program.name} · ${i + 1}/${program.steps.length}',
          ),
        ),
      );
      if (result == null) break;
      results.add(result);
      final last = i == program.steps.length - 1;
      if (!last && step.restAfter > 0) {
        final next = exerciseInfo(kind: program.steps[i + 1].exercise);
        final keepGoing = await navigator.push<bool>(
          MaterialPageRoute(
            builder: (_) => RestScreen(seconds: step.restAfter, next: next),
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
      appBar: AppBar(title: Text('${program.emoji} ${program.name}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(
            program.description,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            '${program.steps.length} exercises · about ${program.estimatedMinutes} minutes',
            style: const TextStyle(color: Colors.white60),
          ),
          const SizedBox(height: 16),
          for (final (i, step) in program.steps.indexed) ...[
            _StepTile(index: i, step: step),
            if (step.restAfter > 0 && i < program.steps.length - 1)
              Padding(
                padding: const EdgeInsets.only(left: 28, top: 2, bottom: 2),
                child: Text(
                  'Rest ${step.restAfter}s',
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ),
          ],
          const SizedBox(height: 20),
          if (cameraAvailable)
            FilledButton.icon(
              onPressed: () => _run(context, demo: false),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start program'),
              style: FilledButton.styleFrom(backgroundColor: program.color),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _run(context, demo: true),
            icon: const Icon(Icons.smart_toy_outlined),
            label: const Text('Watch a demo'),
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
    final color = exerciseColor(step.exercise);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.2),
        child: Icon(exerciseIcon(step.exercise), color: color),
      ),
      title: Text('${index + 1}. ${info.name}'),
      subtitle: Text(step.plan.describe(info)),
    );
  }
}

/// Countdown between program steps.
class RestScreen extends StatefulWidget {
  const RestScreen({super.key, required this.seconds, required this.next});
  final int seconds;
  final ExerciseInfo next;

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
    final color = exerciseColor(widget.next.kind);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              const Text(
                'REST',
                style: TextStyle(letterSpacing: 4, color: Colors.white60),
              ),
              Text(
                formatClock(_left * 1000),
                style: const TextStyle(
                  fontSize: 96,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 24),
              Text('Next up', style: TextStyle(color: color)),
              Text(
                widget.next.name,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.next.cameraTip,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(backgroundColor: color),
                child: const Text('Skip rest'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('End program'),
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
        title: Text(widget.program.name),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(
            complete
                ? 'Program complete! ${widget.program.emoji}'
                : 'Nice effort!',
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _Stat('$reps', 'reps'),
              if (holdMs > 0) _Stat(formatClock(holdMs), 'holds'),
              _Stat(kcal.round().toString(), 'kcal'),
              _Stat(formatClock(ms), 'time'),
              if (_xp > 0) _Stat('+$_xp', 'XP'),
            ],
          ),
          if (_badges.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'New badges: ${_badges.map((b) => b.name).join(', ')}',
              style: const TextStyle(
                color: Color(0xFFFFC53D),
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 16),
          for (final r in results)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                exerciseIcon(r.info.kind),
                color: exerciseColor(r.info.kind),
              ),
              title: Text(r.info.name),
              subtitle: Text(r.plan.describe(r.info)),
              trailing: Text(
                r.info.isTimed ? formatClock(r.holdMs) : '${r.reps} reps',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
            style: FilledButton.styleFrom(
              backgroundColor: widget.program.color,
            ),
            child: const Text('Done'),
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
  Widget build(BuildContext context) => Container(
    width: 100,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFF161C22),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        ),
      ],
    ),
  );
}
