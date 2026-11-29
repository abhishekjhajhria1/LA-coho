import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/exercises.dart';
import '../services/history_store.dart';
import '../util/exercise_ui.dart';
import '../ui/luxe.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String formatWhen(DateTime t) {
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '${_weekdays[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}, $hh:$mm';
}

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<WorkoutRecord>? _records;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final records = await Services.of(context).history.load();
    if (mounted) setState(() => _records = records);
  }

  Future<void> _clear() async {
    final store = Services.of(context).history;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('This deletes all saved workouts on this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await store.clear();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = _records;
    return Scaffold(
      appBar: AppBar(
        title: const Text('HISTORY'),
        actions: [
          if (records != null && records.isNotEmpty)
            IconButton(
              tooltip: 'Clear history',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _clear,
            ),
        ],
      ),
      body: switch (records) {
        null => const Center(child: CircularProgressIndicator()),
        [] => const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'No workouts yet.\nFinish a set with the camera and it will '
              'show up here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Luxe.stone),
            ),
          ),
        ),
        _ => ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: records.length,
          separatorBuilder: (_, _) =>
              const Divider(indent: Luxe.gutter, endIndent: Luxe.gutter),
          itemBuilder: (context, i) => _RecordTile(record: records[i]),
        ),
      },
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.record});

  final WorkoutRecord record;

  @override
  Widget build(BuildContext context) {
    final info = exerciseInfo(kind: record.exercise);
    final main = info.isTimed
        ? '${formatClock(record.holdMs)} hold'
        : '${record.reps} reps';
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Luxe.gutter,
        vertical: 14,
      ),
      child: Row(
        children: [
          Emblem(exerciseIcon(record.exercise), size: 40),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${info.name} · $main',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 3),
                Text(
                  formatWhen(record.timestamp),
                  style: const TextStyle(color: Luxe.ash, fontSize: 12),
                ),
              ],
            ),
          ),
          if (!info.isTimed && record.reps > 0)
            Text(
              '${record.averageQuality.round()}%',
              style: Luxe.display(
                24,
                color: qualityColor(record.averageQuality),
              ),
            ),
        ],
      ),
    );
  }
}
