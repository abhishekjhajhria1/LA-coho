import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../services/social_api.dart';
import '../services/workout_saver.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_controller.dart';
import 'community/crew_view.dart';
import 'share_card_screen.dart';
import 'workout_screen.dart';

/// End-of-workout report: rewards, stats, heart rate, per-rep form scores,
/// coaching tips, share card and posting to the community.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({
    super.key,
    required this.result,
    required this.demo,
    required this.voiceEnabled,
  });

  final WorkoutResult result;
  final bool demo;
  final bool voiceEnabled;

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  bool _saved = false;
  WorkoutRewards? _rewards;
  bool _posted = false;
  bool _sharedWithCrew = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved) return;
    _saved = true;
    saveWorkout(Services.of(context), widget.result, demo: widget.demo).then((
      r,
    ) {
      if (mounted) setState(() => _rewards = r);
    });
  }

  void _again() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutScreen(
          info: widget.result.info,
          plan: widget.result.plan,
          demo: widget.demo,
          voiceEnabled: widget.voiceEnabled,
        ),
      ),
    );
  }

  void _shareCard() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ShareCardScreen(result: widget.result, rewards: _rewards),
      ),
    );
  }

  Future<void> _post() async {
    final social = Services.of(context).social;
    final api = social.api;
    if (api == null || !social.signedIn) return;
    final caption = await showDialog<String>(
      context: context,
      builder: (context) => _CaptionDialog(hint: 'How did it feel?'),
    );
    if (caption == null || !mounted) return;
    final r = widget.result;
    final rewards = _rewards;
    final draft = ActivityDraft(
      exercise: r.info.kind,
      title: '${r.info.name} · ${r.plan.describe(r.info)}',
      caption: caption,
      reps: r.reps,
      holdMs: r.holdMs,
      durationMs: r.durationMs,
      averageQuality: r.summary.averageQuality,
      calories: r.calories,
      averageBpm: r.heartRate?.averageBpm,
      maxBpm: r.heartRate?.maxBpm,
      badges: rewards?.newBadges.map((b) => b.name).toList() ?? const [],
      records: rewards?.newRecords.map(recordLabel).toList() ?? const [],
      repQualities: r.summary.repQualities.toList(),
    );
    final crew = Services.of(context).crew;
    String message;
    try {
      await api.post(draft);
      message = 'Posted to your community feed 🎉';
    } on ApiException catch (e) {
      if (e.status != 0) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
        return;
      }
      // No connection: keep it and post it automatically later.
      await crew.queuePost(draft);
      message = "You're offline. Saved, and it'll post automatically when you're back online.";
    }
    if (!mounted) return;
    setState(() => _posted = true);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Sends the workout as a code friends can add to their crew feed.
  Future<void> _shareWithCrew() async {
    final name = await ensureCrewName(context);
    if (name == null || !mounted) return;
    final r = widget.result;
    final code = await Services.of(context).crew
        .shareWorkout(recordFor(r), name: name);
    if (!mounted) return;
    final what = r.info.isTimed
        ? '${formatClock(r.holdMs)} ${r.info.name}'
        : '${r.reps} ${r.info.name}${r.summary.averageQuality > 0 ? ' (form ${r.summary.averageQuality.round()}%)' : ''}';
    await shareCrewCode(
      context,
      message: '💪 I just did $what on RepUp!',
      code: code,
    );
    if (mounted) setState(() => _sharedWithCrew = true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final s = r.summary;
    final info = r.info;
    final color = exerciseColor(info.kind);
    final timed = info.isTimed;
    final theme = Theme.of(context);
    final hasReps = s.reps > 0;
    final rewards = _rewards;
    final hr = r.heartRate;
    final signedIn = Services.of(context).social.signedIn;

    return Scaffold(
      appBar: AppBar(
        title: Text('${info.name} results'),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          _Hero(
            color: color,
            value: timed ? formatClock(r.holdMs) : '${r.reps}',
            caption: timed
                ? 'good-form hold · ${r.plan.describe(info)}'
                : 'reps · ${r.plan.describe(info)}',
            quality: timed || !hasReps ? null : s.averageQuality,
          ),
          if (rewards != null) ...[
            const SizedBox(height: 12),
            _RewardsCard(rewards: rewards, info: info),
          ],
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.1,
            children: [
              if (timed) ...[
                _Tile('Best hold', formatClock(s.bestHoldMs)),
              ] else ...[
                _Tile('Full-range reps', '${s.fullRangeReps}'),
                _Tile('Partial attempts', '${s.partialReps}'),
                _Tile(
                  'Tempo ↓ / ↑',
                  hasReps
                      ? '${formatSeconds(s.averageOutMs)} / ${formatSeconds(s.averageReturnMs)}'
                      : '–',
                ),
                _Tile(
                  'Range of motion',
                  hasReps ? '${s.averageRangePct.round()}%' : '–',
                ),
              ],
              if (info.countsPerSide && (s.leftReps + s.rightReps) > 0)
                _Tile('Left / right', '${s.leftReps} / ${s.rightReps}'),
              _Tile('Calories', '${r.calories.round()} kcal'),
              _Tile('Session time', formatClock(r.durationMs)),
              if (hr != null)
                _Tile(
                  'Heart rate',
                  '${hr.averageBpm.round()} avg · ${hr.maxBpm} max',
                ),
            ],
          ),
          if (r.blockResults.length > 1) ...[
            const SizedBox(height: 20),
            Text(
              r.plan.blocks == r.plan.sets ? 'Sets' : 'Rounds',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, v) in r.blockResults.indexed)
                  Chip(
                    label: Text('${i + 1}: ${timed ? formatClock(v) : '$v'}'),
                  ),
              ],
            ),
          ],
          if (hr != null && hr.zoneMs.any((z) => z > 0)) ...[
            const SizedBox(height: 20),
            Text('Heart-rate zones', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            _ZoneBars(zoneMs: hr.zoneMs),
          ],
          if (s.repQualities.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Form score per rep', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            _QualityBars(values: s.repQualities),
          ],
          if (s.issues.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('What the coach noticed', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            for (final issue in s.issues)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: const Color(0x33FFA940),
                  child: Text(
                    '${issue.count}×',
                    style: const TextStyle(
                      color: Color(0xFFFFA940),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                title: Text(issue.message),
              ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.tips_and_updates_outlined, color: color),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Coach tips for next time',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final tip in s.tips)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text('•  $tip'),
                  ),
              ],
            ),
          ),
          if (widget.demo) ...[
            const SizedBox(height: 12),
            Text(
              'This was a demo with a synthetic athlete, so it isn\'t saved and earns no XP.',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white54),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _shareCard,
            icon: const Icon(Icons.ios_share),
            label: const Text('Create share card'),
            style: FilledButton.styleFrom(backgroundColor: color),
          ),
          if (!widget.demo && (r.reps > 0 || r.holdMs > 0)) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('share-crew'),
              onPressed: _shareWithCrew,
              icon: Icon(_sharedWithCrew ? Icons.check : Icons.groups),
              label: Text(
                _sharedWithCrew
                    ? 'Shared with your crew'
                    : 'Share with your crew',
              ),
            ),
          ],
          if (signedIn && !widget.demo) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _posted ? null : _post,
              icon: Icon(_posted ? Icons.check : Icons.campaign_outlined),
              label: Text(_posted ? 'Posted' : 'Post to community'),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _again,
            icon: const Icon(Icons.replay),
            label: const Text('Go again'),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

