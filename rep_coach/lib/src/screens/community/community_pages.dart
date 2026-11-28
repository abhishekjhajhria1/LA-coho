import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../rust/api/exercises.dart';
import '../../rust/api/types.dart';
import '../../services/profile_store.dart';
import '../../services/social_api.dart';
import '../../util/exercise_ui.dart';
import 'community_widgets.dart';

/// Sign up or log in to a Rep Coach community server.
class AuthPanel extends StatefulWidget {
  const AuthPanel({super.key});

  @override
  State<AuthPanel> createState() => _AuthPanelState();
}

class _AuthPanelState extends State<AuthPanel> {
  final _server = TextEditingController();
  final _username = TextEditingController();
  final _displayName = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = true;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_server.text.isEmpty) {
      final p = Services.of(context).social.profile;
      _server.text = p.serverUrl.isNotEmpty
          ? p.serverUrl
          : PrefsProfileStore.defaultServer;
      if (_displayName.text.isEmpty) _displayName.text = p.name;
    }
  }

  @override
  void dispose() {
    for (final c in [_server, _username, _displayName, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final social = Services.of(context).social;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = _server.text.trim();
      if (!url.startsWith('http')) {
        throw ApiException(
          0,
          'Enter the server address, e.g. https://repcoach.example.com',
        );
      }
      if (_signUp) {
        await social.register(
          url,
          _username.text,
          _displayName.text.isEmpty ? _username.text : _displayName.text,
          _password.text,
        );
      } else {
        await social.login(url, _username.text, _password.text);
      }
    } catch (e) {
      setState(() => _error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('🤝', style: TextStyle(fontSize: 48)),
        const Text(
          'Join the Rep Coach community',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        const Text(
          'Share workouts, hype your friends, climb leaderboards, join weekly challenges and '
          'duel your mates. The community runs on a server you, your gym or your friends host.',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 20),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Sign up')),
            ButtonSegment(value: false, label: Text('Log in')),
          ],
          selected: {_signUp},
          onSelectionChanged: (s) => setState(() => _signUp = s.first),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _server,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Server',
            hintText: 'https://repcoach.example.com',
            prefixIcon: Icon(Icons.dns_outlined),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _username,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Username',
            prefixIcon: Icon(Icons.alternate_email),
          ),
        ),
        if (_signUp) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _displayName,
            decoration: const InputDecoration(
              labelText: 'Display name',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: InputDecoration(
            labelText: 'Password',
            helperText: _signUp ? 'At least 8 characters' : null,
            prefixIcon: const Icon(Icons.lock_outline),
          ),
          onSubmitted: (_) => _submit(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(
            _busy ? 'Please wait…' : (_signUp ? 'Create account' : 'Log in'),
          ),
        ),
      ],
    );
  }
}

