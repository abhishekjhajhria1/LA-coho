import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../rust/api/types.dart';
import 'profile_store.dart';

/// Reactions the server accepts.
const hypeEmojis = ['🔥', '💪', '👏', '🚀', '🏆', '😤'];

class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

int _int(Object? v) => v is num ? v.toInt() : 0;
double _double(Object? v) => v is num ? v.toDouble() : 0;
List<String> _strings(Object? v) =>
    v is List ? v.map((e) => '$e').toList() : const [];

ExerciseKind? exerciseFromApi(String name) =>
    ExerciseKind.values.where((k) => k.name == name).firstOrNull;

class UserSummary {
  const UserSummary({
    required this.username,
    required this.displayName,
    required this.avatarColor,
  });
  final String username;
  final String displayName;
  final int avatarColor;

  factory UserSummary.fromJson(Map<String, dynamic> j) => UserSummary(
    username: j['username'] as String? ?? '',
    displayName: j['display_name'] as String? ?? '',
    avatarColor: _int(j['avatar_color']),
  );
}

class ProfileStats {
  const ProfileStats({
    this.workouts = 0,
    this.totalReps = 0,
    this.totalHoldMs = 0,
    this.totalCalories = 0,
    this.weekReps = 0,
  });
  final int workouts;
  final int totalReps;
  final int totalHoldMs;
  final double totalCalories;
  final int weekReps;

  factory ProfileStats.fromJson(Map<String, dynamic> j) => ProfileStats(
    workouts: _int(j['workouts']),
    totalReps: _int(j['total_reps']),
    totalHoldMs: _int(j['total_hold_ms']),
    totalCalories: _double(j['total_calories']),
    weekReps: _int(j['week_reps']),
  );
}

class Profile {
  const Profile({
    required this.user,
    required this.bio,
    required this.followers,
    required this.following,
    required this.isFollowing,
    required this.isMe,
    required this.stats,
  });
  final UserSummary user;
  final String bio;
  final int followers;
  final int following;
  final bool isFollowing;
  final bool isMe;
  final ProfileStats stats;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    user: UserSummary.fromJson(j),
    bio: j['bio'] as String? ?? '',
    followers: _int(j['followers']),
    following: _int(j['following']),
    isFollowing: j['is_following'] == true,
    isMe: j['is_me'] == true,
    stats: ProfileStats.fromJson(
      (j['stats'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
  );
}

class Activity {
  const Activity({
    required this.id,
    required this.user,
    required this.exercise,
    required this.title,
    required this.caption,
    required this.reps,
    required this.holdMs,
    required this.durationMs,
    required this.averageQuality,
    required this.calories,
    required this.averageBpm,
    required this.maxBpm,
    required this.badges,
    required this.records,
    required this.repQualities,
    required this.hypeCount,
    required this.commentCount,
    required this.hypedByMe,
    required this.reactions,
    required this.createdAt,
  });

  final int id;
  final UserSummary user;
  final String exercise;
  final String title;
  final String caption;
  final int reps;
  final int holdMs;
  final int durationMs;
  final double averageQuality;
  final double calories;
  final double? averageBpm;
  final int? maxBpm;
  final List<String> badges;
  final List<String> records;
  final List<int> repQualities;
  final int hypeCount;
  final int commentCount;
  final bool hypedByMe;
  final List<String> reactions;
  final DateTime createdAt;

  ExerciseKind? get kind => exerciseFromApi(exercise);

  factory Activity.fromJson(Map<String, dynamic> j) => Activity(
    id: _int(j['id']),
    user: UserSummary.fromJson((j['user'] as Map).cast<String, dynamic>()),
    exercise: j['exercise'] as String? ?? '',
    title: j['title'] as String? ?? '',
    caption: j['caption'] as String? ?? '',
    reps: _int(j['reps']),
    holdMs: _int(j['hold_ms']),
    durationMs: _int(j['duration_ms']),
    averageQuality: _double(j['average_quality']),
    calories: _double(j['calories']),
    averageBpm: (j['average_bpm'] as num?)?.toDouble(),
    maxBpm: (j['max_bpm'] as num?)?.toInt(),
    badges: _strings(j['badges']),
    records: _strings(j['records']),
    repQualities: (j['rep_qualities'] as List? ?? const []).map(_int).toList(),
    hypeCount: _int(j['hype_count']),
    commentCount: _int(j['comment_count']),
    hypedByMe: j['hyped_by_me'] == true,
    reactions: _strings(j['reactions']),
    createdAt: DateTime.fromMillisecondsSinceEpoch(_int(j['created_at'])),
  );
}

class Comment {
  const Comment({
    required this.id,
    required this.user,
    required this.body,
    required this.createdAt,
    required this.mine,
  });
  final int id;
  final UserSummary user;
  final String body;
  final DateTime createdAt;
  final bool mine;

  factory Comment.fromJson(Map<String, dynamic> j) => Comment(
    id: _int(j['id']),
    user: UserSummary.fromJson((j['user'] as Map).cast<String, dynamic>()),
    body: j['body'] as String? ?? '',
    createdAt: DateTime.fromMillisecondsSinceEpoch(_int(j['created_at'])),
    mine: j['mine'] == true,
  );
}

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.user,
    required this.value,
    required this.isMe,
  });
  final int rank;
  final UserSummary user;
  final double value;
  final bool isMe;

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
    rank: _int(j['rank']),
    user: UserSummary.fromJson((j['user'] as Map).cast<String, dynamic>()),
    value: _double(j['value']),
    isMe: j['is_me'] == true,
  );
}

