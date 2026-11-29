import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rust/api/types.dart';
import 'history_store.dart';
import '../l10n/i18n.dart';

/// "Crew" is the serverless side of the community. Friends swap short share
/// codes over any messenger (WhatsApp, SMS, AirDrop…) and everything else
/// (feed, leaderboard, challenges and duels) is worked out on the phone.
/// No account, no server, works offline.

/// Encodes payloads as `REPUP1.<base64url JSON>.<checksum>` so they survive
/// being pasted inside a chat message, and can be found again in any text.
class CrewCodec {
  static const prefix = 'REPUP1';
  static final _pattern = RegExp(r'REPUP1\.([A-Za-z0-9_-]+)\.([0-9a-f]{6})');

  static String encode(Map<String, Object?> payload) {
    final body = base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
    return '$prefix.$body.${_checksum(body)}';
  }

  /// Every valid payload found in [text], in order. Damaged or tampered
  /// codes are skipped.
  static List<Map<String, Object?>> decodeAll(String text) {
    final out = <Map<String, Object?>>[];
    for (final m in _pattern.allMatches(text)) {
      final body = m.group(1)!;
      if (_checksum(body) != m.group(2)) continue;
      try {
        final json = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(body))),
        );
        if (json is Map<String, Object?> && json['t'] is String) out.add(json);
      } catch (_) {}
    }
    return out;
  }

  static bool containsCode(String text) => decodeAll(text).isNotEmpty;

  /// FNV-1a, 24 bits: catches typos and truncation, not an integrity seal.
  static String _checksum(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return (h & 0xffffff).toRadixString(16).padLeft(6, '0');
  }
}

int _int(Object? v) => v is num ? v.toInt() : 0;
double _double(Object? v) => v is num ? v.toDouble() : 0;
String _str(Object? v, [String fallback = '']) => v is String ? v : fallback;
DateTime _time(Object? v) => DateTime.fromMillisecondsSinceEpoch(_int(v));
ExerciseKind? _exercise(Object? v) =>
    ExerciseKind.values.where((k) => k.name == v).firstOrNull;
String _clip(String s, int max) => s.length <= max ? s : s.substring(0, max);

