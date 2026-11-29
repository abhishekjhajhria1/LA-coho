import 'dart:math' as math;

import '../l10n/i18n.dart';

enum WellnessKind { hydrate, breather, easeOff }

/// A gentle prompt during a workout.
class WellnessPrompt {
  const WellnessPrompt(this.kind, this.message);
  final WellnessKind kind;
  final String message;
}

/// Watches a workout and suggests water, a breather or easing off at the
/// right moment, without interrupting a set:
///
/// * **Water** every ~10 minutes of activity (sooner when the effort is high),
///   delivered at a natural pause: rest between sets, the countdown, or once
///   the target is reached. In a long continuous set it waits a little longer,
///   then asks anyway.
/// * **Breather** when form fades within a set: the last four reps score 15+
///   points below the first four, or take 50% longer.
/// * **Ease off** when heart rate stays above 92% of maximum for 45 seconds.
class WellnessCoach {
  WellnessCoach({
    this.hydrateEvery = const Duration(minutes: 10),
    this.hydrateEveryHard = const Duration(minutes: 7),
    this.maxHr = 190,
  });

  final Duration hydrateEvery;
  final Duration hydrateEveryHard;
  final int maxHr;

  int _activeMs = 0;
  int _activeAtLastWater = 0;
  int? _lastTickMs;
  bool _hard = false;

  final _setQualities = <int>[];
  final _setDurations = <int>[];
  bool _breatherThisSet = false;

  int? _highHrSinceMs;
  int _lastEaseOffMs = -1 << 31;

  int get activeMs => _activeMs;

  /// A new set or round started.
  void newSet() {
    _setQualities.clear();
    _setDurations.clear();
    _breatherThisSet = false;
  }

  /// Records a completed rep; may suggest a breather.
  WellnessPrompt? onRep({required int quality, required int durationMs}) {
    _setQualities.add(quality);
    _setDurations.add(durationMs);
    if (_breatherThisSet || _setQualities.length < 8) return null;
    double avg(Iterable<int> v) => v.fold(0, (a, b) => a + b) / v.length;
    final firstQ = avg(_setQualities.take(4));
    final lastQ = avg(_setQualities.skip(_setQualities.length - 4));
    final firstT = avg(_setDurations.take(4));
    final lastT = avg(_setDurations.skip(_setDurations.length - 4));
    final formFading = firstQ - lastQ >= 15;
    final slowing = firstT > 0 && lastT >= firstT * 1.5;
    if (!formFading && !slowing) return null;
    _breatherThisSet = true;
    return WellnessPrompt(
      WellnessKind.breather,
      formFading
          ? t(
              'Your form is fading. Take a 30-second breather, then finish strong.',
            )
          : t(
              'Your reps are slowing down. Shake it out and take a few deep breaths.',
            ),
    );
  }

  /// Called on every frame with the workout clock.
  ///
  /// [active] is true while the user is exercising (not resting or counting
  /// down). [pause] is true at a natural break: rest, countdown, or done.
  WellnessPrompt? tick({
    required int nowMs,
    required bool active,
    required bool pause,
    int? bpm,
  }) {
    final last = _lastTickMs;
    _lastTickMs = nowMs;
    if (last != null && active) {
      _activeMs += math.max(0, math.min(nowMs - last, 1000));
    }

    // Heart rate: sustained very high effort.
    if (bpm != null && maxHr > 0) {
      final ratio = bpm / maxHr;
      _hard = ratio >= 0.8;
      if (ratio >= 0.92) {
        _highHrSinceMs ??= nowMs;
        if (nowMs - _highHrSinceMs! >= 45000 &&
            nowMs - _lastEaseOffMs >= 180000) {
          _lastEaseOffMs = nowMs;
          _highHrSinceMs = null;
          return WellnessPrompt(
            WellnessKind.easeOff,
            t(
              'Your heart rate is very high. Ease off and breathe slowly for a moment.',
            ),
          );
        }
      } else {
        _highHrSinceMs = null;
      }
    }

    // Water.
    final every = (_hard ? hydrateEveryHard : hydrateEvery).inMilliseconds;
    final since = _activeMs - _activeAtLastWater;
    final due = since >= every;
    final overdue = since >= every + 120000;
    if ((due && pause) || overdue) {
      _activeAtLastWater = _activeMs;
      return WellnessPrompt(
        WellnessKind.hydrate,
        _hard
            ? t('Good effort. Take a few sips of water.')
            : t('Time for a sip of water.'),
      );
    }
    return null;
  }
}

/// What to drink and eat after a workout.
class RecoveryAdvice {
  const RecoveryAdvice({
    required this.waterMl,
    required this.eatSoon,
    required this.headline,
    required this.detail,
  });

  final int waterMl;

  /// Worth a protein and carb meal or snack within the hour.
  final bool eatSoon;
  final String headline;
  final String detail;

  /// About 150 ml per 15 minutes, a little more for hard sessions, rounded to
  /// 50 ml; food when the session was long or burned a fair amount.
  static RecoveryAdvice forWorkout({
    required int durationMs,
    required double calories,
    double? averageBpm,
    int maxHr = 190,
  }) {
    final minutes = durationMs / 60000;
    final hard = averageBpm != null && maxHr > 0 && averageBpm / maxHr >= 0.75;
    var ml = (minutes / 15 * 150) + (hard ? 150 : 0);
    ml = math.max(150, (ml / 50).round() * 50.0);
    final eat = minutes >= 25 || calories >= 150;
    return RecoveryAdvice(
      waterMl: ml.round(),
      eatSoon: eat,
      headline: eat
          ? t('Refuel within the hour.')
          : t('A glass of water will do.'),
      detail: eat
          ? t(
              'Have a meal or snack with protein and carbohydrates, like eggs on toast, yoghurt with fruit, or dal and rice.',
            )
          : t(
              'This was a short session. Drink some water and carry on with your day.',
            ),
    );
  }
}
