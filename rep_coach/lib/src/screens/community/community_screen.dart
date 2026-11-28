import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../rust/api/exercises.dart';
import '../../rust/api/types.dart';
import '../../services/social_api.dart';
import '../../util/exercise_ui.dart';
import 'community_pages.dart';
import 'community_widgets.dart';
import 'crew_view.dart';

/// Community tab. "Crew" works without any server (share codes between
/// friends); "Online" uses a RepUp community server.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, required this.refresh});
  final ValueNotifier<int> refresh;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  /// `null` follows the account: Online when signed in, Crew otherwise.
  bool? _online;

  void _setOnline(bool online) => setState(() => _online = online);

  @override
  Widget build(BuildContext context) {
    final social = Services.of(context).social;
    return ListenableBuilder(
      listenable: social,
      builder: (context, _) {
        final online = _online ?? social.signedIn;
        final title = SegmentedButton<bool>(
          key: const Key('community-mode'),
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('Crew'),
              icon: Icon(Icons.groups),
            ),
            ButtonSegment(
              value: true,
              label: Text('Online'),
              icon: Icon(Icons.public),
            ),
          ],
          selected: {online},
          onSelectionChanged: (s) => _setOnline(s.first),
        );
        if (!online) {
          return Scaffold(
            appBar: AppBar(title: title),
            body: CrewView(refresh: widget.refresh),
          );
        }
        if (!social.signedIn) {
          return Scaffold(
            appBar: AppBar(title: title),
            body: const AuthPanel(),
          );
        }
        return DefaultTabController(
          length: 4,
          child: Scaffold(
            appBar: AppBar(
              title: title,
              actions: [
                IconButton(
                  tooltip: 'Find people',
                  icon: const Icon(Icons.person_search),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const FindPeopleScreen(),
                    ),
                  ),
                ),
              ],
              bottom: const TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Feed'),
                  Tab(text: 'Challenges'),
                  Tab(text: 'Leaderboards'),
                  Tab(text: 'Duels'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _FeedTab(
                  refresh: widget.refresh,
                  onUseCrew: () => _setOnline(false),
                ),
                _ChallengesTab(refresh: widget.refresh),
                const _LeaderboardTab(),
                _DuelsTab(refresh: widget.refresh),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FeedTab extends StatefulWidget {
  const _FeedTab({required this.refresh, required this.onUseCrew});
  final Listenable refresh;
  final VoidCallback onUseCrew;

  @override
  State<_FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends State<_FeedTab> {
  final List<Activity> _items = [];
  bool _loading = false;
  bool _done = false;
  String? _error;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    widget.refresh.addListener(_reload);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    widget.refresh.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    _items.clear();
    _done = false;
    final services = Services.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final posted = await services.flushPendingPosts();
    if (posted > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Posted $posted saved workout${posted == 1 ? '' : 's'} 🎉',
          ),
        ),
      );
    }
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _done || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await Services.of(context).social.api!
          .feed(before: _items.isEmpty ? null : _items.last.id);
      _items.addAll(page);
      _done = page.length < 20;
      _offline = false;
    } catch (e) {
      _error = e is ApiException ? e.message : '$e';
      _offline = e is ApiException && e.status == 0;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 400) _more();
          return false;
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            if (_offline) ...[
              const SizedBox(height: 8),
              const Text(
                'Can\'t reach the server. Crew mode works without one: '
                'friends, challenges and duels over any chat app.',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: widget.onUseCrew,
                icon: const Icon(Icons.groups),
                label: const Text('Use Crew instead'),
              ),
            ],
            if (_items.isEmpty && !_loading)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Text(
                  'Your feed is empty.\nFinish a workout and tap "Post to community", or find friends to follow with 🔍.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60),
                ),
              ),
            for (final a in _items)
              ActivityCard(
                key: ValueKey(a.id),
                activity: a,
                onUser: (u) => openProfile(context, u),
                onOpen: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ActivityDetailScreen(activity: a),
                  ),
                ),
              ),
            if (_loading && _items.isNotEmpty)
              const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
    );
  }
}

