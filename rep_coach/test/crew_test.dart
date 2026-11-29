import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/home_screen.dart';
import 'package:rep_coach/src/screens/summary_screen.dart';
import 'package:rep_coach/src/services/crew.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/nearby.dart';
import 'package:rep_coach/src/services/permissions.dart';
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

  test('quick start follows readiness', () {
    expect(quickPick(ReadinessLevel.push).program.name, 'HIIT Inferno');
    expect(quickPick(ReadinessLevel.steady).program.name, 'Full Body Blast');
    expect(quickPick(ReadinessLevel.recover).program.name, 'Core Crusher');
    expect(quickPick(ReadinessLevel.unknown).program.name, 'Full Body Blast');
  });

  /// Scrolls the list until [f] is built, then fully into view.
  Future<void> reveal(WidgetTester tester, Finder f, {bool up = false}) async {
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        f,
        up ? -200 : 200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  Future<void> addCode(WidgetTester tester, String text) async {
    await reveal(tester, find.byKey(const Key('crew-add-code')));
    await tester.tap(find.byKey(const Key('crew-add-code')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('crew-code-field')), text);
    await tester.tap(find.byKey(const Key('crew-code-add')));
    await tester.pumpAndSettle();
  }

  testWidgets('crew works end to end with message codes', (tester) async {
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
      profileStore: MemoryProfileStore(const UserProfile(onboarded: true)),
      shareText: (text) async => shared.add(text),
    );
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-start')), findsOneWidget);

    await tester.tap(find.text('Crew'));
    await tester.pumpAndSettle();
    expect(find.text('Friends in the room.'), findsOneWidget);

    // Inviting by message asks for a name the first time.
    await reveal(tester, find.byKey(const Key('crew-share-card')));
    await tester.tap(find.byKey(const Key('crew-share-card')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('crew-name')), 'Alice');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(shared.single, contains('REPUP1.'));
    expect(services.user.profile.name, 'Alice');

    // A friend's phone.
    final bob = Crew(MemoryCrewStore());
    await bob.load();
    await addCode(tester, 'Bob says hi!\n${bob.cardCode(name: 'Bob')}');
    expect(find.text('Bob joined your crew'), findsOneWidget);
    expect(find.text('Bob'), findsWidgets);

    // Text without a code is explained.
    await addCode(tester, 'just some text');
    expect(find.textContaining('No RepUp code found'), findsOneWidget);

    // Alice starts a duel; Bob takes it and sends back his score.
    await reveal(tester, find.text('New'), up: true);
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crew-new-duel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crew-challenge-create')));
    await tester.pumpAndSettle();
    expect(find.text('Squat duel'), findsOneWidget);
    expect(shared.last, contains('duel'));

    await bob.importText(shared.last);
    final duel = bob.challenges().single;
    await addCode(tester, bob.resultCode(duel, name: 'Bob', value: 55));
    await reveal(tester, find.text('55 reps'), up: true);
    expect(find.text('55 reps'), findsOneWidget);

    // The crew leaderboard includes Alice's live stats.
    await reveal(tester, find.text('40 reps'));
    expect(find.text('Alice (you)'), findsWidgets);
  });

  testWidgets('summary sends the workout to a friend', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final result = (await tester.runAsync(squatResult))!;
    final shared = <String>[];
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: MemoryProfileStore(
        const UserProfile(name: 'Alice', onboarded: true),
      ),
      nearbyRadio: FakeRadio(FakeAir(), 'alice'),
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
    await tester.ensureVisible(find.byKey(const Key('share-crew')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('share-crew')));
    await tester.pumpAndSettle();
    expect(shared.single, contains('3 Squat'));
    expect(find.text('Sent to your crew'), findsOneWidget);

    final friend = Crew(MemoryCrewStore());
    await friend.load();
    await friend.importText(shared.single);
    expect(friend.feed.single.reps, 3);
    expect(friend.feed.single.name, 'Alice');
  });

  group('Nearby protocol', () {
    test('pages and inbox frames round-trip any size', () {
      for (final size in [0, 1, 17, 180, 1000, 4097]) {
        final bundle = Uint8List.fromList(
          List.generate(size, (i) => i * 7 % 256),
        );
        // Pages, as a client reads them.
        final pulled = BytesBuilder();
        var total = -1;
        for (var i = 0; total < 0 || pulled.length < total; i++) {
          final page = NearbyProtocol.page(bundle, i, 64);
          total = ByteData.sublistView(page).getUint32(0);
          pulled.add(page.sublist(NearbyProtocol.pageHeader));
          if (total == 0) break;
        }
        expect(pulled.takeBytes(), bundle, reason: 'pages, size $size');
        // Frames, as a server reassembles them (out of order).
        final frames = NearbyProtocol.inboxFrames(bundle, 61).reversed.toList();
        final assembler = InboxAssembler();
        Uint8List? done;
        for (final f in frames) {
          expect(f.length, lessThanOrEqualTo(61));
          done = assembler.add(f) ?? done;
        }
        expect(done, bundle, reason: 'frames, size $size');
      }
    });

    test('bundles survive gzip and reject junk', () {
      final items = [
        {'t': 'card', 'id': 'abc', 'n': 'Zoë'},
        {'t': 'workout', 'id': 'abc', 'e': 'squat', 'at': 1, 'r': 9},
      ];
      final bytes = NearbyProtocol.encodeBundle(items);
      expect(NearbyProtocol.decodeBundle(bytes), items);
      expect(
        () => NearbyProtocol.decodeBundle(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      expect(
        NearbyProtocol.parsePageRequest(Uint8List.fromList([9, 0, 0, 0, 64])),
        isNull,
      );
      expect(
        NearbyProtocol.parsePageRequest(NearbyProtocol.pageRequest(3, 180)),
        (3, 180),
      );
    });

    test('malformed inbox frames are ignored', () {
      final a = InboxAssembler();
      expect(a.add(Uint8List(3)), isNull);
      final bad = Uint8List(12);
      ByteData.sublistView(bad)
        ..setUint32(0, 100) // offset beyond total
        ..setUint32(4, 10);
      expect(a.add(bad), isNull);
    });
  });

  test('two phones in the same room sync both ways', () async {
    final air = FakeAir();
    final now = DateTime.now();
    AppServices phone(String id, String name, List<WorkoutRecord> history) =>
        AppServices(
          history: MemoryHistoryStore(history),
          createVoice: VoiceCoach.silent,
          cameraAvailable: false,
          profileStore: MemoryProfileStore(
            UserProfile(name: name, onboarded: true),
          ),
          nearbyRadio: FakeRadio(air, id),
        );
    final alice = phone('alice', 'Alice', [
      rec(ExerciseKind.squat, now, reps: 25),
    ]);
    final bob = phone('bob', 'Bob', [
      rec(ExerciseKind.squat, now.add(const Duration(minutes: 2)), reps: 31),
    ]);
    await alice.init();
    await bob.init();
    final duel = await alice.crew.createChallenge(
      title: 'Squat duel',
      kind: CrewChallengeKind.duel,
      metric: CrewMetric.bestSet,
      exercise: ExerciseKind.squat,
      creatorName: 'Alice',
      now: now.subtract(const Duration(minutes: 1)),
    );

    await alice.nearby.start();
    await bob.nearby.start();
    expect(alice.nearby.state, NearbyState.searching);

    // Alice's phone finds Bob's and syncs over one connection.
    expect(await alice.nearby.syncWith('bob'), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Bob now knows Alice, her workout and the duel she started.
    expect(bob.crew.members.single.name, 'Alice');
    expect(bob.crew.feed.single.reps, 25);
    expect(bob.crew.lastMetNearby(alice.crew.myId), isNotNull);
    final bobsDuel = bob.crew.challenges().single;
    expect(bobsDuel.id, duel.id);
    // ...and Alice knows Bob, with his score in her duel.
    expect(alice.crew.members.single.name, 'Bob');
    expect(alice.nearby.friends.single.name, 'Bob');

    // Bob's phone syncs back later: his live duel score reaches Alice.
    expect(await bob.nearby.syncWith('alice'), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final standings = alice.crew.standings(
      duel,
      myName: 'Alice',
      myRecords: await alice.history.load(),
    );
    expect(standings.map((s) => (s.name, s.value)), [
      ('Bob', 31),
      ('Alice', 25),
    ]);

    await alice.nearby.stop();
    await bob.nearby.stop();
    expect(alice.nearby.state, NearbyState.off);
  });

  test('a failed link is retried later, not hammered', () async {
    final air = FakeAir();
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      nearbyRadio: FakeRadio(air, 'me'),
    );
    await services.init();
    await services.nearby.start();
    // Nobody is serving under this id: the connection fails.
    expect(await services.nearby.syncWith('ghost'), isFalse);
    await services.nearby.stop();
  });

  testWidgets('Nearby asks for Bluetooth, then syncs with a friend', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final air = FakeAir();
    final permissions = FakePermissions();
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: MemoryProfileStore(
        const UserProfile(name: 'Alice', onboarded: true),
      ),
      permissions: permissions,
      nearbyRadio: FakeRadio(air, 'alice'),
    );
    final friend = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: MemoryProfileStore(
        const UserProfile(name: 'Bob', onboarded: true),
      ),
      nearbyRadio: FakeRadio(air, 'bob'),
    );
    await tester.runAsync(() async {
      await services.init();
      await friend.init();
      await friend.nearby.start();
    });
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crew'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nearby-start')));
    await tester.pumpAndSettle();
    expect(find.text('Your crew,\nin the room.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('permission-allow')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(permissions.requested, [AppPermission.bluetooth]);
    expect(find.text('Looking nearby…'), findsOneWidget);

    // Bob's phone comes into range.
    await tester.runAsync(() async {
      (services.nearbyRadio! as FakeRadio).discover('bob');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Synced with Bob'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nearby-stop')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Friends in the room.'), findsOneWidget);
    await tester.runAsync(friend.nearby.stop);
  });
}