class Leaderboard {
  const Leaderboard({required this.entries, this.me});
  final List<LeaderboardEntry> entries;
  final LeaderboardEntry? me;

  factory Leaderboard.fromJson(Map<String, dynamic> j) => Leaderboard(
    entries: (j['entries'] as List? ?? const [])
        .map(
          (e) => LeaderboardEntry.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList(),
    me: j['me'] == null
        ? null
        : LeaderboardEntry.fromJson((j['me'] as Map).cast<String, dynamic>()),
  );
}

class Challenge {
  const Challenge({
    required this.id,
    required this.title,
    required this.description,
    required this.exercise,
    required this.metric,
    required this.goal,
    required this.endsAt,
    required this.members,
    required this.joined,
    required this.myProgress,
    required this.official,
    required this.creator,
  });
  final int id;
  final String title;
  final String description;
  final String? exercise;
  final String metric;
  final int goal;
  final DateTime endsAt;
  final int members;
  final bool joined;
  final int myProgress;
  final bool official;
  final String? creator;

  double get fraction => goal <= 0 ? 0 : (myProgress / goal).clamp(0.0, 1.0);

  String format(int value) => switch (metric) {
    'hold_ms' => '${(value / 60000).toStringAsFixed(1)} min',
    'workouts' => '$value workouts',
    _ => '$value reps',
  };

  factory Challenge.fromJson(Map<String, dynamic> j) => Challenge(
    id: _int(j['id']),
    title: j['title'] as String? ?? '',
    description: j['description'] as String? ?? '',
    exercise: j['exercise'] as String?,
    metric: j['metric'] as String? ?? 'reps',
    goal: _int(j['goal']),
    endsAt: DateTime.fromMillisecondsSinceEpoch(_int(j['ends_at'])),
    members: _int(j['members']),
    joined: j['joined'] == true,
    myProgress: _int(j['my_progress']),
    official: j['official'] == true,
    creator: j['creator'] as String?,
  );
}

class Duel {
  const Duel({
    required this.id,
    required this.exercise,
    required this.status,
    required this.challenger,
    required this.opponent,
    required this.challengerScore,
    required this.opponentScore,
    required this.endsAt,
    required this.winner,
    required this.youAreChallenger,
  });
  final int id;
  final String exercise;
  final String status;
  final UserSummary challenger;
  final UserSummary opponent;
  final int challengerScore;
  final int opponentScore;
  final DateTime endsAt;
  final String? winner;
  final bool youAreChallenger;

  UserSummary get you => youAreChallenger ? challenger : opponent;
  UserSummary get rival => youAreChallenger ? opponent : challenger;
  int get yourScore => youAreChallenger ? challengerScore : opponentScore;
  int get rivalScore => youAreChallenger ? opponentScore : challengerScore;

