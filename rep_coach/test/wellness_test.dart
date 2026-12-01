import 'package:flutter_test/flutter_test.dart';
import 'package:rep_coach/src/services/wellness.dart';

void main() {
  /// Ticks [coach] once a second from [fromS] to [toS] seconds.
  WellnessPrompt? run(
    WellnessCoach coach,
    int fromS,
    int toS, {
    bool active = true,
    bool pause = false,
    int? bpm,
  }) {
    WellnessPrompt? last;
    for (var s = fromS; s <= toS; s++) {
      last =
          coach.tick(nowMs: s * 1000, active: active, pause: pause, bpm: bpm) ??
          last;
    }
    return last;
  }

  group('water', () {
    test('waits for a pause once ten active minutes have passed', () {
      final coach = WellnessCoach();
      // Ten minutes of work: due, but mid-set, so nothing yet.
      expect(run(coach, 0, 600), isNull);
      // The rest between sets is the moment.
      final p = coach.tick(nowMs: 601000, active: false, pause: true);
      expect(p?.kind, WellnessKind.hydrate);
      expect(p?.message, 'Time for a sip of water.');
      // And not again straight away.
      expect(coach.tick(nowMs: 602000, active: false, pause: true), isNull);
    });

    test('asks anyway in a long continuous set', () {
      final coach = WellnessCoach();
      // Due at 10 min, overdue two minutes later even without a pause.
      expect(run(coach, 0, 719), isNull);
      expect(run(coach, 720, 722)?.kind, WellnessKind.hydrate);
    });

    test('rest time does not count as activity', () {
      final coach = WellnessCoach();
      expect(run(coach, 0, 900, active: false, pause: true), isNull);
      expect(coach.activeMs, 0);
    });

    test('comes sooner when the heart rate is high', () {
      final coach = WellnessCoach(maxHr: 200);
      // 165 bpm is 82% of max: hard, so every 7 minutes.
      expect(run(coach, 0, 420, bpm: 165), isNull);
      final p = coach.tick(nowMs: 421000, active: false, pause: true, bpm: 165);
      expect(p?.kind, WellnessKind.hydrate);
      expect(p?.message, 'Good effort. Take a few sips of water.');
    });
  });

  group('breather', () {
    test('when form fades within a set', () {
      final coach = WellnessCoach()..newSet();
      final qualities = [92, 90, 91, 89, 80, 74, 70, 68];
      WellnessPrompt? p;
      for (final q in qualities) {
        p = coach.onRep(quality: q, durationMs: 2000) ?? p;
      }
      expect(p?.kind, WellnessKind.breather);
      expect(p?.message, contains('form is fading'));
      // Once per set.
      expect(coach.onRep(quality: 60, durationMs: 2000), isNull);
      // A new set starts fresh.
      coach.newSet();
      expect(coach.onRep(quality: 90, durationMs: 2000), isNull);
    });

    test('when reps slow down', () {
      final coach = WellnessCoach()..newSet();
      WellnessPrompt? p;
      for (final ms in [2000, 2000, 2100, 1900, 2600, 3000, 3300, 3400]) {
        p = coach.onRep(quality: 90, durationMs: ms) ?? p;
      }
      expect(p?.kind, WellnessKind.breather);
      expect(p?.message, contains('slowing down'));
    });

    test('not for a steady set', () {
      final coach = WellnessCoach()..newSet();
      for (var i = 0; i < 20; i++) {
        expect(coach.onRep(quality: 88 + i % 3, durationMs: 2000), isNull);
      }
    });
  });

  group('ease off', () {
    test('after 45 seconds above 92% of max, then not for 3 minutes', () {
      final coach = WellnessCoach(maxHr: 200);
      // 186 bpm = 93%.
      expect(run(coach, 0, 44, bpm: 186), isNull);
      final p = coach.tick(nowMs: 45000, active: true, pause: false, bpm: 186);
      expect(p?.kind, WellnessKind.easeOff);
      final again = run(coach, 46, 200, bpm: 186);
      expect(again?.kind, isNot(WellnessKind.easeOff));
      expect(run(coach, 201, 240, bpm: 186)?.kind, WellnessKind.easeOff);
    });

    test('a dip below the line resets the clock', () {
      final coach = WellnessCoach(maxHr: 200);
      run(coach, 0, 30, bpm: 186);
      run(coach, 31, 32, bpm: 150);
      expect(run(coach, 33, 70, bpm: 186)?.kind, isNot(WellnessKind.easeOff));
    });
  });

  group('recovery advice', () {
    test('a short session: just water', () {
      final a = RecoveryAdvice.forWorkout(durationMs: 5 * 60000, calories: 30);
      expect(a.waterMl, 150);
      expect(a.eatSoon, isFalse);
      expect(a.headline, 'A glass of water will do.');
    });

    test('a long, hard session: more water and a meal', () {
      final a = RecoveryAdvice.forWorkout(
        durationMs: 45 * 60000,
        calories: 320,
        averageBpm: 160,
        maxHr: 190,
      );
      // 450 ml for 45 minutes plus 150 for the effort.
      expect(a.waterMl, 600);
      expect(a.eatSoon, isTrue);
      expect(a.headline, 'Refuel within the hour.');
      expect(a.detail, contains('protein'));
    });

    test('rounds to 50 ml', () {
      final a = RecoveryAdvice.forWorkout(durationMs: 22 * 60000, calories: 90);
      expect(a.waterMl % 50, 0);
      expect(a.waterMl, 200);
    });
  });
}
