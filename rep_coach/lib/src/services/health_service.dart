import 'dart:io';

import 'package:health/health.dart';

import '../rust/api/types.dart';

/// Today's numbers from Apple Health / Health Connect.
class HealthSnapshot {
  const HealthSnapshot({
    this.steps,
    this.restingHr,
    this.restingHrBaseline,
    this.hrvMs,
    this.hrvBaselineMs,
    this.sleepHours,
    this.activeEnergyKcal,
  });

  final int? steps;
  final double? restingHr;
  final double? restingHrBaseline;
  final double? hrvMs;
  final double? hrvBaselineMs;
  final double? sleepHours;
  final double? activeEnergyKcal;

  bool get isEmpty =>
      steps == null &&
      restingHr == null &&
      hrvMs == null &&
      sleepHours == null &&
      activeEnergyKcal == null;
}

/// Reads wellness data from, and saves workouts to, the platform health store.
abstract class HealthService {
  /// Asks for permission. Returns false if unavailable or declined.
  Future<bool> connect();
  Future<HealthSnapshot?> snapshot();
  Future<bool> saveWorkout({
    required ExerciseKind exercise,
    required String title,
    required DateTime start,
    required DateTime end,
    required int calories,
  });
}

class NoHealthService implements HealthService {
  const NoHealthService();
  @override
  Future<bool> connect() async => false;
  @override
  Future<HealthSnapshot?> snapshot() async => null;
  @override
  Future<bool> saveWorkout({
    required ExerciseKind exercise,
    required String title,
    required DateTime start,
    required DateTime end,
    required int calories,
  }) async => false;
}

/// Fixed numbers, for demos and tests.
class FakeHealthService implements HealthService {
  FakeHealthService(this.data);
  HealthSnapshot data;
  final saved = <String>[];

  @override
  Future<bool> connect() async => true;
  @override
  Future<HealthSnapshot?> snapshot() async => data;
  @override
  Future<bool> saveWorkout({
    required ExerciseKind exercise,
    required String title,
    required DateTime start,
    required DateTime end,
    required int calories,
  }) async {
    saved.add(title);
    return true;
  }
}

/// HealthKit (iOS) / Health Connect (Android) via the `health` plugin.
class PlatformHealthService implements HealthService {
  final Health _health = Health();
  bool _configured = false;

  static const _read = [
    HealthDataType.STEPS,
    HealthDataType.HEART_RATE,
    HealthDataType.RESTING_HEART_RATE,
    HealthDataType.HEART_RATE_VARIABILITY_SDNN,
    HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.ACTIVE_ENERGY_BURNED,
  ];

  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  List<HealthDataType> get _available =>
      _read.where(_health.isDataTypeAvailable).toList();

  @override
  Future<bool> connect() async {
    try {
      await _configure();
      // Workouts are written with their calories, which Health Connect
      // stores as a separate total-calories record.
      final writes = [
        HealthDataType.WORKOUT,
        if (_health.isDataTypeAvailable(HealthDataType.TOTAL_CALORIES_BURNED))
          HealthDataType.TOTAL_CALORIES_BURNED,
      ];
      final types = [..._available, ...writes];
      final access = [
        for (final t in types)
          t == HealthDataType.WORKOUT
              ? HealthDataAccess.READ_WRITE
              : writes.contains(t)
              ? HealthDataAccess.WRITE
              : HealthDataAccess.READ,
      ];
      return await _health.requestAuthorization(types, permissions: access);
    } catch (_) {
      return false;
    }
  }

  double? _avg(List<HealthDataPoint> points) {
    final values = points
        .map((p) => p.value)
        .whereType<NumericHealthValue>()
        .map((v) => v.numericValue.toDouble())
        .toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  Future<List<HealthDataPoint>> _read1(
    HealthDataType type,
    DateTime from,
    DateTime to,
  ) async {
    if (!_health.isDataTypeAvailable(type)) return const [];
    try {
      return await _health.getHealthDataFromTypes(
        types: [type],
        startTime: from,
        endTime: to,
      );
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<HealthSnapshot?> snapshot() async {
    try {
      await _configure();
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day);
      final monthAgo = now.subtract(const Duration(days: 30));
      final steps = await _health.getTotalStepsInInterval(midnight, now);

      final rhrToday = await _read1(
        HealthDataType.RESTING_HEART_RATE,
        now.subtract(const Duration(hours: 36)),
        now,
      );
      final rhrMonth = await _read1(
        HealthDataType.RESTING_HEART_RATE,
        monthAgo,
        now,
      );
      var hrvType = HealthDataType.HEART_RATE_VARIABILITY_SDNN;
      if (!_health.isDataTypeAvailable(hrvType)) {
        hrvType = HealthDataType.HEART_RATE_VARIABILITY_RMSSD;
      }
      final hrvToday = await _read1(
        hrvType,
        now.subtract(const Duration(hours: 36)),
        now,
      );
      final hrvMonth = await _read1(hrvType, monthAgo, now);
      final sleep = await _read1(
        HealthDataType.SLEEP_ASLEEP,
        midnight.subtract(const Duration(hours: 8)),
        now,
      );
      final sleepMinutes = sleep.fold<double>(
        0,
        (sum, p) => sum + p.dateTo.difference(p.dateFrom).inMinutes,
      );
      final energy = await _read1(
        HealthDataType.ACTIVE_ENERGY_BURNED,
        midnight,
        now,
      );
      final energyKcal = energy
          .map((p) => p.value)
          .whereType<NumericHealthValue>()
          .fold<double>(0, (s, v) => s + v.numericValue);

      return HealthSnapshot(
        steps: steps,
        restingHr: rhrToday.isEmpty
            ? null
            : _avg(rhrToday.sublist(rhrToday.length - 1)),
        restingHrBaseline: _avg(rhrMonth),
        hrvMs: hrvToday.isEmpty ? null : _avg(hrvToday),
        hrvBaselineMs: _avg(hrvMonth),
        sleepHours: sleepMinutes > 0 ? sleepMinutes / 60 : null,
        activeEnergyKcal: energy.isEmpty ? null : energyKcal,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> saveWorkout({
    required ExerciseKind exercise,
    required String title,
    required DateTime start,
    required DateTime end,
    required int calories,
  }) async {
    try {
      await _configure();
      final cardio = {
        ExerciseKind.jumpingJack,
        ExerciseKind.highKnees,
        ExerciseKind.burpee,
        ExerciseKind.mountainClimber,
      }.contains(exercise);
      return await _health.writeWorkoutData(
        // HIIT exists on both platforms; strength types differ per platform.
        activityType: cardio
            ? HealthWorkoutActivityType.HIGH_INTENSITY_INTERVAL_TRAINING
            : Platform.isIOS
            ? HealthWorkoutActivityType.FUNCTIONAL_STRENGTH_TRAINING
            : HealthWorkoutActivityType.STRENGTH_TRAINING,
        start: start,
        end: end.isAfter(start) ? end : start.add(const Duration(seconds: 1)),
        totalEnergyBurned: calories,
        title: title,
      );
    } catch (_) {
      return false;
    }
  }
}
