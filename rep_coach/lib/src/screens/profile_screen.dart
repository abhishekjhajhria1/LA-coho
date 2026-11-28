import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../services/heart_rate.dart';
import '../services/social_api.dart';
import 'community/community_widgets.dart';

/// Profile tab: personal details, wearables, health sync and account.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = Services.of(context);
    final social = services.social;
    return SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([social, services.heartRate]),
        builder: (context, _) {
          final p = social.profile;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              const Text(
                'Profile',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 12),
              _Card(
                title: 'About you',
                icon: Icons.person_outline,
                children: [
                  _EditTile(
                    label: 'Name',
                    value: p.name.isEmpty ? 'Add your name' : p.name,
                    onTap: () async {
                      final v = await _prompt(context, 'Your name', p.name);
                      if (v != null) {
                        await social.updateProfile(p.copyWith(name: v));
                      }
                    },
                  ),
                  _EditTile(
                    label: 'Age',
                    value: '${p.age}',
                    onTap: () async {
                      final v = int.tryParse(
                        await _prompt(
                              context,
                              'Age',
                              '${p.age}',
                              number: true,
                            ) ??
                            '',
                      );
                      if (v != null && v >= 10 && v <= 100) {
                        await social.updateProfile(p.copyWith(age: v));
                      }
                    },
                  ),
                  _EditTile(
                    label: 'Weight',
                    value: '${p.weightKg.toStringAsFixed(0)} kg',
                    onTap: () async {
                      final v = double.tryParse(
                        await _prompt(
                              context,
                              'Weight (kg)',
                              p.weightKg.toStringAsFixed(0),
                              number: true,
                            ) ??
                            '',
                      );
                      if (v != null && v >= 25 && v <= 300) {
                        await social.updateProfile(p.copyWith(weightKg: v));
                      }
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: SegmentedButton<Sex>(
                      segments: const [
                        ButtonSegment(value: Sex.female, label: Text('Female')),
                        ButtonSegment(value: Sex.male, label: Text('Male')),
                        ButtonSegment(
                          value: Sex.unspecified,
                          label: Text('Other'),
                        ),
                      ],
                      selected: {p.sex},
                      onSelectionChanged: (s) =>
                          social.updateProfile(p.copyWith(sex: s.first)),
                    ),
                  ),
                  _EditTile(
                    label: 'Max heart rate',
                    value:
                        '${p.maxHr} bpm${p.maxHrOverride == null ? ' (estimated)' : ''}',
                    onTap: () async {
                      final v = int.tryParse(
                        await _prompt(
                              context,
                              'Max heart rate (blank = estimate)',
                              '${p.maxHrOverride ?? ''}',
                              number: true,
                            ) ??
                            'x',
                      );
                      await social.updateProfile(
                        p.copyWith(
                          maxHrOverride: () =>
                              (v != null && v > 100 && v < 230) ? v : null,
                        ),
                      );
                    },
                  ),
                  const Text(
                    'Used for calorie estimates and heart-rate zones.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
              _Card(
                title: 'Heart-rate sensor',
                icon: Icons.favorite_border,
                children: [_HeartRateSection(monitor: services.heartRate)],
              ),
              _Card(
                title: Theme.of(context).platform == TargetPlatform.iOS
                    ? 'Apple Health'
                    : 'Health Connect',
                icon: Icons.monitor_heart_outlined,
                children: [
                  Text(
                    p.healthConnected
                        ? 'Connected. Readiness uses your sleep, resting heart rate and HRV from your watch or ring.'
                        : 'Connect to use sleep, resting heart rate and HRV from your Apple Watch, Galaxy Watch, Pixel Watch, Fitbit, Garmin, Oura or Whoop in your daily readiness score.',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  if (!p.healthConnected)
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final ok = await services.health.connect();
                        if (ok) {
                          await social.updateProfile(
                            p.copyWith(healthConnected: true),
                          );
                        } else if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Health data is not available on this device.',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.link),
                      label: const Text('Connect'),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Save workouts to Health'),
                    value: p.saveToHealth,
                    onChanged: p.healthConnected
                        ? (v) =>
                              social.updateProfile(p.copyWith(saveToHealth: v))
                        : null,
                  ),
                ],
              ),
              _Card(
                title: 'Community',
                icon: Icons.groups_outlined,
                children: [
                  if (social.signedIn) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: social.me == null
                          ? const CircleAvatar(child: Icon(Icons.person))
                          : Avatar(user: social.me!.user),
                      title: Text('@${p.username}'),
                      subtitle: Text(
                        p.serverUrl,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    _EditTile(
                      label: 'Bio',
                      value: (social.me?.bio.isNotEmpty ?? false)
                          ? social.me!.bio
                          : 'Add a bio',
                      onTap: () async {
                        final v = await _prompt(
                          context,
                          'Bio',
                          social.me?.bio ?? '',
                        );
                        if (v == null) return;
                        try {
                          social.me = await social.api!.updateMe(bio: v);
                          await social.refreshMe();
                        } on ApiException catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                    ),
                    OutlinedButton(
                      onPressed: social.logout,
                      child: const Text('Sign out'),
                    ),
                  ] else
                    const Text(
                      'Sign up in the Community tab to share workouts and join challenges.',
                      style: TextStyle(color: Colors.white70),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Pose detection runs on your phone. Workouts stay on this device unless you post them to your community.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ],
          );
        },
      ),
    );
  }
}

Future<String?> _prompt(
  BuildContext context,
  String title,
  String initial, {
  bool number = false,
}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, ctrl.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  ).whenComplete(ctrl.dispose);
}

class _HeartRateSection extends StatelessWidget {
  const _HeartRateSection({required this.monitor});
  final HeartRateMonitor monitor;

  Future<void> _pair(BuildContext context) async {
    unawaited(monitor.scan());
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: monitor,
        builder: (context, _) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: const Text('Nearby heart-rate sensors'),
                subtitle: const Text(
                  'Chest straps, arm bands and watches broadcasting heart rate',
                ),
                trailing: monitor.connection == HrConnection.scanning
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        tooltip: 'Scan again',
                        onPressed: monitor.scan,
                        icon: const Icon(Icons.refresh),
                      ),
              ),
              if (monitor.connection == HrConnection.unavailable)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Bluetooth is not available on this device.'),
                ),
              for (final d in monitor.devices)
                ListTile(
                  leading: const Icon(Icons.bluetooth),
                  title: Text(d.name),
                  subtitle: Text('Signal ${d.rssi} dBm'),
                  onTap: () {
                    Navigator.pop(context);
                    monitor.connect(d);
                  },
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = monitor.connection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.favorite,
              color: state == HrConnection.connected
                  ? Colors.redAccent
                  : Colors.white24,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(switch (state) {
                HrConnection.connected =>
                  '${monitor.deviceName} · ${monitor.bpm ?? '–'} bpm',
                HrConnection.connecting => 'Connecting…',
                HrConnection.scanning => 'Scanning…',
                HrConnection.unavailable => 'Bluetooth unavailable',
                HrConnection.disconnected => 'Not connected',
              }),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (state == HrConnection.connected)
          OutlinedButton(
            onPressed: monitor.disconnect,
            child: const Text('Disconnect'),
          )
        else
          FilledButton.tonalIcon(
            onPressed: () => _pair(context),
            icon: const Icon(Icons.bluetooth_searching),
            label: const Text('Pair a sensor'),
          ),
        const SizedBox(height: 4),
        const Text(
          'Works with Polar, Garmin, Wahoo, Coros and other Bluetooth heart-rate straps, plus watches with heart-rate broadcast turned on.',
          style: TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.icon,
    required this.children,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    // Material (not a coloured box) so list tiles inside can paint ink.
    child: Material(
      color: const Color(0xFF161C22),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: const Color(0xFF00C2A8)),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class _EditTile extends StatelessWidget {
  const _EditTile({
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value),
    trailing: const Icon(Icons.edit_outlined, size: 18),
    onTap: onTap,
  );
}
