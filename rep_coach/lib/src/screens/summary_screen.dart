import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../services/permissions.dart';
import '../services/wellness.dart';
import '../services/workout_saver.dart';
import '../ui/permission_gate.dart';
import '../ui/luxe.dart';
import '../util/exercise_ui.dart';
import '../workout/workout_controller.dart';
import 'community/crew_view.dart';
import 'share_card_screen.dart';
import 'workout_screen.dart';

/// End-of-workout report: the result, rewards, detail, coaching and sharing.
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
  bool _sharedWithCrew = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved) return;
    _saved = true;
    final services = Services.of(context);
    saveWorkout(services, widget.result, demo: widget.demo).then((r) {
      // Friends nearby get the new workout on the next sync, and reminders
      // adapt (water after training, no workout nudge later today).
      unawaited(services.nearby.refreshBundle().catchError((Object _) {}));
      if (!widget.demo) unawaited(services.replanReminders());
      if (mounted) setState(() => _rewards = r);
    });
  }

  bool _refuelSet = false;

  Future<void> _remindToRefuel() async {
    if (!await ensurePermission(context, AppPermission.notifications)) return;
    if (!mounted) return;
    final services = Services.of(context);
    await services.reminders.remindToRefuel(
      DateTime.now().add(const Duration(minutes: 45)),
      await services.reminderContext(),
    );
    if (!mounted) return;
    setState(() => _refuelSet = true);
    showLuxeToast(context, "We'll remind you in 45 minutes.");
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

  /// Sends the workout as a message code friends far away can add.
  Future<void> _shareWithCrew() async {
    final name = await ensureCrewName(context);
    if (name == null || !mounted) return;
    final r = widget.result;
    final code = await Services.of(context).crew
        .shareWorkout(recordFor(r), name: name);
    if (!mounted) return;
    final what = r.info.isTimed
        ? '${formatClock(r.holdMs)} ${r.info.name}'
        : '${r.reps} ${r.info.name}${r.summary.averageQuality > 0 ? ' (form ${r.summary.averageQuality.round()})' : ''}';
    await shareCrewCode(
      context,
      message: 'I just did $what on RepUp.',
      code: code,
    );
    if (mounted) setState(() => _sharedWithCrew = true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final s = r.summary;
    final info = r.info;
    final timed = info.isTimed;
    final hasReps = s.reps > 0;
    final rewards = _rewards;
    final hr = r.heartRate;
    final q = timed || !hasReps ? null : s.averageQuality;

    final stats = <(String, String)>[
      if (timed)
        ('Best hold', formatClock(s.bestHoldMs))
      else ...[
        ('Full range', '${s.fullRangeReps}'),
        ('Partials', '${s.partialReps}'),
        if (hasReps)
          (
            'Lower · lift',
            '${formatSeconds(s.averageOutMs)} · ${formatSeconds(s.averageReturnMs)}',
          ),
        if (hasReps) ('Range', '${s.averageRangePct.round()}%'),
      ],
      if (info.countsPerSide && (s.leftReps + s.rightReps) > 0)
        ('Left · right', '${s.leftReps} · ${s.rightReps}'),
      ('Calories', '${r.calories.round()}'),
      ('Time', formatClock(r.durationMs)),
      if (hr != null) ('Heart rate', '${hr.averageBpm.round()} · ${hr.maxBpm}'),
    ];

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(info.name.toUpperCase()),
        actions: [
          IconButton(
            tooltip: 'Done',
            onPressed: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Luxe.gutter, 24, Luxe.gutter, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Eyebrow('Session complete'),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      timed ? formatClock(r.holdMs) : '${r.reps}',
                      key: const Key('summary-value'),
                      style: Luxe.display(
                        120,
                        height: 0.9,
                      ).copyWith(fontFeatures: Luxe.tabular, letterSpacing: -3),
                    ),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        timed ? 'held' : 'reps',
                        style: Luxe.display(28, color: Luxe.stone),
                      ),
                    ),
                    const Spacer(),
                    if (q != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: StatBlock(
                          value: '${q.round()}',
                          label: qualityLabel(q),
                          size: 40,
                          color: qualityColor(q),
                          crossAxisAlignment: CrossAxisAlignment.end,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (rewards != null) ...[
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
              child: _RewardsCard(rewards: rewards),
            ),
          ],
          if (!widget.demo && (r.reps > 0 || r.holdMs > 0)) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
              child: _RecoveryCard(
                advice: RecoveryAdvice.forWorkout(
                  durationMs: r.durationMs,
                  calories: r.calories,
                  averageBpm: hr?.averageBpm,
                  maxHr: Services.of(context).user.profile.maxHr,
                ),
                reminderSet: _refuelSet,
                onRemind: _remindToRefuel,
              ),
            ),
          ],
          const SectionTitle('Detail'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            child: Wrap(
              runSpacing: 22,
              children: [
                for (final (label, value) in stats)
                  FractionallySizedBox(
                    widthFactor: 0.5,
                    child: StatBlock(value: value, label: label, size: 26),
                  ),
              ],
            ),
          ),
          if (r.blockResults.length > 1) ...[
            SectionTitle(r.plan.blocks == r.plan.sets ? 'Sets' : 'Rounds'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (i, v) in r.blockResults.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: Luxe.line),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        '${i + 1}   ${timed ? formatClock(v) : '$v'}',
                        style: const TextStyle(fontFeatures: Luxe.tabular),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (s.repQualities.isNotEmpty) ...[
            const SectionTitle('Form, rep by rep'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
              child: _QualityBars(values: s.repQualities),
            ),
          ],
          if (hr != null && hr.zoneMs.any((z) => z > 0)) ...[
            const SectionTitle('Heart-rate zones'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
              child: _ZoneBars(zoneMs: hr.zoneMs),
            ),
          ],
          if (s.issues.isNotEmpty) ...[
            const SectionTitle('What the coach noticed'),
            for (final issue in s.issues)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Luxe.gutter,
                  0,
                  Luxe.gutter,
                  14,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${issue.count}×',
                        style: Luxe.display(22, color: Luxe.ember),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          issue.message,
                          style: const TextStyle(height: 1.4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (s.tips.isNotEmpty) ...[
            const SectionTitle('For next time'),
            for (final tip in s.tips)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Luxe.gutter,
                  0,
                  Luxe.gutter,
                  12,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 8, right: 14),
                      child: SizedBox(
                        width: 12,
                        child: Divider(color: Luxe.gold, thickness: 1),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        tip,
                        style: const TextStyle(color: Luxe.stone, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (widget.demo)
            const Padding(
              padding: EdgeInsets.fromLTRB(Luxe.gutter, 16, Luxe.gutter, 0),
              child: Text(
                'A demo with a synthetic athlete: not saved, and earns no XP.',
                style: TextStyle(color: Luxe.ash, fontSize: 12),
              ),
            ),
          const SizedBox(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: _shareCard,
                  child: const Text('Create share card'),
                ),
                if (!widget.demo && (r.reps > 0 || r.holdMs > 0)) ...[
                  const SizedBox(height: 12),
                  OutlinedButton(
                    key: const Key('share-crew'),
                    onPressed: _shareWithCrew,
                    child: Text(
                      _sharedWithCrew
                          ? 'Sent to your crew'
                          : 'Send to a friend',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _again,
                  child: const Text('Go again'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).popUntil((route) => route.isFirst),
                  child: const Text(
                    'Done',
                    style: TextStyle(color: Luxe.stone),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecoveryCard extends StatelessWidget {
  const _RecoveryCard({
    required this.advice,
    required this.reminderSet,
    required this.onRemind,
  });
  final RecoveryAdvice advice;
  final bool reminderSet;
  final VoidCallback onRemind;

  @override
  Widget build(BuildContext context) {
    return LuxeCard(
      key: const Key('recovery-card'),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(child: Eyebrow('Recovery')),
              const Icon(Icons.water_drop_outlined, color: Luxe.gold, size: 18),
              const SizedBox(width: 6),
              Text(
                '${advice.waterMl} ml',
                style: Luxe.display(22, color: Luxe.gold),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(advice.headline, style: Luxe.display(26, height: 1.1)),
          const SizedBox(height: 8),
          Text(
            advice.detail,
            style: const TextStyle(color: Luxe.stone, height: 1.45),
          ),
          if (advice.eatSoon) ...[
            const SizedBox(height: 16),
            GestureDetector(
              key: const Key('refuel-remind'),
              onTap: reminderSet ? null : onRemind,
              child: Row(
                children: [
                  Icon(
                    reminderSet
                        ? Icons.check_rounded
                        : Icons.notifications_none_rounded,
                    color: Luxe.gold,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    reminderSet ? 'Reminder set' : 'Remind me to refuel',
                    style: const TextStyle(
                      color: Luxe.gold,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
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

class _RewardsCard extends StatelessWidget {
  const _RewardsCard({required this.rewards});
  final WorkoutRewards rewards;

  @override
  Widget build(BuildContext context) {
    return LuxeCard(
      key: const Key('rewards-card'),
      borderColor: Luxe.goldDim,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '+${rewards.xpGained}',
                style: Luxe.display(40, color: Luxe.gold),
              ),
              const SizedBox(width: 8),
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Eyebrow('XP', color: Luxe.gold),
              ),
              const Spacer(),
              if (rewards.streakDays > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '${rewards.streakDays}-day streak',
                    style: const TextStyle(color: Luxe.stone, fontSize: 13),
                  ),
                ),
            ],
          ),
          if (rewards.newLevel != null) ...[
            const SizedBox(height: 14),
            Text('Level ${rewards.newLevel} reached.', style: Luxe.display(24)),
          ],
          for (final r in rewards.newRecords) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Eyebrow('Record', color: Luxe.gold),
                const SizedBox(width: 12),
                Expanded(child: Text(recordLabel(r))),
              ],
            ),
          ],
          if (rewards.newBadges.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in rewards.newBadges)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: badgeTierColor(b.tier)),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.workspace_premium_outlined,
                          size: 15,
                          color: badgeTierColor(b.tier),
                        ),
                        const SizedBox(width: 6),
                        Text(b.name, style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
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
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    hrZoneNames[z],
                    style: const TextStyle(fontSize: 13, color: Luxe.stone),
                  ),
                ),
                Expanded(
                  child: HairlineProgress(
                    value: total == 0 ? 0 : zoneMs[z] / total,
                    color: hrZoneColors[z],
                    height: 4,
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    formatClock(zoneMs[z]),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 13,
                      fontFeatures: Luxe.tabular,
                    ),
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
      height: 88,
      child: LayoutBuilder(
        builder: (context, box) {
          final slot = box.maxWidth / values.length.clamp(12, 60);
          final bar = (slot * 0.45).clamp(2.0, 8.0);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, v) in values.indexed)
                SizedBox(
                  width: slot,
                  child: Tooltip(
                    message: 'Rep ${i + 1}: $v',
                    child: Center(
                      child: Container(
                        width: bar,
                        height: 6 + 80 * v / 100,
                        decoration: BoxDecoration(
                          color: qualityColor(v.toDouble()),
                          borderRadius: BorderRadius.circular(bar),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
