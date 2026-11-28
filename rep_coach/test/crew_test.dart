import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/home_screen.dart';
import 'package:rep_coach/src/screens/summary_screen.dart';
import 'package:rep_coach/src/services/crew.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/social_api.dart';
import 'package:rep_coach/src/services/voice_coach.dart';

import 'summary_test.dart' show squatResult;
import 'test_helpers.dart';

WorkoutRecord rec(
  ExerciseKind exercise,
  DateTime at, {
  int reps = 0,
  int holdMs = 0,
}) => WorkoutRecord(
  exercise: exercise,
  timestamp: at,
  reps: reps,
  holdMs: holdMs,
  averageQuality: 90,
  durationMs: 60000,
  target: 10,
);

Map<String, Object?> activityJson(String title) => {
  'id': 1,
  'user': {'username': 'alice', 'display_name': 'Alice', 'avatar_color': 1},
  'exercise': 'squat',
  'title': title,
  'caption': '',
  'reps': 10,
  'hold_ms': 0,
  'duration_ms': 1000,
  'average_quality': 90.0,
  'calories': 1.0,
  'badges': <String>[],
  'records': <String>[],
  'rep_qualities': <int>[],
  'hype_count': 0,
  'comment_count': 0,
  'hyped_by_me': false,
  'reactions': <String>[],
  'created_at': 0,
};

