import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/health.dart';
import '../rust/api/types.dart';
import '../services/health_service.dart';
import '../services/progress_service.dart';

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
    final profile = services.social.profile;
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
      await services.social.updateProfile(
        services.social.profile.copyWith(healthConnected: true),
      );
      await _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Health data is not available on this device.'),
        ),
      );
    }
  }

  Color _color(ReadinessLevel level) => switch (level) {
    ReadinessLevel.push => const Color(0xFF52C41A),
    ReadinessLevel.steady => const Color(0xFFFFC53D),
    ReadinessLevel.recover => const Color(0xFFFF7A45),
    ReadinessLevel.unknown => const Color(0xFF4DA3FF),
  };

  @override
  Widget build(BuildContext context) {
    final r = _readiness;
    final s = _snapshot;
    final color = _color(r?.level ?? ReadinessLevel.unknown);
    final known = r != null && r.level != ReadinessLevel.unknown;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.28), const Color(0xFF161C22)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 64,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: known ? r.score / 100 : 0,
                      strokeWidth: 7,
                      color: color,
                      backgroundColor: Colors.white12,
                    ),
                    Center(
                      child: known
                          ? Text(
                              '${r.score}',
                              key: const Key('readiness-score'),
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            )
                          : Icon(Icons.favorite_border, color: color),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TODAY\'S READINESS',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.2,
                        color: Colors.white60,
                      ),
                    ),
                    Text(
                      r?.headline ?? 'Checking…',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(r?.advice ?? '', style: const TextStyle(color: Colors.white70)),
          if (r != null && r.factors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in r.factors)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white10,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(f, style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ],
          if (s != null && (s.steps != null || s.activeEnergyKcal != null)) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (s.steps != null)
                  _Mini(Icons.directions_walk, '${s.steps}', 'steps'),
                if (s.activeEnergyKcal != null)
                  _Mini(
                    Icons.local_fire_department,
                    s.activeEnergyKcal!.round().toString(),
                    'active kcal',
                  ),
                if (s.sleepHours != null)
                  _Mini(
                    Icons.bedtime_outlined,
                    s.sleepHours!.toStringAsFixed(1),
                    'h sleep',
                  ),
              ],
            ),
          ],
          if (!Services.of(context).social.profile.healthConnected) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _connect,
              icon: const Icon(Icons.watch_outlined),
              label: const Text('Connect Health & wearables'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini(this.icon, this.value, this.label);
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.white60),
          const SizedBox(width: 4),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: ' $label',
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