  factory Duel.fromJson(Map<String, dynamic> j) => Duel(
    id: _int(j['id']),
    exercise: j['exercise'] as String? ?? '',
    status: j['status'] as String? ?? 'pending',
    challenger: UserSummary.fromJson(
      (j['challenger'] as Map).cast<String, dynamic>(),
    ),
    opponent: UserSummary.fromJson(
      (j['opponent'] as Map).cast<String, dynamic>(),
    ),
    challengerScore: _int(j['challenger_score']),
    opponentScore: _int(j['opponent_score']),
    endsAt: DateTime.fromMillisecondsSinceEpoch(_int(j['ends_at'])),
    winner: j['winner'] as String?,
    youAreChallenger: j['you_are_challenger'] == true,
  );
}

/// A workout to publish to the feed.
class ActivityDraft {
  const ActivityDraft({
    required this.exercise,
    required this.title,
    this.caption = '',
    this.reps = 0,
    this.holdMs = 0,
    this.durationMs = 0,
    this.averageQuality = 0,
    this.calories = 0,
    this.averageBpm,
    this.maxBpm,
    this.badges = const [],
    this.records = const [],
    this.repQualities = const [],
  });
  final ExerciseKind exercise;
  final String title;
  final String caption;
  final int reps;
  final int holdMs;
  final int durationMs;
  final double averageQuality;
  final double calories;
  final double? averageBpm;
  final int? maxBpm;
  final List<String> badges;
  final List<String> records;
  final List<int> repQualities;

  Map<String, Object?> toJson() => {
    'exercise': exercise.name,
    'title': title,
    'caption': caption,
    'reps': reps,
    'hold_ms': holdMs,
    'duration_ms': durationMs,
    'average_quality': averageQuality,
    'calories': calories,
    'average_bpm': ?averageBpm,
    'max_bpm': ?maxBpm,
    'badges': badges,
    'records': records,
    'rep_qualities': repQualities,
  };

  /// Reads back [toJson] (drafts queued while offline).
  static ActivityDraft? fromJson(Map<String, Object?> j) {
    final exercise = ExerciseKind.values
        .where((k) => k.name == j['exercise'])
        .firstOrNull;
    if (exercise == null) return null;
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    double asDouble(Object? v) => v is num ? v.toDouble() : 0;
    List<T> asList<T>(Object? v) =>
        v is List ? v.whereType<T>().toList() : <T>[];
    return ActivityDraft(
      exercise: exercise,
      title: j['title'] as String? ?? '',
      caption: j['caption'] as String? ?? '',
      reps: asInt(j['reps']),
      holdMs: asInt(j['hold_ms']),
      durationMs: asInt(j['duration_ms']),
      averageQuality: asDouble(j['average_quality']),
      calories: asDouble(j['calories']),
      averageBpm: (j['average_bpm'] as num?)?.toDouble(),
      maxBpm: (j['max_bpm'] as num?)?.toInt(),
      badges: asList<String>(j['badges']),
      records: asList<String>(j['records']),
      repQualities: asList<num>(j['rep_qualities'])
          .map((q) => q.toInt())
          .toList(),
    );
  }
}

/// HTTP client for the RepUp community server (see `server/`).
class SocialApi {
  SocialApi({required String baseUrl, this.token, http.Client? client})
    : baseUrl = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl,
      _client = client ?? http.Client();

  final String baseUrl;
  String? token;
  final http.Client _client;
  static const _timeout = Duration(seconds: 15);

