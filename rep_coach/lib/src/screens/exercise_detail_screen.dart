import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../util/exercise_ui.dart';
import 'workout_screen.dart';

/// How-to guide, camera setup advice and set configuration.
class ExerciseDetailScreen extends StatefulWidget {
  const ExerciseDetailScreen({super.key, required this.info});

  final ExerciseInfo info;

  @override
  State<ExerciseDetailScreen> createState() => _ExerciseDetailScreenState();
}

class _ExerciseDetailScreenState extends State<ExerciseDetailScreen> {
  late int _target = widget.info.defaultTarget;
  bool _voice = true;

  int get _step => widget.info.isTimed ? 5 : 1;

  void _start({required bool demo}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutScreen(
          info: widget.info,
          target: _target,
          demo: demo,
          voiceEnabled: _voice,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final color = exerciseColor(info.kind);
    final theme = Theme.of(context);
    final cameraAvailable = Services.of(context).cameraAvailable;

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
            icon: Icons.flag_outlined,
            title: info.isTimed ? 'Hold target' : 'Reps per set',
            color: color,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Decrease',
                  onPressed: _target > _step
                      ? () => setState(() => _target -= _step)
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 120,
                  child: Text(
                    info.isTimed ? '$_target s' : '$_target',
                    key: const Key('target-value'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Increase',
                  onPressed: _target < 300
                      ? () => setState(() => _target += _step)
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.record_voice_over_outlined),
            title: const Text('Voice coach'),
            subtitle: const Text('Counts reps and calls out form fixes'),
            value: _voice,
            onChanged: (v) => setState(() => _voice = v),
          ),
          const SizedBox(height: 8),
          if (cameraAvailable)
            FilledButton.icon(
              onPressed: () => _start(demo: false),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start workout'),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _start(demo: true),
            icon: const Icon(Icons.smart_toy_outlined),
            label: const Text('Watch a demo'),
          ),
          const SizedBox(height: 12),
          Text(
            'Pose detection runs entirely on your phone. No video is recorded '
            'or uploaded.',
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
