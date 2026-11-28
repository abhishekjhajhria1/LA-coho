import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../services/heart_rate.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_plan.dart';
import 'workout_screen.dart';

/// How-to guide, camera setup advice and workout configuration.
class ExerciseDetailScreen extends StatefulWidget {
  const ExerciseDetailScreen({super.key, required this.info});

  final ExerciseInfo info;

  @override
  State<ExerciseDetailScreen> createState() => _ExerciseDetailScreenState();
}

class _ExerciseDetailScreenState extends State<ExerciseDetailScreen> {
  late WorkoutPlan _plan = WorkoutPlan(target: widget.info.defaultTarget);
  bool _voice = true;
  TargetSuggestion? _suggestion;
  bool _suggestionLoaded = false;

  int get _step => widget.info.isTimed ? 5 : 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_suggestionLoaded) return;
    _suggestionLoaded = true;
    Services.of(context).progress.suggestion(widget.info.kind).then((s) {
      if (mounted) setState(() => _suggestion = s);
    });
  }

  void _start({required bool demo}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutScreen(
          info: widget.info,
          plan: _plan,
          demo: demo,
          voiceEnabled: _voice,
        ),
      ),
    );
  }

  Widget _stepper(
    String label,
    int value,
    String unit,
    int step,
    int min,
    int max,
    ValueChanged<int> onChanged, {
    Key? valueKey,
  }) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        IconButton.filledTonal(
          tooltip: 'Decrease $label',
          onPressed: value - step >= min ? () => onChanged(value - step) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 84,
          child: Text(
            '$value$unit',
            key: valueKey,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'Increase $label',
          onPressed: value + step <= max ? () => onChanged(value + step) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  Widget _planEditor() {
    final info = widget.info;
    final p = _plan;
    final unit = info.isTimed ? 's' : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!info.isTimed)
          SegmentedButton<WorkoutMode>(
            segments: const [
              ButtonSegment(
                value: WorkoutMode.target,
                label: Text('Sets'),
                icon: Icon(Icons.flag_outlined),
              ),
              ButtonSegment(
                value: WorkoutMode.amrap,
                label: Text('AMRAP'),
                icon: Icon(Icons.timer_outlined),
              ),
              ButtonSegment(
                value: WorkoutMode.tabata,
                label: Text('Tabata'),
                icon: Icon(Icons.repeat),
              ),
            ],
            selected: {p.mode},
            onSelectionChanged: (s) =>
                setState(() => _plan = p.copyWith(mode: s.first)),
          ),
        const SizedBox(height: 12),
        switch (p.mode) {
          WorkoutMode.target => Column(
            children: [
              _stepper(
                info.isTimed ? 'Hold' : 'Reps',
                p.target,
                unit,
                _step,
                _step,
                300,
                (v) => setState(() => _plan = p.copyWith(target: v)),
                valueKey: const Key('target-value'),
              ),
              _stepper(
                'Sets',
                p.sets,
                '',
                1,
                1,
                10,
                (v) => setState(() => _plan = p.copyWith(sets: v)),
              ),
              if (p.sets > 1)
                _stepper(
                  'Rest',
                  p.restSeconds,
                  's',
                  15,
                  15,
                  300,
                  (v) => setState(() => _plan = p.copyWith(restSeconds: v)),
                ),
            ],
          ),
          WorkoutMode.amrap => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('As many reps as possible in:'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final s in const [30, 60, 120, 180, 300])
                    ChoiceChip(
                      label: Text(s < 60 ? '${s}s' : '${s ~/ 60} min'),
                      selected: p.timeCapSeconds == s,
                      onSelected: (_) =>
                          setState(() => _plan = p.copyWith(timeCapSeconds: s)),
                    ),
                ],
              ),
            ],
          ),
          WorkoutMode.tabata => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Intervals'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final (w, r) in const [(20, 10), (30, 15), (40, 20)])
                    ChoiceChip(
                      label: Text('$w on / $r off'),
                      selected: p.workSeconds == w && p.roundRestSeconds == r,
                      onSelected: (_) => setState(
                        () => _plan = p.copyWith(
                          workSeconds: w,
                          roundRestSeconds: r,
                        ),
                      ),
                    ),
                ],
              ),
              _stepper(
                'Rounds',
                p.rounds,
                '',
                1,
                2,
                12,
                (v) => setState(() => _plan = p.copyWith(rounds: v)),
              ),
            ],
          ),
        },
        const SizedBox(height: 4),
        Text(
          p.describe(info),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white60),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final color = exerciseColor(info.kind);
    final theme = Theme.of(context);
    final services = Services.of(context);
    final hrConnected = services.heartRate.connection == HrConnection.connected;
    final s = _suggestion;

    return Scaffold(
      appBar: AppBar(title: Text(info.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: color.withValues(alpha: 0.18),
                child: Icon(exerciseIcon(info.kind), color: color, size: 34),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(info.tagline, style: theme.textTheme.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in info.muscles)
                Chip(
                  label: Text(m),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: color.withValues(alpha: 0.5)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (s != null &&
              s.target != _plan.target &&
              _plan.mode == WorkoutMode.target)
            _Section(
              icon: Icons.auto_graph,
              title:
                  'Coach suggests ${s.target}${info.isTimed ? ' s' : ' reps'}',
              color: color,
              child: Row(
                children: [
                  Expanded(child: Text(s.reason)),
                  TextButton(
                    onPressed: () => setState(
                      () => _plan = _plan.copyWith(target: s.target),
                    ),
                    child: const Text('Use'),
                  ),
                ],
              ),
            ),
          _Section(
            icon: Icons.videocam_outlined,
            title: 'Camera setup · ${cameraViewLabel(info.cameraView)}',
            color: color,
            child: Text(info.cameraTip),
          ),
          _Section(
            icon: Icons.format_list_numbered,
            title: 'How to do it',
            color: color,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, step) in info.steps.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: color,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(step)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _Section(
            icon: Icons.lightbulb_outline,
            title: 'Coach tips',
            color: color,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final tip in info.tips)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('•  $tip'),
                  ),
              ],
            ),
          ),
          _Section(
            icon: Icons.tune,
            title: 'Your workout',
            color: color,
            child: _planEditor(),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.record_voice_over_outlined),
            title: const Text('Voice coach'),
            subtitle: const Text('Counts reps and calls out form fixes'),
            value: _voice,
            onChanged: (v) => setState(() => _voice = v),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              hrConnected ? Icons.favorite : Icons.favorite_border,
              color: hrConnected ? Colors.redAccent : null,
            ),
            title: Text(
              hrConnected
                  ? 'Heart rate: ${services.heartRate.deviceName}'
                  : 'No heart-rate sensor',
            ),
            subtitle: Text(
              hrConnected
                  ? 'Live BPM, zones and accurate calories'
                  : 'Pair a chest strap or watch in Profile for live BPM',
            ),
          ),
          const SizedBox(height: 8),
          if (services.cameraAvailable)
            FilledButton.icon(
              onPressed: () => _start(demo: false),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start workout'),
              style: FilledButton.styleFrom(backgroundColor: color),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _start(demo: true),
            icon: const Icon(Icons.smart_toy_outlined),
            label: const Text('Watch a demo'),
          ),
          const SizedBox(height: 12),
          Text(
            'Pose detection runs entirely on your phone. No video is recorded or uploaded.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.white54),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.color,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF161C22),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