  Uri _uri(String path, [Map<String, String?> query = const {}]) {
    final q = {
      for (final e in query.entries)
        if (e.value != null) e.key: e.value!,
    };
    return Uri.parse('$baseUrl/api/v1$path')
        .replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String?> query = const {},
  }) async {
    final req = http.Request(method, _uri(path, query));
    req.headers['accept'] = 'application/json';
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response res;
    try {
      res = await http.Response.fromStream(
        await _client.send(req).timeout(_timeout),
      );
    } on TimeoutException {
      throw ApiException(0, 'The server took too long to answer.');
    } catch (_) {
      throw ApiException(0, "Can't reach the community server.");
    }
    final decoded = res.body.isEmpty
        ? null
        : jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode >= 400) {
      final msg = decoded is Map && decoded['error'] is String
          ? decoded['error'] as String
          : 'Request failed (${res.statusCode})';
      throw ApiException(res.statusCode, msg);
    }
    return decoded;
  }

  Map<String, dynamic> _map(Object? v) => (v as Map).cast<String, dynamic>();
  List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) f) =>
      (v as List).map((e) => f(_map(e))).toList();

  Future<(String, Profile)> register(
    String username,
    String displayName,
    String password,
  ) async {
    final r = _map(
      await _send(
        'POST',
        '/auth/register',
        body: {
          'username': username,
          'display_name': displayName,
          'password': password,
        },
      ),
    );
    return (r['token'] as String, Profile.fromJson(_map(r['user'])));
  }

  Future<(String, Profile)> login(String username, String password) async {
    final r = _map(
      await _send(
        'POST',
        '/auth/login',
        body: {'username': username, 'password': password},
      ),
    );
    return (r['token'] as String, Profile.fromJson(_map(r['user'])));
  }

  Future<void> logout() async => _send('POST', '/auth/logout', body: const {});

  Future<Profile> me() async =>
      Profile.fromJson(_map(await _send('GET', '/me')));

  Future<Profile> updateMe({String? displayName, String? bio}) async =>
      Profile.fromJson(
        _map(
          await _send(
            'PATCH',
            '/me',
            body: {'display_name': ?displayName, 'bio': ?bio},
          ),
        ),
      );

  Future<Profile> profile(String username) async => Profile.fromJson(
    _map(await _send('GET', '/users/${Uri.encodeComponent(username)}')),
  );

  Future<List<Activity>> userActivities(String username, {int? before}) async =>
      _list(
        await _send(
          'GET',
          '/users/${Uri.encodeComponent(username)}/activities',
          query: {'before': before?.toString()},
        ),
        Activity.fromJson,
      );

  Future<Profile> follow(String username, {bool follow = true}) async =>
      Profile.fromJson(
        _map(
          await _send(
            follow ? 'POST' : 'DELETE',
            '/users/${Uri.encodeComponent(username)}/follow',
          ),
        ),
      );

  Future<List<UserSummary>> search(String q) async => _list(
    await _send('GET', '/users/search', query: {'q': q}),
    UserSummary.fromJson,
  );

  Future<List<Activity>> feed({int? before}) async => _list(
    await _send('GET', '/feed', query: {'before': before?.toString()}),
    Activity.fromJson,
  );

  Future<Activity> post(ActivityDraft draft) async => Activity.fromJson(
    _map(await _send('POST', '/activities', body: draft.toJson())),
  );

  Future<Activity> activity(int id) async =>
      Activity.fromJson(_map(await _send('GET', '/activities/$id')));

  Future<void> deleteActivity(int id) async =>
      _send('DELETE', '/activities/$id');

  Future<Activity> hype(int id, {String emoji = '🔥'}) async =>
      Activity.fromJson(
        _map(
          await _send('POST', '/activities/$id/hype', body: {'emoji': emoji}),
        ),
      );

  Future<Activity> unhype(int id) async =>
      Activity.fromJson(_map(await _send('DELETE', '/activities/$id/hype')));

  Future<List<Comment>> comments(int id) async =>
      _list(await _send('GET', '/activities/$id/comments'), Comment.fromJson);

  Future<List<Comment>> addComment(int id, String body) async => _list(
    await _send('POST', '/activities/$id/comments', body: {'body': body}),
    Comment.fromJson,
  );

  Future<void> deleteComment(int id) async => _send('DELETE', '/comments/$id');

  Future<Leaderboard> leaderboard({
    ExerciseKind? exercise,
    String period = 'week',
    String metric = 'total',
    String scope = 'global',
  }) async => Leaderboard.fromJson(
    _map(
      await _send(
        'GET',
        '/leaderboard',
        query: {
          'exercise': exercise?.name,
          'period': period,
          'metric': metric,
          'scope': scope,
        },
      ),
    ),
  );

  Future<List<Challenge>> challenges() async =>
      _list(await _send('GET', '/challenges'), Challenge.fromJson);

  Future<Challenge> createChallenge({
    required String title,
    String description = '',
    ExerciseKind? exercise,
    required String metric,
    required int goal,
    required int days,
  }) async => Challenge.fromJson(
    _map(
      await _send(
        'POST',
        '/challenges',
        body: {
          'title': title,
          'description': description,
          'exercise': exercise?.name,
          'metric': metric,
          'goal': goal,
          'days': days,
        },
      ),
    ),
  );

  Future<Challenge> joinChallenge(int id) async => Challenge.fromJson(
    _map(await _send('POST', '/challenges/$id/join', body: const {})),
  );

  Future<List<LeaderboardEntry>> challengeLeaderboard(int id) async => _list(
    await _send('GET', '/challenges/$id/leaderboard'),
    LeaderboardEntry.fromJson,
  );

  Future<List<Duel>> duels() async =>
      _list(await _send('GET', '/duels'), Duel.fromJson);

  Future<Duel> createDuel({
    required String opponent,
    required ExerciseKind exercise,
    int hours = 24,
  }) async => Duel.fromJson(
    _map(
      await _send(
        'POST',
        '/duels',
        body: {'opponent': opponent, 'exercise': exercise.name, 'hours': hours},
      ),
    ),
  );

  Future<Duel> respondDuel(int id, {required bool accept}) async =>
      Duel.fromJson(
        _map(
          await _send(
            'POST',
            '/duels/$id/${accept ? 'accept' : 'decline'}',
            body: const {},
          ),
        ),
      );
}

