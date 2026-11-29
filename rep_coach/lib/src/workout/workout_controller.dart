import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data' show Uint16List;

import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:material_ui/material_ui.dart';

import '../pose/pose_source.dart';
import '../rust/api/health.dart' as health;
import '../rust/api/session.dart';
import '../rust/api/types.dart';
import '../services/heart_rate.dart';
import '../services/profile_store.dart';
import '../l10n/i18n.dart';
import '../services/voice_coach.dart';
import '../services/wellness.dart';
import 'workout_plan.dart';

/// Everything a finished workout produced.
class WorkoutResult {
  const WorkoutResult({
    required this.info,
    required this.plan,
    required this.summary,
    required this.reps,
    required this.holdMs,
    required this.blockResults,
    required this.durationMs,
    required this.startedAt,
    required this.heartRate,
    required this.calories,
    required this.bestPose,
  });

  final ExerciseInfo info;
  final WorkoutPlan plan;
  final SessionSummary summary;

  /// Reps counted during work blocks.
  final int reps;
  final int holdMs;

  /// Reps (or hold ms for timed exercises) per set / round.
  final List<int> blockResults;
  final int durationMs;
  final DateTime startedAt;
  final HeartRateStats? heartRate;
  final double calories;

  /// The deepest frame of the best rep, for share-card skeleton art.
  final PoseFrame? bestPose;
}

/// Glue between a [PoseSource], the Rust [RepSession], the workout timeline
/// (countdown, sets, rest, AMRAP clock, Tabata rounds), heart rate and the
/// voice coach. Widgets listen to it.
class WorkoutController extends ChangeNotifier {
  WorkoutController({
    required this.info,
    required this.plan,
    required this.source,
    required this.voice,
    this.heartRate,
    this.profile = const UserProfile(),
    SessionConfig? config,
  }) : _session = RepSession(
         exercise: info.kind,
         config: config ?? defaultSessionConfig(),
       ),
       wellness = WellnessCoach(maxHr: profile.maxHr);

  final ExerciseInfo info;
  final WorkoutPlan plan;
  final PoseSource source;
  final VoiceCoach voice;
  final HeartRateMonitor? heartRate;
  final UserProfile profile;
  final RepSession _session;

  /// Suggests water, a breather or easing off at the right moment.
  final WellnessCoach wellness;

  /// The wellness prompt currently shown, if any.
  WellnessPrompt? wellnessPrompt;
  DateTime? _wellnessShownAt;
  static const wellnessDisplayTime = Duration(seconds: 6);

  StreamSubscription<PoseFrame>? _sub;
  bool _started = false;
  bool _disposed = false;
  final DateTime startedAt = DateTime.now();

  PoseFrame? frame;
  FrameFeedback? feedback;

  /// The cue currently shown in the banner.
  CoachCue? cue;
  DateTime? _cueShownAt;

  /// The last completed rep (for the "rep quality" flash).
  RepEvent? lastRep;
  static const cueDisplayTime = Duration(seconds: 3);

  // Timeline (driven by frame timestamps so it pauses with the camera).
  int? _t0;
  int _now = 0;
  WorkoutPhase phase = WorkoutPhase.countdown;
  int block = 0; // current set / round, 0-based
  int _phaseStart = 0;
  int _blockBaseline = 0;
  final List<int> blockResults = [];
  int _lastSpokenSecond = -1;
  int _lastHoldAnnounce = 0;

  /// Set when the plan finished on its own (AMRAP/Tabata time is up).
  bool autoFinished = false;

  /// The last set's target was reached (target mode).
  bool targetReached = false;

  // Heart rate.
  final List<int> _hrTimes = [];
  final List<int> _hrValues = [];
  int? get bpm => heartRate?.bpm;

  // Best rep pose capture.
  PoseFrame? _repPeakFrame;
  double _repPeakProgress = -1;
  PoseFrame? bestPose;
  int _bestPoseQuality = -1;

  int get totalReps => feedback?.reps ?? 0;
  int get holdMs => feedback?.holdMs ?? 0;
  int get _engineValue => info.isTimed ? holdMs : totalReps;
  String? get error => source.error;
  int get elapsedMs => _t0 == null ? 0 : _now - _t0!;

  /// Reps (or hold ms) in the current block.
  int get blockValue => phase == WorkoutPhase.work
      ? math.max(0, _engineValue - _blockBaseline)
      : (blockResults.isNotEmpty ? blockResults.last : 0);

  /// Work done in all blocks so far.
  int get workValue =>
      blockResults.fold(0, (a, b) => a + b) +
      (phase == WorkoutPhase.work ? blockValue : 0);

  /// Seconds left in the current timed phase, if any.
  int? get secondsLeft {
    final len = _phaseLengthMs;
    if (len == null) return null;
    return ((len - (_now - _phaseStart)) / 1000).ceil().clamp(0, 9999);
  }

