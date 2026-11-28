import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../pose/pose_source.dart';
import '../rust/api/session.dart';
import '../rust/api/types.dart';
import '../services/voice_coach.dart';

/// Glue between a [PoseSource], the Rust [RepSession] and the voice coach.
/// Widgets listen to it for the latest frame and feedback.
class WorkoutController extends ChangeNotifier {
  WorkoutController({
    required this.info,
    required this.target,
    required this.source,
    required this.voice,
    SessionConfig? config,
  }) : _session = RepSession(
         exercise: info.kind,
         config: config ?? defaultSessionConfig(),
       );

  final ExerciseInfo info;

  /// Reps per set, or seconds for timed exercises.
  final int target;
  final PoseSource source;
  final VoiceCoach voice;
  final RepSession _session;

  StreamSubscription<PoseFrame>? _sub;
  bool _started = false;
  bool _disposed = false;

  PoseFrame? frame;
  FrameFeedback? feedback;

  /// The cue currently shown in the banner.
  CoachCue? cue;
  DateTime? _cueShownAt;

  /// The last completed rep (for the "rep quality" flash).
  RepEvent? lastRep;
  bool targetReached = false;
  int _lastAnnouncedHoldSecond = 0;
  final _elapsed = Stopwatch();

  static const cueDisplayTime = Duration(seconds: 3);

  int get reps => feedback?.reps ?? 0;
  int get holdMs => feedback?.holdMs ?? 0;
  Duration get elapsed => _elapsed.elapsed;
  String? get error => source.error;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await source.start();
    if (_disposed) return;
    _sub = source.frames.listen(_onFrame);
    _elapsed.start();
    notifyListeners();
  }

  void _onFrame(PoseFrame f) {
    if (_disposed) return;
    final landmarks = f.landmarks;
    final fb = landmarks == null
        ? _session.processEmptyFrame(timestampMs: f.timestampMs)
        : _session.processPose(
            landmarks: landmarks,
            timestampMs: f.timestampMs,
          );
    frame = f;
    feedback = fb;

    final rep = fb.repEvent;
    if (rep != null) {
      lastRep = rep;
      _announceRep(rep);
    }
    for (final c in fb.cues) {
      cue = c;
      _cueShownAt = DateTime.now();
      voice.say(
        c.message,
        priority: c.severity == CueSeverity.warning
            ? SpeechPriority.normal
            : SpeechPriority.low,
      );
    }
    if (cue != null &&
        _cueShownAt != null &&
        DateTime.now().difference(_cueShownAt!) > cueDisplayTime) {
      cue = null;
    }
    if (info.isTimed) _announceHold(fb.holdMs);
    notifyListeners();
  }

  void _announceRep(RepEvent rep) {
    final n = rep.repNumber;
    if (!targetReached && n >= target) {
      targetReached = true;
      voice.say('$n. Set complete, great work!', priority: SpeechPriority.high);
      return;
    }
    // Fast movements (jumping jacks) only get every 5th rep announced.
    final fast = rep.durationMs < 1200;
    if (!fast || n % 5 == 0) {
      voice.say('$n', priority: SpeechPriority.high);
    }
  }

  void _announceHold(int holdMs) {
    final seconds = holdMs ~/ 1000;
    if (!targetReached && seconds >= target) {
      targetReached = true;
      _lastAnnouncedHoldSecond = seconds;
      voice.say(
        '$seconds seconds. Target reached, great work!',
        priority: SpeechPriority.high,
      );
      return;
    }
    if (seconds > 0 &&
        seconds % 10 == 0 &&
        seconds != _lastAnnouncedHoldSecond) {
      _lastAnnouncedHoldSecond = seconds;
      voice.say('$seconds seconds', priority: SpeechPriority.high);
    }
  }

  void dismissCue() {
    cue = null;
    notifyListeners();
  }

  Future<void> pause() => source.pause();
  Future<void> resume() => source.resume();

  Future<void> switchCamera() async {
    await source.switchCamera();
    notifyListeners();
  }

  /// Stops analysis and returns the session statistics.
  SessionSummary finish() {
    _elapsed.stop();
    unawaited(_sub?.cancel());
    _sub = null;
    unawaited(voice.stop());
    return _session.summary();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    unawaited(source.dispose());
    unawaited(voice.stop());
    _session.dispose();
    super.dispose();
  }
}
