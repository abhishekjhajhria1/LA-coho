import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/social_api.dart';
import 'package:rep_coach/src/services/voice_coach.dart';

import 'test_helpers.dart';

/// A tiny in-memory stand-in for the Rust community server.
class FakeServer {
  final requests = <String>[];
  var hypes = 0;
  var hypedByMe = false;
  var joined = false;
  String? token;

  Map<String, Object?> user(String name) => {
    'username': name,
    'display_name': name.toUpperCase(),
    'avatar_color': 3,
  };

  Map<String, Object?> profile(String name) => {
    ...user(name),
    'bio': '',
    'created_at': 0,
    'followers': 1,
    'following': 2,
    'is_following': false,
    'is_me': true,
    'stats': {
      'workouts': 3,
      'total_reps': 42,
      'total_hold_ms': 0,
      'total_calories': 10.5,
      'week_reps': 12,
    },
  };

  Map<String, Object?> activity() => {
    'id': 7,
    'user': user('bob'),
    'exercise': 'pushUp',
    'title': 'Push-up · 3 × 10 reps',
    'caption': 'New PR!',
    'reps': 30,
    'hold_ms': 0,
    'duration_ms': 90000,
    'average_quality': 92.0,
    'calories': 14.0,
    'average_bpm': 131.0,
    'max_bpm': 160,
    'badges': ['Half Century'],
    'records': ['Most Push-up reps: 30'],
    'rep_qualities': [90, 95, 88],
    'hype_count': hypes,
    'comment_count': 1,
    'hyped_by_me': hypedByMe,
    'reactions': hypes > 0 ? ['🔥'] : [],
    'created_at': DateTime.now().millisecondsSinceEpoch,
  };

  Map<String, Object?> challenge() => {
    'id': 1,
    'title': '500 Squat Week',
    'description': 'Squat 500 times before Sunday night.',
    'exercise': 'squat',
    'metric': 'reps',
    'goal': 500,
    'starts_at': 0,
    'ends_at': DateTime.now()
        .add(const Duration(days: 3))
        .millisecondsSinceEpoch,
    'members': joined ? 5 : 4,
    'joined': joined,
    'my_progress': joined ? 120 : 0,
    'official': true,
    'creator': null,
  };

  late final client = MockClient((req) async {
    final path = req.url.path.replaceFirst('/api/v1', '');
    requests.add('${req.method} $path');
    http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final authed =
        req.headers['authorization'] == 'Bearer $token' && token != null;

    switch ((req.method, path)) {
      case ('POST', '/auth/register'):
        final body = jsonDecode(req.body) as Map;
        if (body['password'].toString().length < 8) {
          return json({'error': 'password must be at least 8 characters'}, 400);
        }
        token = 'tok-123';
        return json({
          'token': token,
          'user': profile(body['username'] as String),
        });
      case ('POST', '/auth/logout'):
        token = null;
        return json({'ok': true});
      case ('GET', '/me'):
        return authed
            ? json(profile('alice'))
            : json({'error': 'authentication required'}, 401);
      case ('GET', '/feed'):
        return authed
            ? json([activity()])
            : json({'error': 'authentication required'}, 401);
      case ('POST', '/activities/7/hype'):
        hypes++;
        hypedByMe = true;
        return json(activity());
      case ('DELETE', '/activities/7/hype'):
        hypes--;
        hypedByMe = false;
        return json(activity());
      case ('GET', '/challenges'):
        return json([challenge()]);
      case ('POST', '/challenges/1/join'):
        joined = true;
        return json(challenge());
      case ('GET', '/duels'):
        return json([]);
      case ('GET', '/leaderboard'):
        return json({
          'entries': [
            {'rank': 1, 'user': user('bob'), 'value': 300.0, 'is_me': false},
            {'rank': 2, 'user': user('alice'), 'value': 120.0, 'is_me': true},
          ],
          'me': null,
        });
      default:
        return json({'error': 'not found'}, 404);
    }
  });
}

void main() {
  setUpAll(initRustForTests);

  group('SocialApi', () {
    test('parses responses and maps errors', () async {
      final server = FakeServer();
      final api = SocialApi(
        baseUrl: 'https://coach.example/',
        client: server.client,
      );
      expect(api.baseUrl, 'https://coach.example');

      final err = await api
          .register('alice', 'Alice', 'short')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(err, isA<ApiException>());
      expect((err! as ApiException).status, 400);
      expect(err.toString(), contains('at least 8'));

      final (token, profile) = await api.register(
        'alice',
        'Alice',
        'supersecret',
      );
      expect(token, 'tok-123');
      expect(profile.user.username, 'alice');
      expect(profile.stats.totalReps, 42);

      api.token = token;
      final feed = await api.feed();
      expect(feed.single.reps, 30);
      expect(feed.single.badges, ['Half Century']);
      expect(feed.single.averageBpm, 131);
      expect(feed.single.kind?.name, 'pushUp');

      final hyped = await api.hype(7);
      expect(hyped.hypeCount, 1);
      expect(hyped.hypedByMe, isTrue);

      final lb = await api.leaderboard();
      expect(lb.entries.map((e) => e.rank), [1, 2]);
      expect(lb.entries.last.isMe, isTrue);
      expect(server.requests, contains('GET /leaderboard'));
    });

    test('network failures become friendly errors', () async {
      final api = SocialApi(
        baseUrl: 'https://down.example',
        client: MockClient((_) async => throw const SocketExceptionLike()),
      );
      expect(
        () => api.challenges(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 0)),
      );
    });
  });

  test('session persists the account and signs out', () async {
    final server = FakeServer();
    final store = MemoryProfileStore();
    final session = SocialSession(store, client: server.client);
    await session.load();
    expect(session.signedIn, isFalse);

    await session.register(
      'https://coach.example',
      'alice',
      'Alice',
      'supersecret',
    );
    expect(session.signedIn, isTrue);
    final saved = await store.load();
    expect(saved.authToken, 'tok-123');
    expect(saved.username, 'alice');
    expect(saved.serverUrl, 'https://coach.example');

    // A fresh session restores from the store.
    final restored = SocialSession(store, client: server.client);
    await restored.load();
    expect(restored.signedIn, isTrue);
    await restored.refreshMe();
    expect(restored.me?.user.username, 'alice');

    await restored.logout();
    expect(restored.signedIn, isFalse);
    expect((await store.load()).authToken, isNull);
  });

  testWidgets('sign up, hype a workout and join a challenge', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final server = FakeServer();
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      httpClient: server.client,
    );
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Community'));
    await tester.pumpAndSettle();
    // Without an account the tab opens in serverless Crew mode.
    expect(find.text('Train with your crew'), findsOneWidget);
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();
    expect(find.text('Join the RepUp community'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Server'),
      'https://coach.example',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'alice');
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'supersecret',
    );
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    // Feed.
    expect(find.text('Push-up · 3 × 10 reps'), findsOneWidget);
    expect(find.text('New PR!'), findsOneWidget);
    expect(find.text('🏅 Half Century'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hype-7')));
    await tester.pumpAndSettle();
    expect(find.text('Hyped'), findsOneWidget);
    expect(server.hypes, 1);

    // Challenges.
    await tester.tap(find.text('Challenges'));
    await tester.pumpAndSettle();
    expect(find.text('500 Squat Week'), findsOneWidget);
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(find.text('120 reps of 500 reps'), findsOneWidget);

    // Leaderboards.
    await tester.tap(find.text('Leaderboards'));
    await tester.pumpAndSettle();
    expect(find.text('🥇'), findsOneWidget);
    expect(find.text('BOB'), findsOneWidget);
  });
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}