/// The signed-in community account, persisted in the profile.
class SocialSession extends ChangeNotifier {
  SocialSession(this._store, {this.client});

  final ProfileStore _store;

  /// HTTP client override (tests).
  final http.Client? client;
  UserProfile _profile = const UserProfile();
  SocialApi? _api;
  Profile? me;

  UserProfile get profile => _profile;
  SocialApi? get api => _api;
  bool get signedIn => _api != null && _profile.signedIn;

  Future<void> load() async {
    _profile = await _store.load();
    _rebuild();
    notifyListeners();
  }

  void _rebuild() {
    _api = _profile.serverUrl.isEmpty
        ? null
        : SocialApi(
            baseUrl: _profile.serverUrl,
            token: _profile.authToken,
            client: client,
          );
  }

  Future<void> updateProfile(UserProfile profile) async {
    final serverChanged = profile.serverUrl != _profile.serverUrl;
    _profile = serverChanged
        ? profile.copyWith(authToken: () => null, username: () => null)
        : profile;
    await _store.save(_profile);
    if (serverChanged) me = null;
    _rebuild();
    notifyListeners();
  }

  Future<void> _signedIn(String token, Profile profile) async {
    me = profile;
    await updateProfile(
      _profile.copyWith(
        authToken: () => token,
        username: () => profile.user.username,
      ),
    );
  }

  Future<void> register(
    String serverUrl,
    String username,
    String displayName,
    String password,
  ) async {
    final api = SocialApi(baseUrl: serverUrl.trim(), client: client);
    final (token, profile) = await api.register(
      username.trim(),
      displayName.trim(),
      password,
    );
    await updateProfile(_profile.copyWith(serverUrl: api.baseUrl));
    await _signedIn(token, profile);
  }

  Future<void> login(String serverUrl, String username, String password) async {
    final api = SocialApi(baseUrl: serverUrl.trim(), client: client);
    final (token, profile) = await api.login(username.trim(), password);
    await updateProfile(_profile.copyWith(serverUrl: api.baseUrl));
    await _signedIn(token, profile);
  }

  Future<void> logout() async {
    try {
      await _api?.logout();
    } catch (_) {}
    me = null;
    await updateProfile(
      _profile.copyWith(authToken: () => null, username: () => null),
    );
  }

  Future<void> refreshMe() async {
    if (!signedIn) return;
    try {
      me = await _api!.me();
      notifyListeners();
    } on ApiException catch (e) {
      if (e.status == 401) await logout();
    }
  }

  @visibleForTesting
  set profileForTest(UserProfile p) => _profile = p;
}