  int? get _phaseLengthMs => switch ((phase, plan.mode)) {
    (WorkoutPhase.countdown, _) => plan.countdownSeconds * 1000,
    (WorkoutPhase.rest, WorkoutMode.tabata) => plan.roundRestSeconds * 1000,
    (WorkoutPhase.rest, _) => plan.restSeconds * 1000,
    (WorkoutPhase.work, WorkoutMode.amrap) => plan.timeCapSeconds * 1000,
    (WorkoutPhase.work, WorkoutMode.tabata) => plan.workSeconds * 1000,
    _ => null,
  };

  Future<void> start() async {
    if (_started) return;
    _started = true;
    heartRate?.addListener(_onHeartRate);
    await source.start();
    if (_disposed) return;
    _sub = source.frames.listen(_onFrame);
    notifyListeners();
  }

  void _onHeartRate() {
    final b = heartRate?.bpm;
    if (b == null || _t0 == null) return;
    _hrTimes.add(elapsedMs);
    _hrValues.add(b);
  }

  void _say(String text, [SpeechPriority p = SpeechPriority.high]) =>
      voice.say(text, priority: p);

  void _beginPhase(WorkoutPhase next) {
    phase = next;
    _phaseStart = _now;
    _lastSpokenSecond = -1;
    if (next == WorkoutPhase.work) {
      _blockBaseline = _engineValue;
      _lastHoldAnnounce = 0;
      wellness.newSet();
      _say(switch (plan.mode) {
        WorkoutMode.target when plan.sets > 1 => tf('Set {0}. Go!', [
          block + 1,
        ]),
        WorkoutMode.tabata when block > 0 => tf('Round {0}. Work!', [
          block + 1,
        ]),
        WorkoutMode.tabata => t('Work!'),
        _ => t('Go!'),
      });
    } else if (next == WorkoutPhase.rest) {
      _say(
        plan.mode == WorkoutMode.tabata
            ? t('Rest')
            : tf('Rest. Next set in {0} seconds', [plan.restSeconds]),
      );
    }
    heartRate?.setEffort(switch (next) {
      WorkoutPhase.work => 0.8,
      WorkoutPhase.rest => 0.35,
      _ => 0.15,
    });
  }

  void _endBlock() {
    blockResults.add(math.max(0, _engineValue - _blockBaseline));
    block++;
    if (block < plan.blocks) {
      _beginPhase(WorkoutPhase.rest);
      return;
    }
    phase = WorkoutPhase.done;
    _phaseStart = _now;
    heartRate?.setEffort(0.15);
    if (plan.mode == WorkoutMode.target) {
      targetReached = true;
      _say(
        plan.sets > 1
            ? t('All sets done. Great work!')
            : t('Set complete, great work!'),
      );
    } else {
      autoFinished = true;
      final total = blockResults.fold(0, (a, b) => a + b);
      _say(
        plan.mode == WorkoutMode.amrap
            ? tf('Time! {0} reps.', [total])
            : tf('Done! {0} reps in total.', [total]),
      );
    }
  }

  void _tickTimeline() {
    final len = _phaseLengthMs;
    final inPhase = _now - _phaseStart;
    if (len != null) {
      final left = ((len - inPhase) / 1000).ceil();
      final timedPhase =
          phase != WorkoutPhase.work || plan.mode != WorkoutMode.target;
      if (timedPhase && left != _lastSpokenSecond && left > 0) {
        _lastSpokenSecond = left;
        if (left <= 3) {
          _say('$left');
        } else if (phase == WorkoutPhase.work &&
            plan.mode == WorkoutMode.amrap &&
            left == 10) {
          _say(t('10 seconds left'));
        }
      }
    }
    switch (phase) {
      case WorkoutPhase.countdown:
      case WorkoutPhase.rest:
        if (len != null && inPhase >= len) _beginPhase(WorkoutPhase.work);
      case WorkoutPhase.work:
        if (plan.mode == WorkoutMode.target) {
          final goal = info.isTimed ? plan.target * 1000 : plan.target;
          if (blockValue >= goal) _endBlock();
        } else if (len != null && inPhase >= len) {
          _endBlock();
        }
      case WorkoutPhase.done:
        break;
    }
  }