/// A friend, as of the last card they shared.
class CrewMember {
  const CrewMember({
    required this.id,
    required this.name,
    this.level = 1,
    this.levelName = '',
    this.totalReps = 0,
    this.weekReps = 0,
    this.streakDays = 0,
    this.workouts = 0,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final int level;
  final String levelName;
  final int totalReps;
  final int weekReps;
  final int streakDays;
  final int workouts;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => {
    't': 'card',
    'id': id,
    'n': name,
    'lv': level,
    'ln': levelName,
    'tr': totalReps,
    'wr': weekReps,
    'st': streakDays,
    'w': workouts,
    'at': updatedAt.millisecondsSinceEpoch,
  };

  static CrewMember? fromJson(Map<String, Object?> j) {
    final id = _str(j['id']);
    if (id.isEmpty) return null;
    return CrewMember(
      id: id,
      name: _clip(_str(j['n'], 'Friend'), 40),
      level: max(1, _int(j['lv'])),
      levelName: _clip(_str(j['ln']), 30),
      totalReps: _int(j['tr']),
      weekReps: _int(j['wr']),
      streakDays: _int(j['st']),
      workouts: _int(j['w']),
      updatedAt: _time(j['at']),
    );
  }
}

/// A workout someone shared with the crew.
class CrewWorkout {
  const CrewWorkout({
    required this.memberId,
    required this.name,
    required this.exercise,
    required this.at,
    this.reps = 0,
    this.holdMs = 0,
    this.quality = 0,
    this.durationMs = 0,
    this.calories = 0,
    this.caption = '',
  });

  final String memberId;
  final String name;
  final ExerciseKind exercise;
  final DateTime at;
  final int reps;
  final int holdMs;
  final double quality;
  final int durationMs;
  final double calories;
  final String caption;

  String get key => '$memberId@${at.millisecondsSinceEpoch}';

  Map<String, Object?> toJson() => {
    't': 'workout',
    'id': memberId,
    'n': name,
    'e': exercise.name,
    'at': at.millisecondsSinceEpoch,
    'r': reps,
    'h': holdMs,
    'q': quality.round(),
    'd': durationMs,
    'k': calories.round(),
    if (caption.isNotEmpty) 'c': caption,
  };

  static CrewWorkout? fromJson(Map<String, Object?> j) {
    final exercise = _exercise(j['e']);
    final id = _str(j['id']);
    if (exercise == null || id.isEmpty) return null;
    return CrewWorkout(
      memberId: id,
      name: _clip(_str(j['n'], 'Friend'), 40),
      exercise: exercise,
      at: _time(j['at']),
      reps: _int(j['r']),
      holdMs: _int(j['h']),
      quality: _double(j['q']),
      durationMs: _int(j['d']),
      calories: _double(j['k']),
      caption: _clip(_str(j['c']), 280),
    );
  }
}

enum CrewChallengeKind { goal, duel }

/// What a challenge measures.
enum CrewMetric {
  /// Total reps in the window.
  reps,

  /// Total seconds held (planks, wall sits).
  holdSeconds,

  /// The best single set: reps, or seconds for timed holds. Used by duels.
  bestSet,
}

class CrewChallenge {
  const CrewChallenge({
    required this.id,
    required this.title,
    required this.kind,
    required this.metric,
    required this.start,
    required this.end,
    required this.creatorId,
    required this.creatorName,
    this.exercise,
    this.goal = 0,
  });

  final String id;
  final String title;
  final CrewChallengeKind kind;
  final CrewMetric metric;
  final DateTime start;
  final DateTime end;
  final String creatorId;
  final String creatorName;

  /// `null` counts every exercise.
  final ExerciseKind? exercise;

  /// Target for goal challenges (0 for duels).
  final int goal;

  bool isActive(DateTime now) => now.isBefore(end);

  Map<String, Object?> toJson() => {
    't': 'challenge',
    'cid': id,
    'ti': title,
    'kd': kind.name,
    'm': metric.name,
    's': start.millisecondsSinceEpoch,
    'en': end.millisecondsSinceEpoch,
    'id': creatorId,
    'n': creatorName,
    if (exercise != null) 'e': exercise!.name,
    'g': goal,
  };

  static CrewChallenge? fromJson(Map<String, Object?> j) {
    final id = _str(j['cid']);
    final kind = CrewChallengeKind.values
        .where((k) => k.name == j['kd'])
        .firstOrNull;
    final metric = CrewMetric.values.where((m) => m.name == j['m']).firstOrNull;
    final start = _time(j['s']);
    final end = _time(j['en']);
    if (id.isEmpty || kind == null || metric == null || !end.isAfter(start)) {
      return null;
    }
    return CrewChallenge(
      id: id,
      title: _clip(_str(j['ti'], 'Challenge'), 60),
      kind: kind,
      metric: metric,
      start: start,
      end: end,
      creatorId: _str(j['id']),
      creatorName: _clip(_str(j['n'], 'Friend'), 40),
      exercise: _exercise(j['e']),
      goal: max(0, _int(j['g'])),
    );
  }
}

/// Someone's progress in a challenge, sent back as a code.
class CrewResult {
  const CrewResult({
    required this.challengeId,
    required this.memberId,
    required this.name,
    required this.value,
    required this.at,
  });

  final String challengeId;
  final String memberId;
  final String name;
  final int value;
  final DateTime at;

  Map<String, Object?> toJson() => {
    't': 'result',
    'cid': challengeId,
    'id': memberId,
    'n': name,
    'v': value,
    'at': at.millisecondsSinceEpoch,
  };

  static CrewResult? fromJson(Map<String, Object?> j) {
    final cid = _str(j['cid']);
    final id = _str(j['id']);
    if (cid.isEmpty || id.isEmpty) return null;
    return CrewResult(
      challengeId: cid,
      memberId: id,
      name: _clip(_str(j['n'], 'Friend'), 40),
      value: max(0, _int(j['v'])),
      at: _time(j['at']),
    );
  }
}

/// One line of a challenge or crew leaderboard.
class CrewStanding {
  const CrewStanding({
    required this.memberId,
    required this.name,
    required this.value,
    required this.isMe,
    this.updatedAt,
  });
  final String memberId;
  final String name;
  final int value;
  final bool isMe;
  final DateTime? updatedAt;
}

/// What happened when a pasted text was imported.
class CrewImport {
  const CrewImport(this.messages);
  final List<String> messages;
  bool get isEmpty => messages.isEmpty;
}

/// Persists the crew as one JSON document.
abstract class CrewStore {
  Future<String?> read();
  Future<void> write(String json);
}

class PrefsCrewStore implements CrewStore {
  PrefsCrewStore({SharedPreferencesAsync? prefs}) : _prefsOverride = prefs;
  static const _key = 'crew_v1';
  final SharedPreferencesAsync? _prefsOverride;
  late final SharedPreferencesAsync _prefs =
      _prefsOverride ?? SharedPreferencesAsync();

  @override
  Future<String?> read() async {
    try {
      return await _prefs.getString(_key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String json) => _prefs.setString(_key, json);
}

class MemoryCrewStore implements CrewStore {
  MemoryCrewStore([this.data]);
  String? data;

  @override
  Future<String?> read() async => data;

  @override
  Future<void> write(String json) async => data = json;
}

/// Value of [challenge] for one person's [records].
int challengeValue(CrewChallenge challenge, Iterable<WorkoutRecord> records) {
  final counted = records.where(
    (r) =>
        !r.timestamp.isBefore(challenge.start) &&
        r.timestamp.isBefore(challenge.end) &&
        (challenge.exercise == null || r.exercise == challenge.exercise),
  );
  int setValue(WorkoutRecord r) =>
      r.holdMs > 0 && r.reps == 0 ? r.holdMs ~/ 1000 : r.reps;
  return switch (challenge.metric) {
    CrewMetric.reps => counted.fold(0, (s, r) => s + r.reps),
    CrewMetric.holdSeconds => counted.fold(0, (s, r) => s + r.holdMs ~/ 1000),
    CrewMetric.bestSet => counted.fold(0, (s, r) => max(s, setValue(r))),
  };
}

/// The local crew: friends, shared workouts, challenges and the queue of
/// community posts waiting for a connection.
class Crew extends ChangeNotifier {
  Crew(this._store, {Random? random}) : _random = random ?? Random.secure();

  final CrewStore _store;
  final Random _random;

  String _myId = '';
  final Map<String, CrewMember> _members = {};
  final Map<String, CrewWorkout> _feed = {};
  final Map<String, CrewChallenge> _challenges = {};

  /// challengeId → memberId → latest result.
  final Map<String, Map<String, CrewResult>> _results = {};

  /// memberId → last time we synced with them in person.
  final Map<String, DateTime> _metNearby = {};

  static const maxFeed = 150;

  /// A random id for this phone, so friends can tell people apart.
  String get myId => _myId;
  List<CrewMember> get members =>
      _members.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<CrewWorkout> get feed =>
      _feed.values.toList()..sort((a, b) => b.at.compareTo(a.at));

  /// Active challenges first (soonest ending), then finished ones.
  List<CrewChallenge> challenges({DateTime? now}) {
    final t = now ?? DateTime.now();
    return _challenges.values.toList()..sort((a, b) {
      final aa = a.isActive(t), ba = b.isActive(t);
      if (aa != ba) return aa ? -1 : 1;
      return aa ? a.end.compareTo(b.end) : b.end.compareTo(a.end);
    });
  }

  /// When we last synced with [memberId] in person, if ever.
  DateTime? lastMetNearby(String memberId) => _metNearby[memberId];

  Future<void> load() async {
    final raw = await _store.read();
    Map<String, Object?> data = {};
    try {
      final decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is Map<String, Object?>) data = decoded;
    } catch (_) {}
    _myId = _str(data['me']);
    if (_myId.isEmpty) _myId = _newId();
    _members.clear();
    _feed.clear();
    _challenges.clear();
    _results.clear();
    _metNearby.clear();
    for (final j in _maps(data['members'])) {
      final m = CrewMember.fromJson(j);
      if (m != null) _members[m.id] = m;
    }
    for (final j in _maps(data['feed'])) {
      final w = CrewWorkout.fromJson(j);
      if (w != null) _feed[w.key] = w;
    }
    for (final j in _maps(data['challenges'])) {
      final c = CrewChallenge.fromJson(j);
      if (c != null) _challenges[c.id] = c;
    }
    for (final j in _maps(data['results'])) {
      final r = CrewResult.fromJson(j);
      if (r != null) (_results[r.challengeId] ??= {})[r.memberId] = r;
    }
    final met = data['met'];
    if (met is Map) {
      for (final e in met.entries) {
        if (e.key is String && e.value is num) {
          _metNearby[e.key as String] = DateTime.fromMillisecondsSinceEpoch(
            (e.value as num).toInt(),
          );
        }
      }
    }
    if (raw == null) await _save();
    notifyListeners();
  }

  static Iterable<Map<String, Object?>> _maps(Object? v) =>
      v is List ? v.whereType<Map<String, Object?>>() : const [];

  String _newId() {
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    return List.generate(
      10,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
  }

  Future<void> _save() async {
    final feed = this.feed.take(maxFeed).toList();
    _feed
      ..clear()
      ..addEntries(feed.map((w) => MapEntry(w.key, w)));
    await _store.write(
      jsonEncode({
        'me': _myId,
        'members': [for (final m in _members.values) m.toJson()],
        'feed': [for (final w in feed) w.toJson()],
        'challenges': [for (final c in _challenges.values) c.toJson()],
        'results': [
          for (final byMember in _results.values)
            for (final r in byMember.values) r.toJson(),
        ],
        'met': {
          for (final e in _metNearby.entries)
            e.key: e.value.millisecondsSinceEpoch,
        },
      }),
    );
  }

  Future<void> _changed() async {
    await _save();
    notifyListeners();
  }

  // ── Sharing ────────────────────────────────────────────────────────────

  /// A code that adds you to a friend's crew, with a snapshot of your stats.
  String cardCode({
    required String name,
    ProgressReport? report,
    DateTime? now,
  }) {
    final week = report?.last7DaysReps.fold<int>(0, (s, r) => s + r) ?? 0;
    return CrewCodec.encode(
      CrewMember(
        id: _myId,
        name: name,
        level: report?.level ?? 1,
        levelName: report?.levelName ?? '',
        totalReps: report?.totalReps ?? 0,
        weekReps: week,
        streakDays: report?.currentStreakDays ?? 0,
        workouts: report?.totalWorkouts ?? 0,
        updatedAt: now ?? DateTime.now(),
      ).toJson(),
    );
  }

  /// Shares a finished workout: adds it to your own crew feed and returns the
  /// code for friends.
  Future<String> shareWorkout(
    WorkoutRecord record, {
    required String name,
    String caption = '',
  }) async {
    final w = CrewWorkout(
      memberId: _myId,
      name: name,
      exercise: record.exercise,
      at: record.timestamp,
      reps: record.reps,
      holdMs: record.holdMs,
      quality: record.averageQuality,
      durationMs: record.durationMs,
      calories: record.calories,
      caption: _clip(caption, 280),
    );
    _feed[w.key] = w;
    await _changed();
    return CrewCodec.encode(w.toJson());
  }

  Future<CrewChallenge> createChallenge({
    required String title,
    required CrewChallengeKind kind,
    required CrewMetric metric,
    required String creatorName,
    ExerciseKind? exercise,
    int goal = 0,
    Duration length = const Duration(days: 7),
    DateTime? now,
  }) async {
    final start = now ?? DateTime.now();
    final c = CrewChallenge(
      id: _newId(),
      title: _clip(
        title.trim().isEmpty ? t('Crew challenge') : title.trim(),
        60,
      ),
      kind: kind,
      metric: metric,
      start: start,
      end: start.add(length),
      creatorId: _myId,
      creatorName: creatorName,
      exercise: exercise,
      goal: goal,
    );
    _challenges[c.id] = c;
    await _changed();
    return c;
  }

  String inviteCode(CrewChallenge c) => CrewCodec.encode(c.toJson());

  /// Your progress in [c], to send back to the crew.
  String resultCode(
    CrewChallenge c, {
    required String name,
    required int value,
    DateTime? now,
  }) => CrewCodec.encode(
    CrewResult(
      challengeId: c.id,
      memberId: _myId,
      name: name,
      value: value,
      at: now ?? DateTime.now(),
    ).toJson(),
  );

  /// Imports every share code found in [text].
  Future<CrewImport> importText(String text) =>
      importPayloads(CrewCodec.decodeAll(text));

  /// Imports decoded payloads: from share codes, or from a phone nearby
  /// ([nearby] true), which also records when you met.
  Future<CrewImport> importPayloads(
    List<Map<String, Object?>> payloads, {
    bool nearby = false,
    DateTime? now,
  }) async {
    final messages = <String>[];
    for (final j in payloads) {
      switch (j['t']) {
        case 'card':
          final m = CrewMember.fromJson(j);
          if (m == null) break;
          if (m.id == _myId) {
            messages.add(t("That's your own code. Send it to a friend!"));
            break;
          }
          final old = _members[m.id];
          if (old == null || !m.updatedAt.isBefore(old.updatedAt)) {
            _members[m.id] = m;
          }
          if (nearby) _metNearby[m.id] = now ?? DateTime.now();
          messages.add(
            tf(
              old == null
                  ? t('{0} joined your crew')
                  : nearby
                  ? t('Synced with {0}')
                  : t("Updated {0}'s stats"),
              [m.name],
            ),
          );
        case 'workout':
          final w = CrewWorkout.fromJson(j);
          if (w == null) break;
          final isNew = !_feed.containsKey(w.key);
          _feed[w.key] = w;
          if (w.memberId != _myId && !_members.containsKey(w.memberId)) {
            _members[w.memberId] = CrewMember(
              id: w.memberId,
              name: w.name,
              updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
            );
          }
          messages.add(
            isNew
                ? tf("{0}'s workout added to your crew feed", [w.name])
                : t('You already have that workout'),
          );
        case 'challenge':
          final c = CrewChallenge.fromJson(j);
          if (c == null) break;
          final isNew = !_challenges.containsKey(c.id);
          _challenges[c.id] = c;
          if (c.creatorId != _myId && !_members.containsKey(c.creatorId)) {
            _members[c.creatorId] = CrewMember(
              id: c.creatorId,
              name: c.creatorName,
              updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
            );
          }
          messages.add(
            !isNew
                ? tf('You\'re already in "{0}"', [c.title])
                : c.kind == CrewChallengeKind.duel
                ? tf('{0} challenged you to a duel', [c.creatorName])
                : tf('Joined "{0}"', [c.title]),
          );
        case 'result':
          final r = CrewResult.fromJson(j);
          if (r == null || r.memberId == _myId) break;
          final c = _challenges[r.challengeId];
          if (c == null) {
            messages.add(
              tf(
                "That result is for a challenge you haven't joined. "
                'Ask {0} for the invite code first.',
                [r.name],
              ),
            );
            break;
          }
          final byMember = _results[r.challengeId] ??= {};
          final old = byMember[r.memberId];
          if (old == null || !r.at.isBefore(old.at)) byMember[r.memberId] = r;
          messages.add(tf('{0}: {1} in "{2}"', [r.name, r.value, c.title]));
      }
    }
    if (messages.isNotEmpty) await _changed();
    return CrewImport(messages);
  }

  /// What this phone shares with a friend's phone nearby: a fresh crew card,
  /// recent workouts (if [includeWorkouts]), the challenges you're in and your
  /// live score in each. Other people's data is never passed on.
  List<Map<String, Object?>> nearbyBundle({
    required String name,
    required List<WorkoutRecord> records,
    ProgressReport? report,
    bool includeWorkouts = true,
    DateTime? now,
  }) {
    final t = now ?? DateTime.now();
    final card = CrewCodec.decodeAll(
      cardCode(name: name, report: report, now: t),
    );
    final recent = !includeWorkouts
        ? const <WorkoutRecord>[]
        : (records.where((r) => t.difference(r.timestamp).inDays < 14).toList()
                ..sort((a, b) => b.timestamp.compareTo(a.timestamp)))
              .take(40);
    return [
      ...card,
      for (final r in recent)
        CrewWorkout(
          memberId: _myId,
          name: name,
          exercise: r.exercise,
          at: r.timestamp,
          reps: r.reps,
          holdMs: r.holdMs,
          quality: r.averageQuality,
          durationMs: r.durationMs,
          calories: r.calories,
        ).toJson(),
      for (final c in _challenges.values)
        if (c.isActive(t) || t.difference(c.end).inDays < 2) ...[
          c.toJson(),
          CrewResult(
            challengeId: c.id,
            memberId: _myId,
            name: name,
            value: challengeValue(c, records),
            at: t,
          ).toJson(),
        ],
    ];
  }

  /// Deletes the whole crew from this phone and starts a new identity.
  Future<void> erase() async {
    _members.clear();
    _feed.clear();
    _challenges.clear();
    _results.clear();
    _metNearby.clear();
    _myId = _newId();
    await _changed();
  }

  Future<void> removeMember(String id) async {
    _metNearby.remove(id);
    _members.remove(id);
    _feed.removeWhere((_, w) => w.memberId == id);
    for (final byMember in _results.values) {
      byMember.remove(id);
    }
    await _changed();
  }

  Future<void> removeChallenge(String id) async {
    _challenges.remove(id);
    _results.remove(id);
    await _changed();
  }

  // ── Standings ──────────────────────────────────────────────────────────

  /// Everyone in [c], best first. Your value comes live from [myRecords].
  List<CrewStanding> standings(
    CrewChallenge c, {
    required String myName,
    required Iterable<WorkoutRecord> myRecords,
  }) {
    final rows = [
      CrewStanding(
        memberId: _myId,
        name: myName,
        value: challengeValue(c, myRecords),
        isMe: true,
      ),
      for (final r in (_results[c.id] ?? const {}).values)
        CrewStanding(
          memberId: r.memberId,
          name: _members[r.memberId]?.name ?? r.name,
          value: r.value,
          isMe: false,
          updatedAt: r.at,
        ),
    ];
    // In a duel the opponent shows up even before they send a result.
    if (c.kind == CrewChallengeKind.duel &&
        c.creatorId != _myId &&
        rows.every((r) => r.memberId != c.creatorId)) {
      rows.add(
        CrewStanding(
          memberId: c.creatorId,
          name: c.creatorName,
          value: 0,
          isMe: false,
        ),
      );
    }
    return rows..sort((a, b) => b.value.compareTo(a.value));
  }

  /// Crew leaderboard from everyone's latest card plus your live stats.
  List<CrewStanding> leaderboard({
    required String myName,
    required int Function(CrewMember) metric,
    required int myValue,
  }) {
    final rows = [
      CrewStanding(memberId: _myId, name: myName, value: myValue, isMe: true),
      for (final m in _members.values)
        if (m.updatedAt.millisecondsSinceEpoch > 0)
          CrewStanding(
            memberId: m.id,
            name: m.name,
            value: metric(m),
            isMe: false,
            updatedAt: m.updatedAt,
          ),
    ];
    return rows..sort((a, b) => b.value.compareTo(a.value));
  }
}
