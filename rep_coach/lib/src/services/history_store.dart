import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../rust/api/types.dart';

/// One completed workout, persisted locally.
class WorkoutRecord {
  const WorkoutRecord({
    required this.exercise,
    required this.timestamp,
    required this.reps,
    required this.holdMs,
    required this.averageQuality,
    required this.durationMs,
    required this.target,
    this.calories = 0,
    this.averageBpm,
    this.maxBpm,
    this.mode = 'target',
  });

  final ExerciseKind exercise;
  final DateTime timestamp;
  final int reps;
  final int holdMs;
  final double averageQuality;
  final int durationMs;
  final int target;
  final double calories;
  final double? averageBpm;
  final int? maxBpm;

  /// Workout mode label (`target`, `amrap`, `tabata`).
  final String mode;

  Map<String, Object?> toJson() => {
    'exercise': exercise.name,
    'timestamp': timestamp.toIso8601String(),
    'reps': reps,
    'holdMs': holdMs,
    'averageQuality': averageQuality,
    'durationMs': durationMs,
    'target': target,
    'calories': calories,
    'averageBpm': averageBpm,
    'maxBpm': maxBpm,
    'mode': mode,
  };

  /// Returns `null` for malformed or unknown entries instead of throwing.
  static WorkoutRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ExerciseKind.values
        .where((k) => k.name == json['exercise'])
        .firstOrNull;
    final ts = DateTime.tryParse('${json['timestamp']}');
    if (kind == null || ts == null) return null;
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    return WorkoutRecord(
      exercise: kind,
      timestamp: ts,
      reps: asInt(json['reps']),
      holdMs: asInt(json['holdMs']),
      averageQuality: (json['averageQuality'] as num?)?.toDouble() ?? 0,
      durationMs: asInt(json['durationMs']),
      target: asInt(json['target']),
      calories: (json['calories'] as num?)?.toDouble() ?? 0,
      averageBpm: (json['averageBpm'] as num?)?.toDouble(),
      maxBpm: (json['maxBpm'] as num?)?.toInt(),
      mode: json['mode'] as String? ?? 'target',
    );
  }
}

/// Persists completed workouts.
abstract class HistoryStore {
  /// Newest first.
  Future<List<WorkoutRecord>> load();
  Future<void> add(WorkoutRecord record);
  Future<void> clear();
}

/// Stores workout history as JSON in shared preferences.
class PrefsHistoryStore implements HistoryStore {
  PrefsHistoryStore({SharedPreferencesAsync? prefs}) : _prefsOverride = prefs;

  static const _key = 'workout_history_v1';
  static const maxRecords = 200;

  final SharedPreferencesAsync? _prefsOverride;
  late final SharedPreferencesAsync _prefs =
      _prefsOverride ?? SharedPreferencesAsync();

  @override
  Future<List<WorkoutRecord>> load() async {
    try {
      final raw = await _prefs.getString(_key);
      if (raw == null) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.map(WorkoutRecord.fromJson).nonNulls.toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> add(WorkoutRecord record) async {
    final records = [record, ...await load()].take(maxRecords).toList();
    await _prefs.setString(
      _key,
      jsonEncode(records.map((r) => r.toJson()).toList()),
    );
  }

  @override
  Future<void> clear() => _prefs.remove(_key);
}

/// In-memory store for tests and previews.
class MemoryHistoryStore implements HistoryStore {
  MemoryHistoryStore([List<WorkoutRecord>? initial]) : _records = [...?initial];

  final List<WorkoutRecord> _records;

  @override
  Future<List<WorkoutRecord>> load() async =>
      [..._records]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  @override
  Future<void> add(WorkoutRecord record) async => _records.add(record);

  @override
  Future<void> clear() async => _records.clear();
}
