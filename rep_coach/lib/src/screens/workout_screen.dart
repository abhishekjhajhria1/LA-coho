import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app.dart';
import '../pose/camera_pose_source.dart';
import '../pose/demo_pose_source.dart';
import '../pose/pose_source.dart';
import '../rust/api/health.dart';
import '../rust/api/types.dart';
import '../services/heart_rate.dart';
import '../services/wellness.dart';
import '../util/exercise_ui.dart';
import '../widgets/cue_banner.dart';
import '../widgets/rep_ring.dart';
import '../widgets/skeleton_painter.dart';
import '../workout/workout_controller.dart';
import '../workout/workout_plan.dart';
import 'summary_screen.dart';
import '../ui/luxe.dart';
import '../l10n/i18n.dart';

/// Live workout: camera preview, skeleton overlay, rep counter, timeline
/// (countdown, sets, rest, AMRAP clock, Tabata rounds), heart rate and coach.
class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({
    super.key,
    required this.info,
    required this.plan,
    required this.demo,
    required this.voiceEnabled,
    this.returnResult = false,
    this.programLabel,
    this.sourceOverride,
  });

  final ExerciseInfo info;
  final WorkoutPlan plan;
  final bool demo;
  final bool voiceEnabled;

  /// Pop with the [WorkoutResult] instead of showing the summary (programs).
  final bool returnResult;
  final String? programLabel;

  /// For tests: use this pose source instead of the camera / demo.
  final PoseSource? sourceOverride;

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen>
    with WidgetsBindingObserver {
  WorkoutController? _controller;
  bool _finishing = false;
  bool _celebrationDismissed = false;
  HeartRateMonitor? _demoHr;

  bool get _demo => widget.demo || !Services.of(context).cameraAvailable;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final services = Services.of(context);
    final voice = services.createVoice()..enabled = widget.voiceEnabled;
    final source =
        widget.sourceOverride ??
        (_demo ? DemoPoseSource(widget.info.kind) : CameraPoseSource());
    // Use the real sensor if one is paired; demos get a simulated heart.
    HeartRateMonitor? hr;
    if (services.heartRate.connection == HrConnection.connected) {
      hr = services.heartRate;
    } else if (_demo) {
      hr = services.demoHeartRate;
      _demoHr = hr;
      unawaited(hr.connect(hr.devices.first));
    }
    final controller = WorkoutController(
      info: widget.info,
      plan: widget.plan,
      source: source,
      voice: voice,
      heartRate: hr,
      profile: services.user.profile,
    );
    controller.addListener(_onUpdate);
    _controller = controller;
    unawaited(voice.init());
    unawaited(controller.start());
    unawaited(_setWakelock(true));
  }

  void _onUpdate() {
    final c = _controller;
    if (c != null && c.autoFinished && !_finishing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    }
  }

  Future<void> _setWakelock(bool on) async {
    try {
      await (on ? WakelockPlus.enable() : WakelockPlus.disable());
    } catch (_) {
      // Not available (e.g. in tests); the workout still works.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null) return;
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        unawaited(c.pause());
      case AppLifecycleState.resumed:
        unawaited(c.resume());
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_setWakelock(false));
    _controller?.removeListener(_onUpdate);
    _controller?.dispose();
    unawaited(_demoHr?.disconnect());
    super.dispose();
  }

  Future<void> _finish() async {
    final c = _controller;
    if (c == null || _finishing || !mounted) return;
    setState(() => _finishing = true);
    final result = c.finish();
    if (widget.returnResult) {
      Navigator.of(context).pop(result);
      return;
    }
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SummaryScreen(
          result: result,
          demo: _demo,
          voiceEnabled: widget.voiceEnabled,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller!;
    return Scaffold(
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          if (c.error != null) return _ErrorView(message: c.error!);
          return Stack(
            children: [
              Positioned.fill(
                child: c.source.buildPreview(
                  context,
                  CustomPaint(
                    painter: SkeletonPainter(
                      frame: c.frame,
                      issues: c.feedback?.activeIssues ?? const [],
                      accent: exerciseColor(widget.info.kind),
                    ),
                  ),
                ),
              ),
              SafeArea(child: _hud(context, c)),
              if (c.phase == WorkoutPhase.countdown && c.feedback != null)
                _BigOverlay(
                  title: t('GET READY'),
                  value: '${c.secondsLeft ?? ''}',
                  subtitle: widget.plan.describe(widget.info),
                ),
              if (c.phase == WorkoutPhase.rest)
                _BigOverlay(
                  title: t('REST'),
                  value: formatClock((c.secondsLeft ?? 0) * 1000),
                  subtitle: widget.plan.mode == WorkoutMode.tabata
                      ? tf('Next: round {0} of {1}', [
                          c.block + 1,
                          widget.plan.rounds,
                        ])
                      : tf('Next: set {0} of {1} · last set {2}', [
                          c.block + 1,
                          widget.plan.sets,
                          _value(c.blockResults.last),
                        ]),
                ),
            ],
          );
        },
      ),
    );
  }

  String _value(int v) =>
      widget.info.isTimed ? formatClock(v) : tf('{0} reps', [v]);

  Widget _hud(BuildContext context, WorkoutController c) {
    final info = widget.info;
    final plan = widget.plan;
    final fb = c.feedback;
    final color = exerciseColor(info.kind);
    final timed = info.isTimed;

    final (count, label, ring) = switch (plan.mode) {
      WorkoutMode.target => (
        timed ? formatClock(c.blockValue) : '${c.blockValue}',
        tf('of {0}', [timed ? formatClock(plan.target * 1000) : plan.target]),
        timed
            ? (c.blockValue / (plan.target * 1000)).clamp(0.0, 1.0)
            : (fb?.progress ?? 0.0),
      ),
      WorkoutMode.amrap => (
        '${c.workValue}',
        c.phase == WorkoutPhase.work
            ? tf('{0} left', [formatClock((c.secondsLeft ?? 0) * 1000)])
            : t('reps'),
        c.phase == WorkoutPhase.work
            ? 1 - ((c.secondsLeft ?? 0) / plan.timeCapSeconds).clamp(0.0, 1.0)
            : 0.0,
      ),
      WorkoutMode.tabata => (
        '${c.blockValue}',
        tf('round {0}/{1}', [(c.block + 1).clamp(1, plan.rounds), plan.rounds]),
        c.phase == WorkoutPhase.work
            ? 1 - ((c.secondsLeft ?? 0) / plan.workSeconds).clamp(0.0, 1.0)
            : 0.0,
      ),
    };

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              _RoundButton(
                icon: Icons.close_rounded,
                tooltip: t('End workout'),
                onPressed: _finishing ? null : _finish,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.name,
                      style: Luxe.display(26)
                          .copyWith(shadows: const [Shadow(blurRadius: 8)]),
                    ),
                    Text(
                      [
                        if (widget.programLabel != null) widget.programLabel!,
                        if (plan.mode == WorkoutMode.target && plan.sets > 1)
                          tf('Set {0} of {1}', [
                            (c.block + 1).clamp(1, plan.sets),
                            plan.sets,
                          ]),
                        if (_demo) t('DEMO'),
                      ].join(' · ').toUpperCase(),
                      style: Luxe.eyebrow.copyWith(
                        color: _demo ? Luxe.gold : Luxe.stone,
                        fontSize: 10,
                        shadows: const [Shadow(blurRadius: 6)],
                      ),
                    ),
                  ],
                ),
              ),
              if (c.bpm != null) ...[
                _HrPill(
                  bpm: c.bpm!,
                  maxHr: Services.of(context).user.profile.maxHr,
                ),
                const SizedBox(width: 8),
              ],
              _RoundButton(
                icon: c.voice.enabled
                    ? Icons.volume_up_outlined
                    : Icons.volume_off_outlined,
                tooltip: c.voice.enabled ? t('Mute coach') : t('Unmute coach'),
                onPressed: () => setState(() {
                  c.voice.enabled = !c.voice.enabled;
                  if (!c.voice.enabled) unawaited(c.voice.stop());
                }),
              ),
              if (c.source.canSwitchCamera) ...[
                const SizedBox(width: 8),
                _RoundButton(
                  icon: Icons.cameraswitch_outlined,
                  tooltip: t('Switch camera'),
                  onPressed: c.switchCamera,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          CueBanner(cue: c.cue, onDismiss: c.dismissCue),
          if (c.wellnessPrompt != null) ...[
            const SizedBox(height: 8),
            _WellnessBanner(
              prompt: c.wellnessPrompt!,
              onDismiss: c.dismissWellness,
            ),
          ],
          const SizedBox(height: 8),
          if (fb != null && fb.tracking != TrackingState.tracking)
            _StatusChip(tracking: fb.tracking),
          const Spacer(),
          if (c.targetReached && !_celebrationDismissed)
            _Celebration(
              timed: timed,
              onContinue: () => setState(() => _celebrationDismissed = true),
              onFinish: _finish,
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              RepRing(
                key: const Key('rep-ring'),
                value: count,
                label: label,
                progress: ring,
                color: color,
              ),
              const SizedBox(width: 12),
              Expanded(child: _LiveInfo(controller: c)),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _finishing ? null : _finish,
            child: Text(widget.returnResult ? t('Next') : t('Finish')),
          ),
        ],
      ),
    );
  }
}

