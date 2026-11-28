import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app.dart';
import '../pose/camera_pose_source.dart';
import '../pose/demo_pose_source.dart';
import '../pose/pose_source.dart';
import '../rust/api/types.dart';
import '../util/exercise_ui.dart';
import '../widgets/cue_banner.dart';
import '../widgets/rep_ring.dart';
import '../widgets/skeleton_painter.dart';
import '../workout/workout_controller.dart';
import 'summary_screen.dart';

/// Live workout: camera preview, skeleton overlay, rep counter and coach.
class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({
    super.key,
    required this.info,
    required this.target,
    required this.demo,
    required this.voiceEnabled,
    this.sourceOverride,
  });

  final ExerciseInfo info;
  final int target;
  final bool demo;
  final bool voiceEnabled;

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
    final controller = WorkoutController(
      info: widget.info,
      target: widget.target,
      source: source,
      voice: voice,
    );
    _controller = controller;
    unawaited(voice.init());
    unawaited(controller.start());
    unawaited(_setWakelock(true));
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
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final c = _controller;
    if (c == null || _finishing) return;
    setState(() => _finishing = true);
    final summary = c.finish();
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SummaryScreen(
          info: widget.info,
          summary: summary,
          target: widget.target,
          durationMs: c.elapsed.inMilliseconds,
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
            ],
          );
        },
      ),
    );
  }

  Widget _hud(BuildContext context, WorkoutController c) {
    final info = widget.info;
    final fb = c.feedback;
    final color = exerciseColor(info.kind);
    final timed = info.isTimed;
    final count = timed ? formatClock(c.holdMs) : '${c.reps}';
    final label = timed
        ? 'of ${formatClock(widget.target * 1000)}'
        : 'of ${widget.target}';
    final ring = timed
        ? (c.holdMs / (widget.target * 1000)).clamp(0.0, 1.0)
        : (fb?.progress ?? 0);

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              _RoundButton(
                icon: Icons.close,
                tooltip: 'End workout',
                onPressed: _finishing ? null : _finish,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        shadows: [Shadow(blurRadius: 6)],
                      ),
                    ),
                    if (_demo)
                      const Text(
                        'DEMO · synthetic athlete',
                        style: TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              _RoundButton(
                icon: c.voice.enabled ? Icons.volume_up : Icons.volume_off,
                tooltip: c.voice.enabled ? 'Mute coach' : 'Unmute coach',
                onPressed: () => setState(() {
                  c.voice.enabled = !c.voice.enabled;
                  if (!c.voice.enabled) unawaited(c.voice.stop());
                }),
              ),
              if (c.source.canSwitchCamera) ...[
                const SizedBox(width: 8),
                _RoundButton(
                  icon: Icons.cameraswitch_outlined,
                  tooltip: 'Switch camera',
                  onPressed: c.switchCamera,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          CueBanner(cue: c.cue, onDismiss: c.dismissCue),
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
          FilledButton.icon(
            onPressed: _finishing ? null : _finish,
            icon: const Icon(Icons.stop_rounded),
            label: const Text('Finish'),
            style: FilledButton.styleFrom(backgroundColor: color),
          ),
        ],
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
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            fb == null ? 'Starting…' : phaseLabel(fb.phase),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          if (rep != null) ...[
            Row(
              children: [
                Icon(
                  Icons.star_rounded,
                  color: qualityColor(rep.quality.toDouble()),
                  size: 18,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Rep ${rep.repNumber}: ${rep.quality}% form',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
            Text(
              'Tempo ${formatSeconds(rep.durationMs)}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ] else
            Text(
              controller.info.isTimed
                  ? 'Timer runs while your form is good'
                  : 'Reps appear here as you go',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          const SizedBox(height: 4),
          Text(
            'Time ${formatClock(controller.elapsed.inMilliseconds)}',
            style: const TextStyle(color: Colors.white54, fontSize: 12),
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
      TrackingState.noPerson => (Icons.person_search, 'Looking for you…'),
      TrackingState.partialBody => (
        Icons.zoom_out_map,
        'Step back so your whole body is visible',
      ),
      TrackingState.tracking => (Icons.check, 'Tracking'),
    };
    return Chip(
      avatar: Icon(icon, size: 18),
      label: Text(text),
      backgroundColor: Colors.black87,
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
        color: const Color(0xEE10351F),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF52C41A), width: 2),
      ),
      child: Column(
        children: [
          Text(
            timed ? 'Target time reached!' : 'Set complete!',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onContinue,
                  child: const Text('Keep going'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: onFinish,
                  child: const Text('See results'),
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
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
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
              color: Colors.white54,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 17),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
  }
}