  void _onFrame(PoseFrame f) {
    if (_disposed) return;
    final first = _t0 == null;
    _t0 ??= f.timestampMs;
    _now = f.timestampMs;
    if (first) {
      if (plan.countdownSeconds <= 0) {
        _beginPhase(WorkoutPhase.work);
      } else {
        phase = WorkoutPhase.countdown;
        _phaseStart = _now;
        heartRate?.setEffort(0.15);
      }
    }

    final landmarks = f.landmarks;
    final fb = landmarks == null
        ? _session.processEmptyFrame(timestampMs: f.timestampMs)
        : _session.processPose(
            landmarks: landmarks,
            timestampMs: f.timestampMs,
          );
    frame = f;
    feedback = fb;
    _trackBestPose(f, fb);

    final rep = fb.repEvent;
    if (rep != null) {
      lastRep = rep;
      if (phase == WorkoutPhase.work) {
        _announceRep(rep);
        _showWellness(
          wellness.onRep(quality: rep.quality, durationMs: rep.durationMs),
        );
      }
    }
    _showWellness(
      wellness.tick(
        nowMs: _now,
        active: phase == WorkoutPhase.work && !targetReached,
        pause: phase != WorkoutPhase.work || targetReached,
        bpm: bpm,
      ),
    );
    if (wellnessPrompt != null &&
        _wellnessShownAt != null &&
        DateTime.now().difference(_wellnessShownAt!) > wellnessDisplayTime) {
      wellnessPrompt = null;
    }
    for (final c in fb.cues) {
      cue = c;
      _cueShownAt = DateTime.now();
      _say(
        c.message,
        c.severity == CueSeverity.warning
            ? SpeechPriority.normal
            : SpeechPriority.low,
      );
    }
    if (cue != null &&
        _cueShownAt != null &&
        DateTime.now().difference(_cueShownAt!) > cueDisplayTime) {
      cue = null;
    }
    if (info.isTimed && phase == WorkoutPhase.work) _announceHold();
    _tickTimeline();
    notifyListeners();
  }

  void _trackBestPose(PoseFrame f, FrameFeedback fb) {
    final active = switch (fb.phase) {
      RepPhase.moving ||
      RepPhase.peak ||
      RepPhase.returning ||
      RepPhase.holding => true,
      _ => false,
    };
    if (active && f.landmarks != null && fb.progress > _repPeakProgress) {
      _repPeakProgress = fb.progress;
      _repPeakFrame = f;
    }
    final rep = fb.repEvent;
    if (rep != null) {
      if (rep.quality >= _bestPoseQuality && _repPeakFrame != null) {
        _bestPoseQuality = rep.quality;
        bestPose = _repPeakFrame;
      }
      _repPeakProgress = -1;
      _repPeakFrame = null;
    } else if (info.isTimed && fb.phase == RepPhase.holding) {
      bestPose = _repPeakFrame ?? bestPose;
    }
  }

  void _announceRep(RepEvent rep) {
    final n = blockValue;
    // Reaching the target is announced by _endBlock.
    if (plan.mode == WorkoutMode.target && n >= plan.target) return;
    final fast = rep.durationMs < 1200;
    if (n > 0 && (!fast || n % 5 == 0)) _say('$n');
  }

  void _announceHold() {
    final seconds = blockValue ~/ 1000;
    if (seconds > 0 && seconds % 10 == 0 && seconds != _lastHoldAnnounce) {
      _lastHoldAnnounce = seconds;
      if (plan.mode != WorkoutMode.target || seconds < plan.target) {
        _say(tf('{0} seconds', [seconds]));
      }
    }
  }

  void dismissCue() {
    cue = null;
    notifyListeners();
  }

  void _showWellness(WellnessPrompt? p) {
    if (p == null) return;
    wellnessPrompt = p;
    _wellnessShownAt = DateTime.now();
    _say(p.message, SpeechPriority.normal);
  }

  void dismissWellness() {
    wellnessPrompt = null;
    notifyListeners();
  }

  Future<void> pause() => source.pause();
  Future<void> resume() => source.resume();

  Future<void> switchCamera() async {
    await source.switchCamera();
    notifyListeners();
  }

  /// Stops analysis and returns the results.
  WorkoutResult finish() {
    unawaited(_sub?.cancel());
    _sub = null;
    heartRate?.removeListener(_onHeartRate);
    unawaited(voice.stop());
    if (phase == WorkoutPhase.work) {
      blockResults.add(math.max(0, _engineValue - _blockBaseline));
      phase = WorkoutPhase.done;
    }
    final summary = _session.summary();
    final hr = _hrValues.length >= 2
        ? health.analyzeHeartRate(
            timestampsMs: Int64List.fromList(_hrTimes),
            bpm: Uint16List.fromList(_hrValues),
            maxHr: profile.maxHr,
          )
        : null;
    final activeMs = math.max(
      summary.activeMs,
      elapsedMs - plan.countdownSeconds * 1000,
    );
    final calories = health.estimateCalories(
      input: CalorieInput(
        met: info.met,
        activeMs: math.max(0, activeMs),
        weightKg: profile.weightKg,
        age: profile.age,
        sex: profile.sex,
        averageBpm: hr?.averageBpm,
      ),
    );
    final work = blockResults.fold(0, (a, b) => a + b);
    return WorkoutResult(
      info: info,
      plan: plan,
      summary: summary,
      reps: info.isTimed ? 0 : work,
      holdMs: info.isTimed ? work : 0,
      blockResults: List.unmodifiable(blockResults),
      durationMs: elapsedMs,
      startedAt: startedAt,
      heartRate: hr,
      calories: calories,
      bestPose: bestPose,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    heartRate?.removeListener(_onHeartRate);
    unawaited(source.dispose());
    unawaited(voice.stop());
    _session.dispose();
    super.dispose();
  }
}