String recordLabel(PersonalRecord r) {
  final name = exerciseName(r.exercise);
  return switch (r.kind) {
    RecordKind.mostReps => 'Most $name reps: ${r.value.round()}',
    RecordKind.longestHold => 'Longest $name: ${formatClock(r.value.round())}',
    RecordKind.bestForm => 'Best $name form: ${r.value.round()}%',
  };
}

class _CaptionDialog extends StatefulWidget {
  const _CaptionDialog({required this.hint});
  final String hint;

  @override
  State<_CaptionDialog> createState() => _CaptionDialogState();
}

class _CaptionDialogState extends State<_CaptionDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Post to community'),
    content: TextField(
      controller: _text,
      maxLength: 280,
      maxLines: 3,
      decoration: InputDecoration(hintText: widget.hint),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text.trim()),
        child: const Text('Post'),
      ),
    ],
  );
}

class _RewardsCard extends StatelessWidget {
  const _RewardsCard({required this.rewards, required this.info});
  final WorkoutRewards rewards;
  final ExerciseInfo info;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('rewards-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3A2A00), Color(0xFF161C22)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x88FFC53D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '+${rewards.xpGained} XP',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFFFC53D),
                ),
              ),
              const Spacer(),
              if (rewards.streakDays > 0)
                Text(
                  '🔥 ${rewards.streakDays}-day streak',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
            ],
          ),
          if (rewards.newLevel != null)
            Text(
              '⚡ Level up! You reached level ${rewards.newLevel}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          for (final r in rewards.newRecords)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '🏆 New PR · ${recordLabel(r)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          if (rewards.newBadges.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in rewards.newBadges)
                  Chip(
                    avatar: Icon(
                      Icons.military_tech,
                      color: badgeTierColor(b.tier),
                    ),
                    label: Text(b.name),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.color,
    required this.value,
    required this.caption,
    required this.quality,
  });

  final Color color;
  final String value;
  final String caption;
  final double? quality;

  @override
  Widget build(BuildContext context) {
    final q = quality;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF161C22),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  key: const Key('summary-value'),
                  style: TextStyle(
                    fontSize: 56,
                    fontWeight: FontWeight.w900,
                    color: color,
                    height: 1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(caption, style: const TextStyle(color: Colors.white70)),
              ],
            ),
          ),
          if (q != null)
            Column(
              children: [
                SizedBox.square(
                  dimension: 78,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: q / 100,
                        strokeWidth: 8,
                        color: qualityColor(q),
                        backgroundColor: Colors.white12,
                      ),
                      Center(
                        child: Text(
                          '${q.round()}',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  qualityLabel(q),
                  style: TextStyle(color: qualityColor(q), fontSize: 12),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF161C22),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ZoneBars extends StatelessWidget {
  const _ZoneBars({required this.zoneMs});
  final List<int> zoneMs;

  @override
  Widget build(BuildContext context) {
    final total = zoneMs.fold<int>(0, (a, b) => a + b);
    return Column(
      children: [
        for (var z = 4; z >= 0; z--)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 90,
                  child: Text(
                    'Z${z + 1} ${hrZoneNames[z]}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : zoneMs[z] / total,
                      minHeight: 10,
                      color: hrZoneColors[z],
                      backgroundColor: Colors.white10,
                    ),
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    formatClock(zoneMs[z]),
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _QualityBars extends StatelessWidget {
  const _QualityBars({required this.values});

  final List<int> values;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 90,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, v) in values.indexed)
            Expanded(
              child: Tooltip(
                message: 'Rep ${i + 1}: $v%',
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  height: 10 + 80 * v / 100,
                  decoration: BoxDecoration(
                    color: qualityColor(v.toDouble()),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
