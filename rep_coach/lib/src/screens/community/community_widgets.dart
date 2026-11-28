import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../services/social_api.dart';
import '../../util/exercise_ui.dart';

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.user, this.radius = 20});
  final UserSummary user;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final name = user.displayName.isNotEmpty ? user.displayName : user.username;
    return CircleAvatar(
      radius: radius,
      backgroundColor:
          avatarColors[user.avatarColor.abs() % avatarColors.length],
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: TextStyle(
          color: Colors.black,
          fontWeight: FontWeight.w900,
          fontSize: radius * 0.9,
        ),
      ),
    );
  }
}

/// Loads data with a spinner, error message and retry.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({
    super.key,
    required this.load,
    required this.builder,
    this.refresh,
  });
  final Future<T> Function() load;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() reload,
  )
  builder;
  final Listenable? refresh;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  T? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = _data == null;
      _error = null;
    });
    try {
      final d = await widget.load();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ApiException ? e.message : '$e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) return widget.builder(context, data, _reload);
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48, color: Colors.white38),
            const SizedBox(height: 12),
            Text(_error ?? 'Something went wrong', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _reload, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

void showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : '$e')));
}

/// A workout in the feed, with hype reactions and comments.
class ActivityCard extends StatefulWidget {
  const ActivityCard({
    super.key,
    required this.activity,
    this.onOpen,
    this.onUser,
  });
  final Activity activity;
  final VoidCallback? onOpen;
  final void Function(String username)? onUser;

  @override
  State<ActivityCard> createState() => _ActivityCardState();
}

class _ActivityCardState extends State<ActivityCard> {
  late Activity _a = widget.activity;

  @override
  void didUpdateWidget(ActivityCard old) {
    super.didUpdateWidget(old);
    if (old.activity != widget.activity) _a = widget.activity;
  }

  Future<void> _hype([String? emoji]) async {
    final api = Services.of(context).social.api;
    if (api == null) return;
    try {
      final updated = _a.hypedByMe && emoji == null
          ? await api.unhype(_a.id)
          : await api.hype(_a.id, emoji: emoji ?? '🔥');
      if (mounted) setState(() => _a = updated);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _pickEmoji() async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              for (final e in hypeEmojis)
                InkResponse(
                  onTap: () => Navigator.pop(context, e),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(e, style: const TextStyle(fontSize: 34)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (emoji != null) await _hype(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final kind = a.kind;
    final color = kind == null ? const Color(0xFF00C2A8) : exerciseColor(kind);
    final timed = a.holdMs > 0 && a.reps == 0;
    return Card(
      color: const Color(0xFF161C22),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () => widget.onUser?.call(a.user.username),
                    child: Avatar(user: a.user),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.user.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '@${a.user.username} · ${timeAgo(a.createdAt)}',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (kind != null) Icon(exerciseIcon(kind), color: color),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                a.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (a.caption.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(a.caption),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  _Big(
                    timed ? formatClock(a.holdMs) : '${a.reps}',
                    timed ? 'hold' : 'reps',
                    color,
                  ),
                  if (a.averageQuality > 0 && !timed)
                    _Big(
                      '${a.averageQuality.round()}%',
                      'form',
                      qualityColor(a.averageQuality),
                    ),
                  if (a.calories > 0)
                    _Big('${a.calories.round()}', 'kcal', Colors.white),
                  if (a.averageBpm != null)
                    _Big(
                      '${a.averageBpm!.round()}',
                      'avg bpm',
                      Colors.redAccent,
                    ),
                ],
              ),
              if (a.repQualities.length > 1) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 28,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final q in a.repQualities.take(60))
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 1),
                            height: 4 + 24 * q / 100,
                            decoration: BoxDecoration(
                              color: qualityColor(q.toDouble()),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (a.badges.isNotEmpty || a.records.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in a.records) _Tag('🏆 $r'),
                    for (final b in a.badges) _Tag('🏅 $b'),
                  ],
                ),
              ],
              const Divider(height: 20),
              Row(
                children: [
                  GestureDetector(
                    onLongPress: _pickEmoji,
                    child: TextButton.icon(
                      key: Key('hype-${a.id}'),
                      onPressed: () => _hype(),
                      icon: Text(
                        a.hypedByMe ? '🔥' : '🤍',
                        style: const TextStyle(fontSize: 18),
                      ),
                      label: Text(a.hypedByMe ? 'Hyped' : 'Hype'),
                    ),
                  ),
                  if (a.hypeCount > 0)
                    Flexible(
                      child: Text(
                        '${a.reactions.join()} ${a.hypeCount}',
                        style: const TextStyle(color: Colors.white70),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: widget.onOpen,
                    icon: const Icon(Icons.mode_comment_outlined, size: 18),
                    label: Text('${a.commentCount}'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.value, this.label, this.color);
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ],
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white10,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(text, style: const TextStyle(fontSize: 12)),
  );
}