/// One workout with its comments.
class ActivityDetailScreen extends StatefulWidget {
  const ActivityDetailScreen({super.key, required this.activity});
  final Activity activity;

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  final _comment = TextEditingController();
  List<Comment>? _comments;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comments == null) _load();
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = await Services.of(context).social.api!
          .comments(widget.activity.id);
      if (mounted) setState(() => _comments = c);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _send() async {
    final text = _comment.text.trim();
    if (text.isEmpty) return;
    try {
      final c = await Services.of(context).social.api!
          .addComment(widget.activity.id, text);
      _comment.clear();
      if (mounted) setState(() => _comments = c);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final comments = _comments;
    return Scaffold(
      appBar: AppBar(title: const Text('Workout')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ActivityCard(
                  activity: widget.activity,
                  onUser: (u) => openProfile(context, u),
                ),
                const Text(
                  'Comments',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 8),
                if (comments == null)
                  const Center(child: CircularProgressIndicator())
                else if (comments.isEmpty)
                  const Text(
                    'Be the first to cheer them on!',
                    style: TextStyle(color: Colors.white60),
                  )
                else
                  for (final c in comments)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Avatar(user: c.user, radius: 16),
                      title: Text(
                        c.user.displayName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(c.body),
                      trailing: Text(
                        timeAgo(c.createdAt),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white54,
                        ),
                      ),
                    ),
              ],
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _comment,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        hintText: 'Say something nice…',
                        counterText: '',
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Send',
                    onPressed: _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void openProfile(BuildContext context, String username) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => UserProfileScreen(username: username),
    ),
  );
}

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key, required this.username});
  final String username;

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final _refresh = ValueNotifier(0);

  @override
  void dispose() {
    _refresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = Services.of(context).social.api!;
    return Scaffold(
      appBar: AppBar(title: Text('@${widget.username}')),
      body: AsyncView<(Profile, List<Activity>)>(
        refresh: _refresh,
        load: () async => (
          await api.profile(widget.username),
          await api.userActivities(widget.username),
        ),
        builder: (context, data, reload) {
          final (p, activities) = data;
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Avatar(user: p.user, radius: 36),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.user.displayName,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (p.bio.isNotEmpty)
                            Text(
                              p.bio,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          const SizedBox(height: 4),
                          Text(
                            '${p.followers} followers · ${p.following} following',
                            style: const TextStyle(color: Colors.white60),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _Num('${p.stats.workouts}', 'workouts'),
                    _Num('${p.stats.totalReps}', 'reps'),
                    _Num('${p.stats.weekReps}', 'this week'),
                  ],
                ),
                if (!p.isMe) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            try {
                              await api.follow(
                                p.user.username,
                                follow: !p.isFollowing,
                              );
                              _refresh.value++;
                            } catch (e) {
                              if (context.mounted) showError(context, e);
                            }
                          },
                          child: Text(p.isFollowing ? 'Following ✓' : 'Follow'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => showDuelDialog(
                            context,
                            opponent: p.user.username,
                          ),
                          icon: const Text('⚔️'),
                          label: const Text('Duel'),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                for (final a in activities)
                  ActivityCard(
                    activity: a,
                    onOpen: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ActivityDetailScreen(activity: a),
                      ),
                    ),
                  ),
                if (activities.isEmpty)
                  const Text(
                    'No workouts shared yet.',
                    style: TextStyle(color: Colors.white60),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Num extends StatelessWidget {
  const _Num(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        ),
      ],
    ),
  );
}

/// Search for people to follow.
class FindPeopleScreen extends StatefulWidget {
  const FindPeopleScreen({super.key});

  @override
  State<FindPeopleScreen> createState() => _FindPeopleScreenState();
}

class _FindPeopleScreenState extends State<FindPeopleScreen> {
  List<UserSummary> _results = const [];
  String _query = '';