class _HrPill extends StatelessWidget {
  const _HrPill({required this.bpm, required this.maxHr});
  final int bpm;
  final int maxHr;

  @override
  Widget build(BuildContext context) {
    final zone = heartRateZone(bpm: bpm, maxHr: maxHr);
    final color = hrZoneColors[(zone - 1).clamp(0, 4)];
    return Container(
      key: const Key('hr-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Luxe.ink.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: color.withValues(alpha: 0.8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite_rounded, color: color, size: 14),
          const SizedBox(width: 4),
          Text(
            '$bpm',
            style: const TextStyle(
              color: Luxe.ivory,
              fontWeight: FontWeight.w600,
              fontFeatures: Luxe.tabular,
            ),
          ),
          Text(
            ' Z$zone',
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _BigOverlay extends StatelessWidget {
  const _BigOverlay({
    required this.title,
    required this.value,
    required this.subtitle,
  });
  final String title;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: ColoredBox(
          color: Luxe.ink.withValues(alpha: 0.72),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Eyebrow(title, color: Luxe.gold),
                const SizedBox(height: 12),
                Text(
                  value,
                  style: Luxe.display(132).copyWith(fontFeatures: Luxe.tabular),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Luxe.stone),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveInfo extends StatelessWidget {
  const _LiveInfo({required this.controller});

  final WorkoutController controller;

  @override
  Widget build(BuildContext context) {
    final fb = controller.feedback;
    final rep = controller.lastRep;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Luxe.ink.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(Luxe.radiusSmall),
        border: Border.all(color: Luxe.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            fb == null ? t('Starting…') : phaseLabel(fb.phase),
            style: Luxe.display(20),
          ),
          const SizedBox(height: 6),
          if (rep != null) ...[
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: qualityColor(rep.quality.toDouble()),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    tf('Rep {0} · form {1}', [rep.repNumber, rep.quality]),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Luxe.stone),
                  ),
                ),
              ],
            ),
            Text(
              tf('↓ {0}  ↑ {1}  · {2}% range', [
                formatSeconds(rep.outMs),
                formatSeconds(rep.returnMs),
                rep.rangePct,
              ]),
              style: const TextStyle(color: Luxe.stone, fontSize: 12),
            ),
          ] else
            Text(
              controller.info.isTimed
                  ? t('Timer runs while your form is good')
                  : t('Reps appear here as you go'),
              style: const TextStyle(color: Luxe.stone, fontSize: 12),
            ),
          const SizedBox(height: 4),
          Text(
            tf('Time {0}', [formatClock(controller.elapsedMs)]),
            style: const TextStyle(color: Luxe.stone, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.tracking});

  final TrackingState tracking;

  @override
  Widget build(BuildContext context) {
    final (icon, text) = switch (tracking) {
      TrackingState.noPerson => (Icons.person_search, t('Looking for you…')),
      TrackingState.partialBody => (
        Icons.zoom_out_map,
        t('Step back so your whole body is visible'),
      ),
      TrackingState.tracking => (Icons.check, t('Tracking')),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Luxe.ink.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: Luxe.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Luxe.gold),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text, style: const TextStyle(color: Luxe.ivory)),
          ),
        ],
      ),
    );
  }
}