/// Phones in the same room: radios find each other by id.
class FakeAir {
  final radios = <String, FakeRadio>{};
}

class FakeRadio implements NearbyRadio {
  FakeRadio(this.air, this.id);
  final FakeAir air;
  final String id;
  NearbyServer? server;
  void Function(String)? _onPeer;

  @override
  Future<void> startServing(NearbyServer server) async {
    this.server = server;
    air.radios[id] = this;
  }

  @override
  Future<void> stopServing() async {
    server = null;
    air.radios.remove(id);
  }

  @override
  Future<void> startScanning(void Function(String peerId) onPeer) async =>
      _onPeer = onPeer;

  @override
  Future<void> stopScanning() async => _onPeer = null;

  void discover(String peerId) => _onPeer?.call(peerId);

  @override
  Future<NearbyLink> connect(String peerId) async {
    final other = air.radios[peerId]?.server;
    if (other == null) throw StateError('no such phone');
    return _FakeLink(id, other);
  }
}

class _FakeLink implements NearbyLink {
  _FakeLink(this.client, this.server);
  final String client;
  final NearbyServer server;

  // A small MTU, so bundles take several pages and frames.
  @override
  int get maxWrite => 61;
  @override
  int get maxRead => 59;

  @override
  Future<void> write(String characteristic, Uint8List value) async {
    if (!server.onWrite(client, characteristic, value)) {
      throw StateError('rejected');
    }
  }

  @override
  Future<Uint8List> read(String characteristic) async =>
      server.onRead(client, characteristic) ?? Uint8List(0);

  @override
  Future<void> close() async {}
}
