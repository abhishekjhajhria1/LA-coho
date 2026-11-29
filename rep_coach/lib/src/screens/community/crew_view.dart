import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../rust/api/exercises.dart';
import '../../rust/api/types.dart';
import '../../services/crew.dart';
import '../../services/history_store.dart';
import '../../services/nearby.dart';
import '../../services/permissions.dart';
import '../../ui/luxe.dart';
import '../../ui/permission_gate.dart';
import '../../util/exercise_ui.dart';

/// The Crew tab: sync with friends nearby over Bluetooth, then compete in
/// challenges and duels. No accounts and no server; codes over a message are
/// the fallback for friends who aren't in the room.
class CrewScreen extends StatefulWidget {
  const CrewScreen({super.key, required this.refresh});
  final Listenable refresh;

  @override
  State<CrewScreen> createState() => _CrewScreenState();
}

enum _Board { week, allTime, streak, level }

class _CrewScreenState extends State<CrewScreen> with WidgetsBindingObserver {
  List<WorkoutRecord> _records = const [];
  ProgressReport? _report;
  _Board _board = _Board.week;
  Timer? _autoStop;

  /// Searching for friends drains battery, so it stops on its own.
  static const nearbyWindow = Duration(minutes: 3);

  @override
  void initState() {
    super.initState();
    widget.refresh.addListener(_load);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void dispose() {
    widget.refresh.removeListener(_load);
    WidgetsBinding.instance.removeObserver(this);
    _autoStop?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _stopNearby();
  }

  Future<void> _load() async {
    final services = Services.of(context);
    final records = await services.history.load();
    final report = await services.progress.report();
    if (!mounted) return;
    setState(() {
      _records = records;
      _report = report;
    });
  }

  Future<void> _startNearby() async {
    if (!await ensurePermission(context, AppPermission.bluetooth)) return;
    if (!mounted) return;
    final name = await ensureCrewName(context);
    if (name == null || !mounted) return;
    final nearby = Services.of(context).nearby;
    await nearby.start();
    _autoStop?.cancel();
    _autoStop = Timer(nearbyWindow, _stopNearby);
  }

  void _stopNearby() {
    _autoStop?.cancel();
    if (!mounted) return;
    final nearby = Services.of(context).nearby;
    if (nearby.state != NearbyState.off) unawaited(nearby.stop());
  }

  Future<void> _shareCard() async {
    final name = await ensureCrewName(context);
    if (name == null || !mounted) return;
    final services = Services.of(context);
    final report = await services.progress.report();
    final code = services.crew.cardCode(name: name, report: report);
    if (!mounted) return;
    await shareCrewCode(context, message: 'Join my crew on RepUp.', code: code);
  }

  @override
  Widget build(BuildContext context) {
    final services = Services.of(context);
    final crew = services.crew;
    return ListenableBuilder(
      listenable: Listenable.merge([crew, services.nearby, services.user]),
      builder: (context, _) {
        final myName = crewDisplayName(context);
        final members = crew.members;
        final challenges = crew.challenges();
        final feed = crew.feed;
        return SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: Luxe.gold,
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                const PageHeader(eyebrow: 'Crew', title: 'Train together.'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
                  child: _NearbyCard(
                    nearby: services.nearby,
                    onStart: _startNearby,
                    onStop: _stopNearby,
                  ),
                ),
                if (members.isNotEmpty) ...[
                  const SectionTitle('Your crew'),
                  _MembersRow(members: members),
                ],
                SectionTitle(
                  'Challenges & duels',
                  action: 'New',
                  onAction: () => _newChallengeMenu(context),
                ),
                if (challenges.isEmpty)
                  const _Empty(
                    'Set a shared goal like 500 squats this week, or duel a friend '
                    'to the best single set. Scores update whenever you meet.',
                  ),
                for (final c in challenges)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Luxe.gutter,
                      0,
                      Luxe.gutter,
                      12,
                    ),
                    child: _ChallengeCard(
                      key: ValueKey('crew-challenge-${c.id}'),
                      challenge: c,
                      standings: crew.standings(
                        c,
                        myName: myName,
                        myRecords: _records,
                      ),
                    ),
                  ),
                const SectionTitle('Leaderboard'),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
                  child: Row(
                    children: [
                      for (final (b, label) in const [
                        (_Board.week, '7 days'),
                        (_Board.allTime, 'All time'),
                        (_Board.streak, 'Streak'),
                        (_Board.level, 'Level'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: LuxeChoice(
                            label: label,
                            selected: _board == b,
                            onTap: () => setState(() => _board = b),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ..._leaderboard(crew, myName),
                const SectionTitle('Recent'),
                if (feed.isEmpty)
                  const _Empty(
                    'Workouts from your crew appear here after you sync.',
                  ),
                for (final w in feed.take(30))
                  _WorkoutRow(workout: w, isMe: w.memberId == crew.myId),
                const SectionTitle('Friends far away'),
                LuxeRow(
                  key: const Key('crew-share-card'),
                  leading: Icons.ios_share_rounded,
                  title: 'Invite by message',
                  subtitle: 'Send your crew card over any chat app.',
                  showChevron: true,
                  onTap: _shareCard,
                ),
                const Divider(indent: Luxe.gutter, endIndent: Luxe.gutter),
                LuxeRow(
                  key: const Key('crew-add-code'),
                  leading: Icons.input_rounded,
                  title: 'Add from a message',
                  subtitle: 'Paste a card, workout, invite or score.',
                  showChevron: true,
                  onTap: () => showAddCodeDialog(context),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _newChallengeMenu(BuildContext context) {
    showLuxeSheet<void>(
      context,
      title: 'Start something.',
      children: [
        Builder(
          builder: (sheet) => LuxeCard(
            key: const Key('crew-new-challenge'),
            onTap: () {
              Navigator.pop(sheet);
              showCrewChallengeDialog(context);
            },
            child: const _MenuOption(
              title: 'Challenge',
              body: 'A shared goal for the whole crew.',
            ),
          ),
        ),
        const SizedBox(height: 12),
        Builder(
          builder: (sheet) => LuxeCard(
            key: const Key('crew-new-duel'),
            onTap: () {
              Navigator.pop(sheet);
              showCrewChallengeDialog(context, duel: true);
            },
            child: const _MenuOption(
              title: 'Duel',
              body: 'One on one. The best single set wins.',
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _leaderboard(Crew crew, String myName) {
    final r = _report;
    final (
      int Function(CrewMember) metric,
      int mine,
      String unit,
    ) = switch (_board) {
      _Board.week => (
        (m) => m.weekReps,
        r?.last7DaysReps.fold<int>(0, (s, v) => s + v) ?? 0,
        'reps',
      ),
      _Board.allTime => ((m) => m.totalReps, r?.totalReps ?? 0, 'reps'),
      _Board.streak => ((m) => m.streakDays, r?.currentStreakDays ?? 0, 'days'),
      _Board.level => ((m) => m.level, r?.level ?? 1, ''),
    };
    final rows = crew.leaderboard(
      myName: myName,
      metric: metric,
      myValue: mine,
    );
    return [
      for (final (i, row) in rows.indexed)
        _StandingRow(
          rank: i + 1,
          standing: row,
          value: _board == _Board.level
              ? 'Level ${row.value}'
              : '${row.value} $unit',
        ),
      if (rows.length == 1)
        const _Empty('Sync with friends nearby to see how you compare.'),
    ];
  }
}

class _MenuOption extends StatelessWidget {
  const _MenuOption({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Luxe.display(26)),
            const SizedBox(height: 6),
            Text(body, style: const TextStyle(color: Luxe.stone)),
          ],
        ),
      ),
      const Icon(Icons.arrow_forward_rounded, color: Luxe.gold),
    ],
  );
}

// ── Nearby ─────────────────────────────────────────────────────────────────

class _NearbyCard extends StatelessWidget {
  const _NearbyCard({
    required this.nearby,
    required this.onStart,
    required this.onStop,
  });
  final NearbySync nearby;
  final VoidCallback onStart;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final state = nearby.state;
    final searching = state == NearbyState.searching;
    final starting = state == NearbyState.starting;
    final (title, body) = switch (state) {
      NearbyState.searching when nearby.busy => (
        'Syncing…',
        'Exchanging crew cards, workouts and scores.',
      ),
      NearbyState.searching => (
        'Looking nearby…',
        'Keep RepUp open on both phones. Sync happens on its own when they '
            'find each other.',
      ),
      NearbyState.starting => ('Starting…', 'Waking up Bluetooth.'),
      NearbyState.bluetoothOff => ('Bluetooth is off.', nearby.error ?? ''),
      NearbyState.unsupported || NearbyState.failed => (
        'Nearby is unavailable.',
        nearby.error ?? 'Something went wrong. Try again.',
      ),
      NearbyState.off => (
        'Friends in the room.',
        'Open Crew on both phones and tap search. Challenges, workouts and '
            'standings sync directly over Bluetooth. Nothing goes online.',
      ),
    };
    final friends = nearby.friends;
    return LuxeCard(
      key: const Key('nearby-card'),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Eyebrow('Nearby', color: Luxe.gold),
                    const SizedBox(height: 12),
                    Text(title, style: Luxe.display(30, height: 1.08)),
                  ],
                ),
              ),
              _Radar(active: searching || starting),
            ],
          ),
          const SizedBox(height: 10),
          Text(body, style: const TextStyle(color: Luxe.stone, height: 1.45)),
          if (friends.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Divider(),
            for (final f in friends)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  children: [
                    _Avatar(id: f.memberId, name: f.name, size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Synced with ${f.name}',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                    Text(
                      timeAgo(f.at),
                      style: const TextStyle(color: Luxe.ash, fontSize: 12),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 20),
          if (searching || starting)
            OutlinedButton(
              key: const Key('nearby-stop'),
              onPressed: onStop,
              child: const Text('Stop'),
            )
          else
            FilledButton(
              key: const Key('nearby-start'),
              onPressed: onStart,
              child: Text(
                state == NearbyState.off ? 'Search nearby' : 'Try again',
              ),
            ),
        ],
      ),
    );
  }
}

/// Concentric rings that pulse while searching.
class _Radar extends StatefulWidget {
  const _Radar({required this.active});
  final bool active;

  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(_Radar old) {
    super.didUpdateWidget(old);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 64,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => CustomPaint(
        painter: _RadarPainter(widget.active ? _controller.value : null),
        child: const Center(
          child: Icon(Icons.bluetooth_rounded, color: Luxe.gold, size: 20),
        ),
      ),
    ),
  );
}

class _RadarPainter extends CustomPainter {
  _RadarPainter(this.t);
  final double? t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (t == null) {
      ring.color = Luxe.line;
      canvas.drawCircle(c, r - 1, ring);
      canvas.drawCircle(c, r * 0.62, ring);
      return;
    }
    for (var i = 0; i < 3; i++) {
      final p = (t! + i / 3) % 1;
      ring.color = Luxe.gold.withValues(alpha: (1 - p) * 0.7);
      canvas.drawCircle(c, math.max(4, r * p), ring);
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) => old.t != t;
}

// ── Pieces ─────────────────────────────────────────────────────────────────

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Luxe.gutter, 0, Luxe.gutter, 8),
    child: Text(text, style: const TextStyle(color: Luxe.ash, height: 1.45)),
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.id, required this.name, this.size = 44});
  final String id;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: avatarColors[id.hashCode.abs() % avatarColors.length],
      ),
    ),
    child: Text(
      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
      style: Luxe.display(size * 0.48),
    ),
  );
}