void main() {
  setUpAll(initRustForTests);

  group('CrewCodec', () {
    test('round-trips and is found inside a chat message', () {
      final code = CrewCodec.encode({'t': 'card', 'id': 'abc', 'n': 'Zoë 💪'});
      expect(code, startsWith('REPUP1.'));
      final found = CrewCodec.decodeAll('Hey! Add me:\n\n$code\n\nSee you');
      expect(found.single['n'], 'Zoë 💪');
    });

    test('rejects damaged codes', () {
      final code = CrewCodec.encode({'t': 'card', 'id': 'abc', 'n': 'Bob'});
      final parts = code.split('.');
      final body = parts[1];
      final damaged =
          '${body.substring(0, 4)}${body[4] == 'A' ? 'B' : 'A'}${body.substring(5)}';
      expect(CrewCodec.decodeAll('REPUP1.$damaged.${parts[2]}'), isEmpty);
      expect(CrewCodec.decodeAll(code.substring(0, code.length - 2)), isEmpty);
      expect(CrewCodec.decodeAll('no codes here'), isEmpty);
    });
  });

  test('challenge values only count the window and exercise', () {
    final start = DateTime(2026, 11, 1, 12);
    final c = CrewChallenge(
      id: 'c',
      title: 'Squats',
      kind: CrewChallengeKind.goal,
      metric: CrewMetric.reps,
      start: start,
      end: start.add(const Duration(days: 7)),
      creatorId: 'me',
      creatorName: 'Me',
      exercise: ExerciseKind.squat,
      goal: 100,
    );
    final records = [
      rec(
        ExerciseKind.squat,
        start.subtract(const Duration(hours: 1)),
        reps: 99,
      ),
      rec(ExerciseKind.squat, start.add(const Duration(days: 1)), reps: 20),
      rec(ExerciseKind.squat, start.add(const Duration(days: 2)), reps: 30),
      rec(ExerciseKind.pushUp, start.add(const Duration(days: 2)), reps: 40),
      rec(ExerciseKind.squat, start.add(const Duration(days: 8)), reps: 99),
    ];
    expect(challengeValue(c, records), 50);
    final best = CrewChallenge.fromJson({
      ...c.toJson(),
      'm': CrewMetric.bestSet.name,
    })!;
    expect(challengeValue(best, records), 30);
    final plank = CrewChallenge.fromJson({
      ...c.toJson(),
      'm': CrewMetric.holdSeconds.name,
      'e': ExerciseKind.plank.name,
    })!;
    expect(
      challengeValue(plank, [
        rec(
          ExerciseKind.plank,
          start.add(const Duration(hours: 1)),
          holdMs: 45000,
        ),
        rec(
          ExerciseKind.plank,
          start.add(const Duration(hours: 2)),
          holdMs: 30500,
        ),
      ]),
      75,
    );
  });

  test('two phones swap cards, workouts, a duel and scores', () async {
    final alice = Crew(MemoryCrewStore());
    final bob = Crew(MemoryCrewStore());
    await alice.load();
    await bob.load();
    expect(alice.myId, isNot(bob.myId));
    final now = DateTime.now();

    final joined = await bob.importText(alice.cardCode(name: 'Alice'));
    expect(joined.messages.single, contains('Alice joined'));
    expect(bob.members.single.name, 'Alice');
    final own = await alice.importText(alice.cardCode(name: 'Alice'));
    expect(own.messages.single, contains('your own code'));
    expect(alice.members, isEmpty);

    final workout = await alice.shareWorkout(
      rec(ExerciseKind.squat, now, reps: 25),
      name: 'Alice',
      caption: 'Legs!',
    );
    expect(alice.feed.single.memberId, alice.myId);
    await bob.importText(workout);
    await bob.importText(workout);
    expect(bob.feed.single.reps, 25);
    expect(bob.feed.single.caption, 'Legs!');

    final duel = await alice.createChallenge(
      title: 'Squat duel',
      kind: CrewChallengeKind.duel,
      metric: CrewMetric.bestSet,
      exercise: ExerciseKind.squat,
      creatorName: 'Alice',
      length: const Duration(days: 1),
      now: now.subtract(const Duration(minutes: 5)),
    );
    final invite = await bob.importText(alice.inviteCode(duel));
    expect(invite.messages.single, contains('duel'));
    final bobsDuel = bob.challenges().single;

    final bobRecords = [
      rec(ExerciseKind.squat, now, reps: 30),
      rec(ExerciseKind.squat, now, reps: 12),
      rec(ExerciseKind.pushUp, now, reps: 50),
    ];
    final bobView = bob.standings(
      bobsDuel,
      myName: 'Bob',
      myRecords: bobRecords,
    );
    expect(bobView.first.isMe, isTrue);
    expect(bobView.first.value, 30);
    expect(bobView.last.name, 'Alice');

    await alice.importText(bob.resultCode(bobsDuel, name: 'Bob', value: 30));
    final aliceView = alice.standings(
      duel,
      myName: 'Alice',
      myRecords: [rec(ExerciseKind.squat, now, reps: 25)],
    );
    expect(aliceView.map((s) => (s.name, s.value)), [
      ('Bob', 30),
      ('Alice', 25),
    ]);

    // A score for an unknown challenge is explained, not stored.
    final stranger = Crew(MemoryCrewStore());
    await stranger.load();
    final orphan = await stranger.importText(
      bob.resultCode(bobsDuel, name: 'Bob', value: 30),
    );
    expect(orphan.messages.single, contains('invite code first'));
  });

  test('the crew survives a restart', () async {
    final store = MemoryCrewStore();
    final crew = Crew(store);
    await crew.load();
    final friend = Crew(MemoryCrewStore());
    await friend.load();
    await crew.importText(friend.cardCode(name: 'Sam'));
    final id = crew.myId;

    final again = Crew(store);
    await again.load();
    expect(again.myId, id);
    expect(again.members.single.name, 'Sam');

    // Corrupt data falls back to an empty crew instead of crashing.
    final broken = Crew(MemoryCrewStore('{not json'));
    await broken.load();
    expect(broken.members, isEmpty);
    expect(broken.myId, isNotEmpty);
  });

  test('offline community posts are queued and sent later', () async {
    final crew = Crew(MemoryCrewStore());
    await crew.load();
    await crew.queuePost(
      const ActivityDraft(exercise: ExerciseKind.squat, title: 'A', reps: 10),
    );
    await crew.queuePost(
      const ActivityDraft(
        exercise: ExerciseKind.pushUp,
        title: 'B',
        reps: 5,
        averageBpm: 120,
        repQualities: [90, 80],
      ),
    );

    final down = SocialApi(
      baseUrl: 'https://down.example',
      client: MockClient((_) async => throw Exception('offline')),
    );
    expect(await crew.flushPending(down), 0);
    expect(crew.pendingPostCount, 2);

    final bodies = <Map<String, Object?>>[];
    final up = SocialApi(
      baseUrl: 'https://up.example',
      token: 't',
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, Object?>;
        bodies.add(body);
        return http.Response(jsonEncode(activityJson('${body['title']}')), 200);
      }),
    );
    expect(await crew.flushPending(up), 2);
    expect(crew.pendingPostCount, 0);
    expect(bodies.map((b) => b['title']), ['A', 'B']);
    expect(bodies.last['average_bpm'], 120);
    expect(bodies.last['rep_qualities'], [90, 80]);
  });

  test('quick start follows readiness', () {
    expect(quickPick(ReadinessLevel.push).program.name, 'HIIT Inferno');
    expect(quickPick(ReadinessLevel.steady).program.name, 'Full Body Blast');
    expect(quickPick(ReadinessLevel.recover).program.name, 'Core Crusher');
    expect(quickPick(ReadinessLevel.unknown).program.name, 'Full Body Blast');
  });

  Future<void> addCode(WidgetTester tester, String text) async {
    await tester.tap(find.byKey(const Key('crew-add-code')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('crew-code-field')), text);
    await tester.tap(find.byKey(const Key('crew-code-add')));
    await tester.pumpAndSettle();
  }

  testWidgets('crew works end to end without a server', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final shared = <String>[];
    final services = AppServices(
      history: MemoryHistoryStore([
        rec(ExerciseKind.squat, DateTime.now(), reps: 40),
      ]),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      shareText: (text) async => shared.add(text),
    );
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-start')), findsOneWidget);

    await tester.tap(find.text('Community'));
    await tester.pumpAndSettle();
    expect(find.text('Train with your crew'), findsOneWidget);

    // Sharing asks for a name the first time.
    await tester.tap(find.byKey(const Key('crew-share-card')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('crew-name')), 'Alice');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(shared.single, contains('REPUP1.'));
    expect(services.social.profile.name, 'Alice');

    // A friend's phone.
    final bob = Crew(MemoryCrewStore());
    await bob.load();
    await addCode(tester, 'Bob says hi!\n${bob.cardCode(name: 'Bob')}');
    expect(find.text('Bob joined your crew 🤝'), findsOneWidget);
    expect(find.text('Bob'), findsWidgets);
    expect(find.text('Train with your crew'), findsNothing);

    // Text without a code is explained.
    await addCode(tester, 'just some text');
    expect(find.textContaining('No RepUp code found'), findsOneWidget);

    // Alice starts a duel; Bob takes it and sends back his score.
    await tester.tap(find.byKey(const Key('crew-new-duel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crew-challenge-create')));
    await tester.pumpAndSettle();
    expect(find.text('Squat duel'), findsOneWidget);
    expect(shared.last, contains('duel'));

    await bob.importText(shared.last);
    final duel = bob.challenges().single;
    await addCode(tester, bob.resultCode(duel, name: 'Bob', value: 55));
    expect(find.text('55 reps'), findsOneWidget);

    // Crew leaderboard includes Alice's live stats.
    await tester.scrollUntilVisible(
      find.text('Alice (you)').last,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('40 reps'), findsOneWidget);
  });

  testWidgets('summary shares the workout with the crew', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final result = (await tester.runAsync(squatResult))!;
    final shared = <String>[];
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: MemoryProfileStore(const UserProfile(name: 'Alice')),
      shareText: (text) async => shared.add(text),
    );
    await services.init();
    await tester.pumpWidget(
      Services(
        services: services,
        child: MaterialApp(
          theme: buildTheme(),
          home: SummaryScreen(result: result, demo: false, voiceEnabled: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('share-crew')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('share-crew')));
    await tester.pumpAndSettle();
    expect(shared.single, contains('3 Squat'));
    expect(find.text('Shared with your crew'), findsOneWidget);

    final friend = Crew(MemoryCrewStore());
    await friend.load();
    await friend.importText(shared.single);
    expect(friend.feed.single.reps, 3);
    expect(friend.feed.single.name, 'Alice');
  });
}