class _ChallengesTab extends StatelessWidget {
  const _ChallengesTab({required this.refresh});
  final Listenable refresh;

  @override
  Widget build(BuildContext context) {
    final api = Services.of(context).social.api!;
    return AsyncView<List<Challenge>>(
      refresh: refresh,
      load: api.challenges,
      builder: (context, challenges, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final c in challenges)
              _ChallengeCard(
                challenge: c,
                onJoin: () async {
                  try {
                    await api.joinChallenge(c.id);
                    await reload();
                  } catch (e) {
                    if (context.mounted) showError(context, e);
                  }
                },
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final c = await showCreateChallengeDialog(context);
                if (c != null) await reload();
              },
              icon: const Icon(Icons.add),
              label: const Text('Create a challenge'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({required this.challenge, required this.onJoin});
  final Challenge challenge;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final c = challenge;
    final kind = c.exercise == null ? null : exerciseFromApi(c.exercise!);
    final color = kind == null ? const Color(0xFF00C2A8) : exerciseColor(kind);
    final daysLeft = c.endsAt.difference(DateTime.now()).inHours / 24;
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
                Icon(
                  kind == null ? Icons.emoji_events : exerciseIcon(kind),
                  color: color,
                ),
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
                if (c.official)
                  const Chip(
                    label: Text('Official'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(c.description, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 10),
            if (c.joined) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: c.fraction,
                  minHeight: 10,
                  color: color,
                  backgroundColor: Colors.white10,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${c.format(c.myProgress)} of ${c.format(c.goal)}${c.fraction >= 1 ? ' · Complete! 🎉' : ''}',
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${c.members} joined · ${daysLeft < 1 ? '${(daysLeft * 24).ceil()} h' : '${daysLeft.ceil()} days'} left',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),

                if (!c.joined)
                  FilledButton.tonal(
                    onPressed: onJoin,
                    // The theme's full-width minimum size doesn't fit in a Row.
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(88, 40),
                    ),
                    child: const Text('Join'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LeaderboardTab extends StatefulWidget {
  const _LeaderboardTab();

  @override
  State<_LeaderboardTab> createState() => _LeaderboardTabState();
}

class _LeaderboardTabState extends State<_LeaderboardTab> {
  ExerciseKind? _exercise = ExerciseKind.squat;
  String _period = 'week';
  String _metric = 'total';
  String _scope = 'global';
  final _refresh = ValueNotifier(0);

  @override
  void dispose() {
    _refresh.dispose();
    super.dispose();
  }

  void _set(VoidCallback f) {
    setState(f);
    _refresh.value++;
  }

  @override
  Widget build(BuildContext context) {
    final api = Services.of(context).social.api!;
    final exercises = listExercises();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              DropdownButton<ExerciseKind?>(
                isExpanded: true,
                value: _exercise,
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('All exercises'),
                  ),
                  for (final e in exercises)
                    DropdownMenuItem(value: e.kind, child: Text(e.name)),
                ],
                onChanged: (v) => _set(() => _exercise = v),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (v, l) in const [
                      ('week', 'Week'),
                      ('month', 'Month'),
                      ('all', 'All time'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(l),
                          selected: _period == v,
                          onSelected: (_) => _set(() => _period = v),
                        ),
                      ),
                    const SizedBox(width: 8),
                    for (final (v, l) in const [
                      ('total', 'Most'),
                      ('best', 'Best set'),
                      ('form', 'Form'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(l),
                          selected: _metric == v,
                          onSelected: (_) => _set(() => _metric = v),
                        ),
                      ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Friends'),
                      selected: _scope == 'following',
                      onSelected: (on) =>
                          _set(() => _scope = on ? 'following' : 'global'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AsyncView<Leaderboard>(
            key: ValueKey('$_exercise$_period$_metric$_scope'),
            refresh: _refresh,
            load: () => api.leaderboard(
              exercise: _exercise,
              period: _period,
              metric: _metric,
              scope: _scope,
            ),
            builder: (context, lb, reload) {
              if (lb.entries.isEmpty) {
                return const Center(
                  child: Text(
                    'No one on the board yet. Be the first!',
                    style: TextStyle(color: Colors.white60),
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: reload,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final e in lb.entries)
                      _EntryTile(entry: e, metric: _metric),
                    if (lb.me != null) ...[
                      const Divider(),
                      _EntryTile(entry: lb.me!, metric: _metric),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.metric});
  final LeaderboardEntry entry;
  final String metric;

  @override
  Widget build(BuildContext context) {
    final medal = switch (entry.rank) {
      1 => '🥇',
      2 => '🥈',
      3 => '🥉',
      _ => '#${entry.rank}',
    };
    final value = metric == 'form'
        ? '${entry.value.round()}%'
        : entry.value.round().toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: entry.isMe ? const Color(0x3300C2A8) : const Color(0xFF161C22),
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          leading: SizedBox(
            width: 40,
            child: Center(
              child: Text(
                medal,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          title: Row(
            children: [
              Avatar(user: entry.user, radius: 14),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  entry.user.displayName,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          trailing: Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          onTap: () => openProfile(context, entry.user.username),
        ),
      ),
    );
  }
}

class _DuelsTab extends StatelessWidget {
  const _DuelsTab({required this.refresh});
  final Listenable refresh;

  @override
  Widget build(BuildContext context) {
    final api = Services.of(context).social.api!;
    return AsyncView<List<Duel>>(
      refresh: refresh,
      load: api.duels,
      builder: (context, duels, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              onPressed: () async {
                await showDuelDialog(context);
                await reload();
              },
              icon: const Text('⚔️'),
              label: const Text('Challenge a friend'),
            ),
            const SizedBox(height: 12),
            if (duels.isEmpty)
              const Text(
                'No duels yet. Pick a rival and an exercise: best single set wins.',
                style: TextStyle(color: Colors.white60),
              ),
            for (final d in duels)
              _DuelCard(
                duel: d,
                onRespond: (accept) async {
                  try {
                    await api.respondDuel(d.id, accept: accept);
                    await reload();
                  } catch (e) {
                    if (context.mounted) showError(context, e);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _DuelCard extends StatelessWidget {
  const _DuelCard({required this.duel, required this.onRespond});
  final Duel duel;
  final void Function(bool accept) onRespond;

  @override
  Widget build(BuildContext context) {
    final d = duel;
    final kind = exerciseFromApi(d.exercise);
    final status = switch (d.status) {
      'pending' =>
        d.youAreChallenger
            ? 'Waiting for @${d.rival.username}'
            : '@${d.rival.username} challenged you!',
      'active' => 'Live · ${timeLeft(d.endsAt)} left',
      'finished' =>
        d.winner == null
            ? 'Draw'
            : (d.winner == d.you.username ? 'You won! 🏆' : '@${d.winner} won'),
      'declined' => 'Declined',
      _ => d.status,
    };
    final live = d.status == 'active' || d.status == 'finished';
    return Card(
      color: const Color(0xFF161C22),
      margin: const EdgeInsets.only(top: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              '${kind == null ? d.exercise : exerciseName(kind)} duel',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Avatar(user: d.you),
                      const Text('You'),
                    ],
                  ),
                ),
                Text(
                  live ? '${d.yourScore}  –  ${d.rivalScore}' : 'VS',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Avatar(user: d.rival),
                      Text(
                        '@${d.rival.username}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(status, style: const TextStyle(color: Colors.white70)),
            if (d.status == 'pending' && !d.youAreChallenger) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => onRespond(false),
                      child: const Text('Decline'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => onRespond(true),
                      child: const Text('Accept'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
