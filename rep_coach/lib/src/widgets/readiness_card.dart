import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/health.dart';
import '../rust/api/types.dart';
import '../services/health_service.dart';
import '../services/progress_service.dart';
import '../ui/luxe.dart';
import '../l10n/i18n.dart';

/// Daily readiness from Apple Health / Health Connect (sleep, resting heart
/// rate, HRV) plus recent training load.
class ReadinessCard extends StatefulWidget {
  const ReadinessCard({super.key, required this.refresh, this.onLevel});

  final Listenable refresh;

  /// Called with each newly computed readiness level.
  final ValueChanged<ReadinessLevel>? onLevel;

  @override
  State<ReadinessCard> createState() => _ReadinessCardState();
}

class _ReadinessCardState extends State<ReadinessCard> {
  HealthSnapshot? _snapshot;
  Readiness? _readiness;
  bool _loading = false;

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
    if (_loading) return;
    _loading = true;
    final services = Services.of(context);
    final profile = services.user.profile;
    final snapshot = profile.healthConnected
        ? await services.health.snapshot()
        : null;
    final records = await services.history.load();
    final (week, monthly) = ProgressService.trainingLoad(
      records,
      DateTime.now(),
    );
    final readiness = computeReadiness(
      input: ReadinessInput(
        restingHr: snapshot?.restingHr,
        restingHrBaseline: snapshot?.restingHrBaseline,
        hrvMs: snapshot?.hrvMs,
        hrvBaselineMs: snapshot?.hrvBaselineMs,
        sleepHours: snapshot?.sleepHours,
        load7D: week,
        load28DWeeklyAvg: monthly,
      ),
    );
    _loading = false;
    if (!mounted) return;
    setState(() {
      _snapshot = snapshot;
      _readiness = readiness;
    });
    widget.onLevel?.call(readiness.level);
  }

  Future<void> _connect() async {
    final services = Services.of(context);
    final ok = await services.health.connect();
    if (!mounted) return;
    if (ok) {
      await services.user.update(
        services.user.profile.copyWith(healthConnected: true),
      );
      await _load();
    } else {
      showLuxeToast(context, t('Health data is not available on this device.'));
    }
  }

  Color _color(ReadinessLevel level) => switch (level) {
    ReadinessLevel.push => Luxe.sage,
    ReadinessLevel.steady => Luxe.gold,
    ReadinessLevel.recover => Luxe.ember,
    ReadinessLevel.unknown => Luxe.stone,
  };

  @override
  Widget build(BuildContext context) {
    final r = _readiness;
    final s = _snapshot;
    final color = _color(r?.level ?? ReadinessLevel.unknown);
    final known = r != null && r.level != ReadinessLevel.unknown;
    final connected = Services.of(context).user.profile.healthConnected;
    return LuxeCard(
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
                    Eyebrow(t('Readiness')),
                    const SizedBox(height: 10),
                    Text(
                      r?.headline ?? t('Reading your day…'),
                      style: Luxe.display(28, height: 1.1),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              SizedBox.square(
                dimension: 64,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: known ? r.score / 100 : 0,
                      strokeWidth: 2,
                      color: color,
                      backgroundColor: Luxe.line,
                    ),
                    Center(
                      child: known
                          ? Text(
                              '${r.score}',
                              key: const Key('readiness-score'),
                              style: Luxe.display(26, color: color),
                            )
                          : const Icon(
                              Icons.favorite_border_rounded,
                              color: Luxe.stone,
                              size: 20,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if ((r?.advice ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              r!.advice,
              style: const TextStyle(color: Luxe.stone, height: 1.45),
            ),
          ],
          if (r != null && r.factors.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final f in r.factors)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 10,
                      height: 1,
                      margin: const EdgeInsets.only(top: 9, right: 12),
                      color: color,
                    ),
                    Expanded(
                      child: Text(
                        f,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Luxe.stone,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (s != null &&
              (s.steps != null ||
                  s.activeEnergyKcal != null ||
                  s.sleepHours != null)) ...[
            const SizedBox(height: 18),
            const Divider(),
            const SizedBox(height: 16),
            Row(
              children: [
                if (s.sleepHours != null)
                  Expanded(
                    child: StatBlock(
                      value: s.sleepHours!.toStringAsFixed(1),
                      label: t('Hours slept'),
                      size: 24,
                    ),
                  ),
                if (s.steps != null)
                  Expanded(
                    child: StatBlock(
                      value: '${s.steps}',
                      label: t('Steps'),
                      size: 24,
                    ),
                  ),
                if (s.activeEnergyKcal != null)
                  Expanded(
                    child: StatBlock(
                      value: s.activeEnergyKcal!.round().toString(),
                      label: t('Active kcal'),
                      size: 24,
                    ),
                  ),
              ],
            ),
          ],
          if (!connected) ...[
            const SizedBox(height: 18),
            GestureDetector(
              onTap: _connect,
              child: const Row(
                children: [
                  Flexible(
                    child: T(
                      'Connect Health & wearables',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Luxe.gold,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  SizedBox(width: 6),
                  Icon(Icons.arrow_forward_rounded, color: Luxe.gold, size: 16),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