  Future<void> _search(String q) async {
    _query = q;
    if (q.trim().length < 2) {
      setState(() => _results = const []);
      return;
    }
    try {
      final r = await Services.of(context).social.api!.search(q.trim());
      if (mounted && q == _query) setState(() => _results = r);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Find people')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Search by name or username',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: _search,
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final u in _results)
                  ListTile(
                    leading: Avatar(user: u),
                    title: Text(u.displayName),
                    subtitle: Text('@${u.username}'),
                    onTap: () => openProfile(context, u.username),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showDuelDialog(BuildContext context, {String? opponent}) async {
  final api = Services.of(context).social.api!;
  final created = await showDialog<Duel>(
    context: context,
    builder: (context) => _DuelDialog(api: api, opponent: opponent),
  );
  if (created != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Duel sent to @${created.opponent.username} ⚔️')),
    );
  }
}

class _DuelDialog extends StatefulWidget {
  const _DuelDialog({required this.api, this.opponent});
  final SocialApi api;
  final String? opponent;

  @override
  State<_DuelDialog> createState() => _DuelDialogState();
}

class _DuelDialogState extends State<_DuelDialog> {
  late final _opponent = TextEditingController(text: widget.opponent ?? '');
  ExerciseKind _exercise = ExerciseKind.pushUp;
  int _hours = 24;
  String? _error;

  @override
  void dispose() {
    _opponent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exercises = listExercises();
    return AlertDialog(
      title: const Text('⚔️ Challenge to a duel'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Best single set wins.',
            style: TextStyle(color: Colors.white60),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _opponent,
            decoration: const InputDecoration(labelText: 'Opponent username'),
          ),
          const SizedBox(height: 8),
          DropdownButton<ExerciseKind>(
            isExpanded: true,
            value: _exercise,
            items: [
              for (final e in exercises)
                DropdownMenuItem(value: e.kind, child: Text(e.name)),
            ],
            onChanged: (v) => setState(() => _exercise = v ?? _exercise),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final h in const [1, 24, 72, 168])
                ChoiceChip(
                  label: Text(h < 24 ? '${h}h' : '${h ~/ 24}d'),
                  selected: _hours == h,
                  onSelected: (_) => setState(() => _hours = h),
                ),
            ],
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              final d = await widget.api.createDuel(
                opponent: _opponent.text.trim(),
                exercise: _exercise,
                hours: _hours,
              );
              if (context.mounted) Navigator.pop(context, d);
            } catch (e) {
              setState(() => _error = e is ApiException ? e.message : '$e');
            }
          },
          child: const Text('Send'),
        ),
      ],
    );
  }
}

Future<Challenge?> showCreateChallengeDialog(BuildContext context) {
  final api = Services.of(context).social.api!;
  return showDialog<Challenge>(
    context: context,
    builder: (_) => _ChallengeDialog(api: api),
  );
}

class _ChallengeDialog extends StatefulWidget {
  const _ChallengeDialog({required this.api});
  final SocialApi api;

  @override
  State<_ChallengeDialog> createState() => _ChallengeDialogState();
}

class _ChallengeDialogState extends State<_ChallengeDialog> {
  final _title = TextEditingController();
  final _goal = TextEditingController(text: '100');
  ExerciseKind? _exercise = ExerciseKind.squat;
  String _metric = 'reps';
  int _days = 7;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _goal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final exercises = listExercises();
    return AlertDialog(
      title: const Text('New challenge'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            DropdownButton<ExerciseKind?>(
              isExpanded: true,
              value: _exercise,
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text('Any exercise'),
                ),
                for (final e in exercises)
                  DropdownMenuItem(value: e.kind, child: Text(e.name)),
              ],
              onChanged: (v) => setState(() => _exercise = v),
            ),
            DropdownButton<String>(
              isExpanded: true,
              value: _metric,
              items: const [
                DropdownMenuItem(value: 'reps', child: Text('Total reps')),
                DropdownMenuItem(
                  value: 'hold_ms',
                  child: Text('Total hold time (ms)'),
                ),
                DropdownMenuItem(
                  value: 'workouts',
                  child: Text('Number of workouts'),
                ),
              ],
              onChanged: (v) => setState(() => _metric = v ?? _metric),
            ),
            TextField(
              controller: _goal,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Goal'),
            ),
            Slider(
              value: _days.toDouble(),
              min: 1,
              max: 31,
              divisions: 30,
              label: '$_days days',
              onChanged: (v) => setState(() => _days = v.round()),
            ),
            Text('$_days days'),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            try {
              final c = await widget.api.createChallenge(
                title: _title.text.trim(),
                exercise: _exercise,
                metric: _metric,
                goal: int.tryParse(_goal.text) ?? 0,
                days: _days,
              );
              if (context.mounted) Navigator.pop(context, c);
            } catch (e) {
              setState(() => _error = e is ApiException ? e.message : '$e');
            }
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}

String exerciseLabel(String? apiName) {
  if (apiName == null) return 'Any exercise';
  final k = exerciseFromApi(apiName);
  return k == null ? apiName : exerciseName(k);
}
