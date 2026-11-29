import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../services/heart_rate.dart';
import '../services/permissions.dart';
import '../ui/permission_gate.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_plan.dart';
import 'workout_screen.dart';
import '../ui/luxe.dart';
import '../l10n/i18n.dart';

/// How-to guide, camera setup advice and workout configuration.
class ExerciseDetailScreen extends StatefulWidget {
  const ExerciseDetailScreen({super.key, required this.info});

  final ExerciseInfo info;

  @override
  State<ExerciseDetailScreen> createState() => _ExerciseDetailScreenState();
}

class _ExerciseDetailScreenState extends State<ExerciseDetailScreen> {
  late WorkoutPlan _plan = WorkoutPlan(target: widget.info.defaultTarget);
  late bool _voice = Services.of(context).user.profile.voiceCoach;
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

  Future<void> _start({required bool demo}) async {
    // Ask for the camera when it's needed, with a reason.
    if (!demo && !await ensurePermission(context, AppPermission.camera)) return;
    if (!mounted) return;
    await Navigator.of(context).push(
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
    Widget button(IconData icon, String tip, VoidCallback? onTap) => IconButton(
      tooltip: tip,
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      style: IconButton.styleFrom(
        side: const BorderSide(color: Luxe.line),
        foregroundColor: Luxe.ivory,
        disabledForegroundColor: Luxe.ash,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Eyebrow(label)),
          button(
            Icons.remove_rounded,
            tf('Decrease {0}', [label]),
            value - step >= min ? () => onChanged(value - step) : null,
          ),
          SizedBox(
            width: 92,
            child: Text(
              '$value$unit',
              key: valueKey,
              textAlign: TextAlign.center,
              style: Luxe.display(34).copyWith(fontFeatures: Luxe.tabular),
            ),
          ),
          button(
            Icons.add_rounded,
            tf('Increase {0}', [label]),
            value + step <= max ? () => onChanged(value + step) : null,
          ),
        ],
      ),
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
          Row(
            children: [
              for (final (mode, name) in [
                (WorkoutMode.target, t('Sets')),
                (WorkoutMode.amrap, t('AMRAP')),
                (WorkoutMode.tabata, t('Tabata')),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: LuxeChoice(
                    label: name,
                    selected: p.mode == mode,
                    onTap: () => setState(() => _plan = p.copyWith(mode: mode)),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 12),
        switch (p.mode) {
          WorkoutMode.target => Column(
            children: [
              _stepper(
                info.isTimed ? t('Hold') : t('Reps'),
                p.target,
                unit,
                _step,
                _step,
                300,
                (v) => setState(() => _plan = p.copyWith(target: v)),
                valueKey: const Key('target-value'),
              ),
              _stepper(
                t('Sets'),
                p.sets,
                '',
                1,
                1,
                10,
                (v) => setState(() => _plan = p.copyWith(sets: v)),
              ),
              if (p.sets > 1)
                _stepper(
                  t('Rest'),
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
              const T(
                'As many reps as possible in:',
                style: TextStyle(color: Luxe.stone),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in const [30, 60, 120, 180, 300])
                    LuxeChoice(
                      label: s < 60 ? '${s}s' : tf('{0} min', [s ~/ 60]),
                      selected: p.timeCapSeconds == s,
                      onTap: () =>
                          setState(() => _plan = p.copyWith(timeCapSeconds: s)),
                    ),
                ],
              ),
            ],
          ),
          WorkoutMode.tabata => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Eyebrow(t('Intervals')),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (w, r) in const [(20, 10), (30, 15), (40, 20)])
                    LuxeChoice(
                      label: tf('{0} on · {1} off', [w, r]),
                      selected: p.workSeconds == w && p.roundRestSeconds == r,
                      onTap: () => setState(
                        () => _plan = p.copyWith(
                          workSeconds: w,
                          roundRestSeconds: r,
                        ),
                      ),
                    ),
                ],
              ),
              _stepper(
                t('Rounds'),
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
        const SizedBox(height: 12),
        Text(
          p.describe(info),
          style: const TextStyle(color: Luxe.stone, fontSize: 13),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final services = Services.of(context);
    final hrConnected = services.heartRate.connection == HrConnection.connected;
    final s = _suggestion;

    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Luxe.gutter, 8, Luxe.gutter, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Emblem(exerciseIcon(info.kind), size: 56, color: Luxe.gold),
                const SizedBox(height: 22),
                Text(info.name, style: Luxe.display(48, height: 1.0)),
                const SizedBox(height: 12),
                Text(
                  info.tagline,
                  style: const TextStyle(
                    color: Luxe.stone,
                    fontSize: 16,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  info.muscles.join('  ·  ').toUpperCase(),
                  style: Luxe.eyebrow.copyWith(color: Luxe.ash, fontSize: 10),
                ),
              ],
            ),
          ),
          if (s != null &&
              s.target != _plan.target &&
              _plan.mode == WorkoutMode.target)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Luxe.gutter,
                24,
                Luxe.gutter,
                0,
              ),
              child: LuxeCard(
                borderColor: Luxe.goldDim,
                onTap: () =>
                    setState(() => _plan = _plan.copyWith(target: s.target)),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Eyebrow(t('Coach suggests'), color: Luxe.gold),
                          const SizedBox(height: 8),
                          Text(
                            tf(
                              info.isTimed ? t('{0} seconds') : t('{0} reps'),
                              [s.target],
                            ),
                            style: Luxe.display(26),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.reason,
                            style: const TextStyle(
                              color: Luxe.stone,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const T(
                      'Use',
                      style: TextStyle(
                        color: Luxe.gold,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SectionTitle(t('Your session')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            child: _planEditor(),
          ),
          const SizedBox(height: 8),
          LuxeRow(
            title: t('Voice coach'),
            subtitle: t('Counts reps and calls out form fixes'),
            trailing: Switch(
              value: _voice,
              onChanged: (v) => setState(() => _voice = v),
            ),
          ),
          LuxeRow(
            leading: hrConnected
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            title: hrConnected
                ? tf('Heart rate: {0}', [services.heartRate.deviceName])
                : t('No heart-rate sensor'),
            subtitle: hrConnected
                ? t('Live BPM, zones and accurate calories')
                : t('Pair a strap or watch under You for live BPM'),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (services.cameraAvailable) ...[
                  FilledButton(
                    onPressed: () => _start(demo: false),
                    child: const T('Start workout'),
                  ),
                  const SizedBox(height: 12),
                ],
                OutlinedButton(
                  onPressed: () => _start(demo: true),
                  child: const T('Watch a demo'),
                ),
              ],
            ),
          ),
          _Section(
            title: tf('Camera setup · {0}', [cameraViewLabel(info.cameraView)]),
            child: Text(
              info.cameraTip,
              style: const TextStyle(color: Luxe.stone, height: 1.5),
            ),
          ),
          _Section(
            title: t('How to do it'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, step) in info.steps.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 34,
                          child: Text(
                            '${i + 1}',
                            style: Luxe.display(24, color: Luxe.gold),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              step,
                              style: const TextStyle(height: 1.45),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _Section(
            title: t('Coach tips'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final tip in info.tips)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      tip,
                      style: const TextStyle(color: Luxe.stone, height: 1.45),
                    ),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(Luxe.gutter, 24, Luxe.gutter, 0),
            child: T(
              'Pose detection runs entirely on your phone. Nothing is recorded or uploaded.',
              style: TextStyle(color: Luxe.ash, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
          child: child,
        ),
      ],
    );
  }
}
