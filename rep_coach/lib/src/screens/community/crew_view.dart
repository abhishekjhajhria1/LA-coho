import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../rust/api/exercises.dart';
import '../../rust/api/types.dart';
import '../../services/crew.dart';
import '../../services/history_store.dart';
import '../../util/exercise_ui.dart';

/// The serverless community: friends, challenges, duels and a feed, all
/// exchanged as share codes over any messaging app.
class CrewView extends StatefulWidget {
  const CrewView({super.key, required this.refresh});
  final Listenable refresh;

  @override
  State<CrewView> createState() => _CrewViewState();
}

enum _Board { week, allTime, streak, level }

class _CrewViewState extends State<CrewView> {
  List<WorkoutRecord> _records = const [];
  ProgressReport? _report;
  _Board _board = _Board.week;

  @override
  void initState() {
    super.initState();
    widget.refresh.addListener(_load);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void dispose() {
    widget.refresh.removeListener(_load);
    super.dispose();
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

  Future<void> _shareCard() async {
    final name = await ensureCrewName(context);
    if (name == null || !mounted) return;
    final services = Services.of(context);
    final report = await services.progress.report();
    final code = services.crew.cardCode(name: name, report: report);
    if (!mounted) return;
    await shareCrewCode(
      context,
      message: 'Join my RepUp crew 💪 Let\'s train together!',
      code: code,
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = Services.of(context);
    final crew = services.crew;
    return ListenableBuilder(
      listenable: crew,
      builder: (context, _) {
        final myName = crewDisplayName(context);
        final members = crew.members;
        final challenges = crew.challenges();
        final feed = crew.feed;
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (members.isEmpty) const _Intro(),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('crew-share-card'),
                      onPressed: _shareCard,
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Share my code'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('crew-add-code'),
                      onPressed: () => showAddCodeDialog(context),
                      icon: const Icon(Icons.download),
                      label: const Text('Add a code'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _MembersRow(members: members, myName: myName),
              const SizedBox(height: 20),
              _Header(
                'Challenges & duels',
                trailing: [
                  IconButton.filledTonal(
                    key: const Key('crew-new-duel'),
                    tooltip: 'Duel a friend',
                    onPressed: () =>
                        showCrewChallengeDialog(context, duel: true),
                    icon: const Icon(Icons.sports_mma),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const Key('crew-new-challenge'),
                    tooltip: 'New challenge',
                    onPressed: () => showCrewChallengeDialog(context),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              if (challenges.isEmpty)
                const _Empty(
                  'Start a challenge ("500 squats this week") or duel a friend '
                  'to the best single set. Send them the invite code.',
                ),
              for (final c in challenges)
                _CrewChallengeCard(
                  key: ValueKey('crew-challenge-${c.id}'),
                  challenge: c,
                  standings: crew.standings(
                    c,
                    myName: myName,
                    myRecords: _records,
                  ),
                ),
              const SizedBox(height: 20),
              _Header('Crew leaderboard'),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (b, label) in const [
                      (_Board.week, 'Reps · 7 days'),
                      (_Board.allTime, 'Reps · all time'),
                      (_Board.streak, 'Streak'),
                      (_Board.level, 'Level'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: _board == b,
                          onSelected: (_) => setState(() => _board = b),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ..._leaderboard(crew, myName),
              const SizedBox(height: 20),
              _Header('Crew feed'),
              if (feed.isEmpty)
                const _Empty(
                  'Finish a workout and tap "Share with your crew". Workouts '
                  'your friends send you show up here.',
                ),
              for (final w in feed)
                _CrewWorkoutTile(workout: w, isMe: w.memberId == crew.myId),
            ],
          ),
        );
      },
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
        _StandingTile(
          rank: i + 1,
          standing: row,
          value: _board == _Board.level
              ? 'Lv ${row.value}'
              : '${row.value} $unit',
        ),
      if (rows.length == 1)
        const _Empty(
          'Add friends to see how you stack up. Their stats update every '
          'time they send you a fresh code.',
        ),
    ];
  }
}

/// The name friends see, or a friendly default.
String crewDisplayName(BuildContext context) {
  final profile = Services.of(context).social.profile;
  if (profile.name.trim().isNotEmpty) return profile.name.trim();
  return profile.username ?? 'Me';
}

/// Asks for a display name the first time something is shared.
Future<String?> ensureCrewName(BuildContext context) async {
  final social = Services.of(context).social;
  final current = social.profile.name.trim();
  if (current.isNotEmpty) return current;
  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _NameDialog(),
  );
  if (name == null || name.trim().isEmpty) return null;
  await social.updateProfile(social.profile.copyWith(name: name.trim()));
  return name.trim();
}

/// Shares [code] with a short explanation through the system share sheet,
/// falling back to the clipboard.
Future<void> shareCrewCode(
  BuildContext context, {
  required String message,
  required String code,
}) async {
  final services = Services.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final text =
      '$message\n\n$code\n\n'
      'Open RepUp → Community → Crew → "Add a code" and paste this message.';
  try {
    await services.shareText(text);
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      const SnackBar(content: Text('Code copied. Paste it into any chat.')),
    );
  }
}

/// Lets the user paste a message containing share codes.
Future<void> showAddCodeDialog(BuildContext context) async {
  final text = await showDialog<String>(
    context: context,
    builder: (_) => const _AddCodeDialog(),
  );
  if (text == null || !context.mounted) return;
  final result = await Services.of(context).crew.importText(text);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          result.isEmpty
              ? 'No RepUp code found. Paste the whole message your friend sent.'
              : result.messages.join('\n'),
        ),
      ),
    );
}

/// Creates a challenge (or a duel) and offers to send the invite.
Future<void> showCrewChallengeDialog(
  BuildContext context, {
  bool duel = false,
}) async {
  final draft = await showDialog<_ChallengeDraft>(
    context: context,
    builder: (_) => _CrewChallengeDialog(duel: duel),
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
  await shareCrewCode(
    context,
    message: duel
        ? '⚔️ $name challenged you to a ${exerciseName(c.exercise!)} duel on RepUp! Best single set in ${draft.days} day${draft.days == 1 ? '' : 's'} wins.'
        : '🏁 Join my RepUp challenge: ${c.title}',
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

Color _memberColor(String id) =>
    avatarColors[id.hashCode.abs() % avatarColors.length];

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF14463F), Color(0xFF161C22)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Train with your crew',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          SizedBox(height: 6),
          Text(
            'No account, no server, works offline. Swap codes over WhatsApp, '
            'SMS or any chat app:',
            style: TextStyle(color: Colors.white70),
          ),
          SizedBox(height: 10),
          Text('1.  Share your code with friends'),
          Text('2.  Add the codes they send back'),
          Text('3.  Compete in challenges, duels and the leaderboard'),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text, {this.trailing = const []});
  final String text;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        ...trailing,
      ],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(text, style: const TextStyle(color: Colors.white54)),
  );
}

