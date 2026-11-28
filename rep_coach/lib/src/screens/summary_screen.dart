import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../services/history_store.dart';
import '../util/exercise_ui.dart';
import 'workout_screen.dart';

/// End-of-workout report with stats, per-rep form scores and coaching tips.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({
    super.key,
    required this.info,
    required this.summary,
    required this.target,
    required this.durationMs,
    required this.demo,
    required this.voiceEnabled,
  });

  final ExerciseInfo info;
  final SessionSummary summary;
  final int target;
  final int durationMs;
  final bool demo;
  final bool voiceEnabled;

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  bool _saved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved) return;
    _saved = true;
    final s = widget.summary;
    // Demo sessions are not real workouts, so they don't go into history.
    if (!widget.demo && (s.reps > 0 || s.holdMs > 0)) {
      unawaited(
        Services.of(context).history.add(
          WorkoutRecord(
            exercise: widget.info.kind,
            timestamp: DateTime.now(),
            reps: s.reps,
            holdMs: s.holdMs,
            averageQuality: s.averageQuality,
            durationMs: widget.durationMs,
            target: widget.target,
          ),
        ),
      );
    }
  }

  void _again() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutScreen(
          info: widget.info,
          target: widget.target,
          demo: widget.demo,
          voiceEnabled: widget.voiceEnabled,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final info = widget.info;
    final color = exerciseColor(info.kind);
    final timed = info.isTimed;
    final theme = Theme.of(context);
    final hasReps = s.reps > 0;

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
            value: timed ? formatClock(s.holdMs) : '${s.reps}',
            caption: timed
                ? 'good-form hold · target ${formatClock(widget.target * 1000)}'
                : 'reps · target ${widget.target}',
            quality: timed ? null : (hasReps ? s.averageQuality : null),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.1,
            children: timed
                ? [
                    _Tile('Best hold', formatClock(s.bestHoldMs)),
                    _Tile('Session time', formatClock(widget.durationMs)),
                  ]
                : [
                    _Tile('Full-range reps', '${s.fullRangeReps}'),
                    _Tile('Partial attempts', '${s.partialReps}'),
                    _Tile(
                      'Average tempo',
                      hasReps ? formatSeconds(s.averageRepMs) : '–',
                    ),
                    _Tile('Session time', formatClock(widget.durationMs)),
                  ],
          ),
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
              'This was a demo with a synthetic athlete, so it isn\'t saved to '
              'your history.',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white54),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _again,
            icon: const Icon(Icons.replay),
            label: const Text('Go again'),
            style: FilledButton.styleFrom(backgroundColor: color),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
            child: const Text('Done'),
          ),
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
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          Text(
            label,
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
        ],
      ),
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