class _MembersRow extends StatelessWidget {
  const _MembersRow({required this.members});
  final List<CrewMember> members;

  @override
  Widget build(BuildContext context) {
    final crew = Services.of(context).crew;
    return SizedBox(
      height: 84,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
        children: [
          for (final m in members)
            Padding(
              padding: const EdgeInsets.only(right: 18),
              child: GestureDetector(
                onTap: () => _showMember(context, crew, m),
                child: SizedBox(
                  width: 56,
                  child: Column(
                    children: [
                      _Avatar(id: m.id, name: m.name, size: 52),
                      const SizedBox(height: 8),
                      Text(
                        m.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Luxe.stone),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showMember(BuildContext context, Crew crew, CrewMember m) {
    final met = crew.lastMetNearby(m.id);
    final known = m.updatedAt.millisecondsSinceEpoch > 0;
    showLuxeSheet<void>(
      context,
      title: m.name,
      message: [
        if (known)
          'Level ${m.level}${m.levelName.isEmpty ? '' : ' · ${m.levelName}'}',
        if (met != null) 'Last synced in person ${timeAgo(met)}',
      ].join('\n'),
      children: [
        if (known) ...[
          Row(
            children: [
              Expanded(
                child: StatBlock(
                  value: '${m.totalReps}',
                  label: 'Reps',
                  size: 28,
                ),
              ),
              Expanded(
                child: StatBlock(
                  value: '${m.workouts}',
                  label: 'Workouts',
                  size: 28,
                ),
              ),
              Expanded(
                child: StatBlock(
                  value: '${m.streakDays}',
                  label: 'Day streak',
                  size: 28,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
        Builder(
          builder: (sheet) => OutlinedButton(
            onPressed: () async {
              Navigator.pop(sheet);
              await crew.removeMember(m.id);
            },
            child: Text('Remove ${m.name}'),
          ),
        ),
      ],
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.rank,
    required this.standing,
    required this.value,
  });
  final int rank;
  final CrewStanding standing;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter, vertical: 10),
    child: Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            '$rank',
            style: Luxe.display(22, color: rank == 1 ? Luxe.gold : Luxe.ash),
          ),
        ),
        Expanded(
          child: Text(
            standing.isMe ? '${standing.name} (you)' : standing.name,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: standing.isMe ? FontWeight.w600 : FontWeight.w500,
              color: standing.isMe
                  ? Luxe.ivory
                  : Luxe.ivory.withValues(alpha: 0.9),
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w500,
            color: Luxe.stone,
            fontFeatures: Luxe.tabular,
          ),
        ),
      ],
    ),
  );
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({
    super.key,
    required this.challenge,
    required this.standings,
  });
  final CrewChallenge challenge;
  final List<CrewStanding> standings;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final crew = Services.of(context).crew;
    final now = DateTime.now();
    final active = c.isActive(now);
    final duel = c.kind == CrewChallengeKind.duel;
    final me = standings.firstWhere((s) => s.isMe);
    final leader = standings.first;
    final tie = standings.length > 1 && standings[1].value == leader.value;
    final status = active
        ? '${timeLeft(c.end, now: now)} left'
        : leader.value == 0 || tie
        ? 'Finished · draw'
        : leader.isMe
        ? 'Finished · you won'
        : 'Finished · ${leader.name} won';
    final what = [
      if (c.exercise != null) exerciseName(c.exercise!) else 'Any movement',
      switch (c.metric) {
        CrewMetric.reps => 'total reps',
        CrewMetric.holdSeconds => 'total time',
        CrewMetric.bestSet => 'best set wins',
      },
    ].join(' · ');
    return LuxeCard(
      padding: const EdgeInsets.fromLTRB(22, 18, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Eyebrow(duel ? 'Duel · $status' : 'Challenge · $status'),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz_rounded, color: Luxe.ash),
                onSelected: (v) {
                  if (v == 'invite') {
                    shareCrewCode(
                      context,
                      message: duel
                          ? 'Duel me on RepUp: ${c.title}'
                          : 'Join my RepUp challenge: ${c.title}',
                      code: crew.inviteCode(c),
                    );
                  } else if (v == 'remove') {
                    crew.removeChallenge(c.id);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'invite',
                    child: Text('Invite by message'),
                  ),
                  PopupMenuItem(value: 'remove', child: Text('Remove')),
                ],
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.title, style: Luxe.display(28, height: 1.1)),
                const SizedBox(height: 6),
                Text(
                  what,
                  style: const TextStyle(color: Luxe.stone, fontSize: 13),
                ),
                if (!duel && c.goal > 0) ...[
                  const SizedBox(height: 16),
                  HairlineProgress(value: me.value / c.goal),
                  const SizedBox(height: 8),
                  Text(
                    '${formatChallengeValue(c, me.value)} of ${formatChallengeValue(c, c.goal)}'
                    '${me.value >= c.goal ? '  ·  complete' : ''}',
                    style: const TextStyle(fontSize: 13, color: Luxe.stone),
                  ),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
          for (final (i, s) in standings.take(5).indexed)
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: Text(
                      '${i + 1}',
                      style: Luxe.display(
                        18,
                        color: i == 0 ? Luxe.gold : Luxe.ash,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      s.isMe ? '${s.name} (you)' : s.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Text(
                    formatChallengeValue(c, s.value),
                    style: const TextStyle(
                      color: Luxe.stone,
                      fontFeatures: Luxe.tabular,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _WorkoutRow extends StatelessWidget {
  const _WorkoutRow({required this.workout, required this.isMe});
  final CrewWorkout workout;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final w = workout;
    final timed = w.holdMs > 0 && w.reps == 0;
    final big = timed ? formatClock(w.holdMs) : '${w.reps}';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Luxe.gutter,
        vertical: 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Avatar(id: w.memberId, name: isMe ? 'You' : w.name, size: 40),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${isMe ? 'You' : w.name} · ${exerciseName(w.exercise)}',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (!timed && w.quality > 0) 'Form ${w.quality.round()}',
                    timeAgo(w.at),
                  ].join(' · '),
                  style: const TextStyle(color: Luxe.ash, fontSize: 12),
                ),
                if (w.caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      w.caption,
                      style: const TextStyle(color: Luxe.stone),
                    ),
                  ),
              ],
            ),
          ),
          Text(big, style: Luxe.display(26)),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              timed ? '' : 'reps',
              style: const TextStyle(color: Luxe.ash, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Shared helpers (also used by the results screen) ───────────────────────

/// The name friends see.
String crewDisplayName(BuildContext context) =>
    Services.of(context).user.profile.displayName;

/// Asks for a display name the first time something is shared.
Future<String?> ensureCrewName(BuildContext context) async {
  final user = Services.of(context).user;
  final current = user.profile.name.trim();
  if (current.isNotEmpty) return current;
  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _NameDialog(),
  );
  if (name == null || name.trim().isEmpty) return null;
  await user.update(user.profile.copyWith(name: name.trim()));
  return name.trim();
}

/// Shares [code] with a short note through the system share sheet, falling
/// back to the clipboard.
Future<void> shareCrewCode(
  BuildContext context, {
  required String message,
  required String code,
}) async {
  final services = Services.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final text =
      '$message\n\n$code\n\n'
      'In RepUp: Crew → Add from a message, then paste this.';
  try {
    await services.shareText(text);
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Copied. Paste it into any chat.')),
      );
  }
}

/// Lets the user paste a message that contains share codes.
Future<void> showAddCodeDialog(BuildContext context) async {
  final text = await showDialog<String>(
    context: context,
    builder: (_) => const _AddCodeDialog(),
  );
  if (text == null || !context.mounted) return;
  final result = await Services.of(context).crew.importText(text);
  if (!context.mounted) return;
  showLuxeToast(
    context,
    result.isEmpty
        ? 'No RepUp code found. Paste the whole message.'
        : result.messages.join('\n'),
  );
}

/// Creates a challenge (or a duel) and offers to invite friends far away.
Future<void> showCrewChallengeDialog(
  BuildContext context, {
  bool duel = false,
}) async {
  final draft = await showDialog<_ChallengeDraft>(
    context: context,
    builder: (_) => _ChallengeDialog(duel: duel),
  );
  if (draft == null || !context.mounted) return;
  final name = await ensureCrewName(context);
  if (name == null || !context.mounted) return;
  final crew = Services.of(context).crew;
  final c = await crew.createChallenge(
    title: draft.title,
    kind: duel ? CrewChallengeKind.duel : CrewChallengeKind.goal,
    metric: draft.metric,
    exercise: draft.exercise,
    goal: draft.goal,
    length: Duration(days: draft.days),
    creatorName: name,
  );
  if (!context.mounted) return;
  // Friends in the room get it on the next Nearby sync; others by message.
  await Services.of(context).nearby.refreshBundle();
  if (!context.mounted) return;
  await shareCrewCode(
    context,
    message: duel
        ? '$name challenged you to a ${exerciseName(c.exercise!)} duel on RepUp. '
              'Best single set in ${draft.days} day${draft.days == 1 ? '' : 's'} wins.'
        : 'Join my RepUp challenge: ${c.title}',
    code: crew.inviteCode(c),
  );
}

String formatChallengeValue(CrewChallenge c, int value) {
  final timed = c.exercise != null && exerciseInfo(kind: c.exercise!).isTimed;
  return switch (c.metric) {
    CrewMetric.reps => '$value reps',
    CrewMetric.holdSeconds => formatClock(value * 1000),
    CrewMetric.bestSet => timed ? formatClock(value * 1000) : '$value reps',
  };
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('What should your crew call you?'),
    content: TextField(
      key: const Key('crew-name'),
      controller: _name,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.words,
      decoration: const InputDecoration(hintText: 'Your name'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel', style: TextStyle(color: Luxe.stone)),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, _name.text),
        child: const Text('Save'),
      ),
    ],
  );
}

class _AddCodeDialog extends StatefulWidget {
  const _AddCodeDialog();

  @override
  State<_AddCodeDialog> createState() => _AddCodeDialogState();
}

class _AddCodeDialogState extends State<_AddCodeDialog> {
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _paste(onlyIfCode: true);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste({bool onlyIfCode = false}) async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text ?? '';
      if (!mounted || text.isEmpty) return;
      if (onlyIfCode && !CrewCodec.containsCode(text)) return;
      setState(() => _text.text = text);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add from a message'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Paste the message a friend sent: a crew card, workout, invite or score.',
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('crew-code-field'),
          controller: _text,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            hintText: 'REPUP1.…',
            suffixIcon: IconButton(
              tooltip: 'Paste',
              icon: const Icon(Icons.content_paste_rounded, color: Luxe.stone),
              onPressed: _paste,
            ),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel', style: TextStyle(color: Luxe.stone)),
      ),
      TextButton(
        key: const Key('crew-code-add'),
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Add'),
      ),
    ],
  );
}

class _ChallengeDraft {
  const _ChallengeDraft({
    required this.title,
    required this.metric,
    required this.exercise,
    required this.goal,
    required this.days,
  });
  final String title;
  final CrewMetric metric;
  final ExerciseKind? exercise;
  final int goal;
  final int days;
}

class _ChallengeDialog extends StatefulWidget {
  const _ChallengeDialog({required this.duel});
  final bool duel;

  @override
  State<_ChallengeDialog> createState() => _ChallengeDialogState();
}

class _ChallengeDialogState extends State<_ChallengeDialog> {
  final _exercises = listExercises();
  ExerciseKind? _exercise = ExerciseKind.squat;
  final _goal = TextEditingController(text: '300');
  final _title = TextEditingController();
  late int _days = widget.duel ? 1 : 7;

  @override
  void dispose() {
    _goal.dispose();
    _title.dispose();
    super.dispose();
  }

  bool get _timed =>
      _exercise != null && exerciseInfo(kind: _exercise!).isTimed;

  void _submit() {
    final goal = int.tryParse(_goal.text.trim()) ?? 0;
    if (!widget.duel && goal <= 0) return;
    final ex = _exercise;
    final metric = widget.duel
        ? CrewMetric.bestSet
        : _timed
        ? CrewMetric.holdSeconds
        : CrewMetric.reps;
    final exName = ex == null ? 'reps' : exerciseName(ex).toLowerCase();
    final title = _title.text.trim().isNotEmpty
        ? _title.text.trim()
        : widget.duel
        ? '${exerciseName(ex!)} duel'
        : _timed
        ? '$goal s of $exName in $_days days'
        : ex == null
        ? '$goal reps in $_days days'
        : '$goal $exName in $_days days';
    Navigator.pop(
      context,
      _ChallengeDraft(
        title: title,
        metric: metric,
        exercise: ex,
        goal: widget.duel ? 0 : goal,
        days: _days,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dayOptions = widget.duel ? const [1, 3, 7] : const [1, 3, 7, 14, 30];
    return AlertDialog(
      title: Text(widget.duel ? 'Duel' : 'Challenge'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.duel)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('The best single set wins.'),
              ),
            DropdownButtonFormField<ExerciseKind?>(
              initialValue: _exercise,
              isExpanded: true,
              dropdownColor: Luxe.raised,
              decoration: const InputDecoration(labelText: 'Movement'),
              items: [
                if (!widget.duel)
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Any movement'),
                  ),
                for (final e in _exercises)
                  DropdownMenuItem(value: e.kind, child: Text(e.name)),
              ],
              onChanged: (v) => setState(() {
                _exercise = v;
                if (v != null && exerciseInfo(kind: v).isTimed) {
                  _goal.text = '600';
                }
              }),
            ),
            if (!widget.duel) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('crew-goal'),
                controller: _goal,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: _timed ? 'Goal (seconds)' : 'Goal (reps)',
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Name (optional)'),
            ),
            const Eyebrow('Length'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final d in dayOptions)
                  LuxeChoice(
                    label: d == 1 ? '1 day' : '$d days',
                    selected: _days == d,
                    onTap: () => setState(() => _days = d),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel', style: TextStyle(color: Luxe.stone)),
        ),
        TextButton(
          key: const Key('crew-challenge-create'),
          onPressed: _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