class _MembersRow extends StatelessWidget {
  const _MembersRow({required this.members, required this.myName});
  final List<CrewMember> members;
  final String myName;

  @override
  Widget build(BuildContext context) {
    final crew = Services.of(context).crew;
    Widget person(String id, String name, {CrewMember? member}) => Padding(
      padding: const EdgeInsets.only(right: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(32),
        onTap: member == null ? null : () => _showMember(context, member),
        child: SizedBox(
          width: 60,
          child: Column(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: _memberColor(id),
                child: Text(
                  name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      height: 76,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          person(crew.myId, 'You'),
          for (final m in members) person(m.id, m.name, member: m),
        ],
      ),
    );
  }

  void _showMember(BuildContext context, CrewMember m) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.name,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                m.updatedAt.millisecondsSinceEpoch == 0
                    ? 'Ask ${m.name} for their code to see their stats.'
                    : 'Level ${m.level}${m.levelName.isEmpty ? '' : ' · ${m.levelName}'} · '
                          '${m.totalReps} reps · ${m.workouts} workouts · '
                          '🔥 ${m.streakDays} days\n'
                          'Updated ${timeAgo(m.updatedAt)}',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetContext);
                  await Services.of(context).crew.removeMember(m.id);
                },
                icon: const Icon(Icons.person_remove_outlined),
                label: Text('Remove ${m.name} from crew'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StandingTile extends StatelessWidget {
  const _StandingTile({
    required this.rank,
    required this.standing,
    required this.value,
  });
  final int rank;
  final CrewStanding standing;
  final String value;

  @override
  Widget build(BuildContext context) {
    const medals = ['🥇', '🥈', '🥉'];
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: standing.isMe
            ? const Color(0x2200C2A8)
            : const Color(0xFF161C22),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(
              rank <= 3 ? medals[rank - 1] : '#$rank',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: Text(
              standing.isMe ? '${standing.name} (you)' : standing.name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _CrewChallengeCard extends StatelessWidget {
  const _CrewChallengeCard({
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
    final color = c.exercise == null
        ? const Color(0xFF00C2A8)
        : exerciseColor(c.exercise!);
    final me = standings.firstWhere((s) => s.isMe);
    final leader = standings.first;
    final tie = standings.length > 1 && standings[1].value == leader.value;
    final String status;
    if (active) {
      status = '${timeLeft(c.end, now: now)} left';
    } else if (leader.value == 0 || tie) {
      status = 'Finished · draw';
    } else {
      status = leader.isMe
          ? 'Finished · you won 🏆'
          : 'Finished · ${leader.name} won';
    }
    final what = [
      if (c.exercise != null) exerciseName(c.exercise!) else 'Any exercise',
      switch (c.metric) {
        CrewMetric.reps => 'total reps',
        CrewMetric.holdSeconds => 'total time',
        CrewMetric.bestSet => 'best set wins',
      },
      if (!duel && c.goal > 0) 'goal ${formatChallengeValue(c, c.goal)}',
    ].join(' · ');

    return Card(
      color: const Color(0xFF161C22),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(duel ? Icons.sports_mma : Icons.flag, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (_) => crew.removeChallenge(c.id),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'remove', child: Text('Remove')),
                  ],
                ),
              ],
            ),
            Text(what, style: const TextStyle(color: Colors.white70)),
            Text(
              status,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            if (!duel && c.goal > 0) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (me.value / c.goal).clamp(0.0, 1.0),
                  minHeight: 10,
                  color: color,
                  backgroundColor: Colors.white10,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${formatChallengeValue(c, me.value)} of ${formatChallengeValue(c, c.goal)}'
                '${me.value >= c.goal ? ' · Complete! 🎉' : ''}',
              ),
            ],
            const SizedBox(height: 10),
            for (final (i, s) in standings.take(5).indexed)
              _StandingTile(
                rank: i + 1,
                standing: s,
                value: formatChallengeValue(c, s.value),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => shareCrewCode(
                      context,
                      message: duel
                          ? '⚔️ Duel me on RepUp: ${c.title}'
                          : '🏁 Join my RepUp challenge: ${c.title}',
                      code: crew.inviteCode(c),
                    ),
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Invite'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () async {
                      final name = await ensureCrewName(context);
                      if (name == null || !context.mounted) return;
                      await shareCrewCode(
                        context,
                        message:
                            '📊 My score in "${c.title}": ${formatChallengeValue(c, me.value)}',
                        code: crew.resultCode(c, name: name, value: me.value),
                      );
                    },
                    icon: const Icon(Icons.send),
                    label: const Text('Send my score'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CrewWorkoutTile extends StatelessWidget {
  const _CrewWorkoutTile({required this.workout, required this.isMe});
  final CrewWorkout workout;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final w = workout;
    final timed = w.holdMs > 0 && w.reps == 0;
    final big = timed ? formatClock(w.holdMs) : '${w.reps} reps';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF161C22),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: exerciseColor(w.exercise).withValues(alpha: 0.2),
            child: Icon(
              exerciseIcon(w.exercise),
              color: exerciseColor(w.exercise),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${isMe ? 'You' : w.name} · $big ${exerciseName(w.exercise)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  [
                    if (!timed && w.quality > 0) 'form ${w.quality.round()}%',
                    if (w.calories > 0) '${w.calories.round()} kcal',
                    timeAgo(w.at),
                  ].join(' · '),
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
                if (w.caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(w.caption),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
        child: const Text('Cancel'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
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
    title: const Text('Add a code'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Paste the message a friend sent you. It can be a crew card, a '
          'workout, a challenge invite or a score.',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('crew-code-field'),
          controller: _text,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            hintText: 'REPUP1.…',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: 'Paste',
              icon: const Icon(Icons.content_paste),
              onPressed: _paste,
            ),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('crew-code-add'),
        style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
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

class _CrewChallengeDialog extends StatefulWidget {
  const _CrewChallengeDialog({required this.duel});
  final bool duel;

  @override
  State<_CrewChallengeDialog> createState() => _CrewChallengeDialogState();
}

class _CrewChallengeDialogState extends State<_CrewChallengeDialog> {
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
      title: Text(widget.duel ? 'Duel a friend' : 'New crew challenge'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.duel)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Best single set wins. You\'ll send the invite next.',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            DropdownButtonFormField<ExerciseKind?>(
              initialValue: _exercise,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Exercise'),
              items: [
                if (!widget.duel)
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Any exercise (all reps)'),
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
              const SizedBox(height: 8),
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
            const SizedBox(height: 8),
            TextField(
              controller: _title,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Name (optional)'),
            ),
            const Text('Length'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final d in dayOptions)
                  ChoiceChip(
                    label: Text(d == 1 ? '1 day' : '$d days'),
                    selected: _days == d,
                    onSelected: (_) => setState(() => _days = d),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('crew-challenge-create'),
          style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
          onPressed: _submit,
          child: Text(widget.duel ? 'Create & invite' : 'Create'),
        ),
      ],
    );
  }
}