class _Celebration extends StatelessWidget {
  const _Celebration({
    required this.timed,
    required this.onContinue,
    required this.onFinish,
  });

  final bool timed;
  final VoidCallback onContinue;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Luxe.ink.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(Luxe.radius),
        border: Border.all(color: Luxe.goldDim),
      ),
      child: Column(
        children: [
          Eyebrow(t('Complete'), color: Luxe.gold),
          const SizedBox(height: 10),
          Text(
            timed ? t('Target time reached.') : t('Set complete.'),
            style: Luxe.display(30),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onContinue,
                  child: const T('Keep going'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: onFinish,
                  child: const T('See results'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton.filled(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        backgroundColor: Luxe.ink.withValues(alpha: 0.62),
        foregroundColor: Luxe.ivory,
        side: const BorderSide(color: Luxe.line),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.no_photography_outlined,
              size: 64,
              color: Luxe.stone,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Luxe.display(24, height: 1.2),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const T('Back'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WellnessBanner extends StatelessWidget {
  const _WellnessBanner({required this.prompt, required this.onDismiss});
  final WellnessPrompt prompt;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final icon = switch (prompt.kind) {
      WellnessKind.hydrate => Icons.water_drop_outlined,
      WellnessKind.breather => Icons.air_rounded,
      WellnessKind.easeOff => Icons.favorite_border_rounded,
    };
    return Semantics(
      liveRegion: true,
      child: GestureDetector(
        key: const Key('wellness-banner'),
        onTap: onDismiss,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: Luxe.ink.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: Luxe.goldDim),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Luxe.gold, size: 18),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  prompt.message,
                  style: const TextStyle(color: Luxe.ivory, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
