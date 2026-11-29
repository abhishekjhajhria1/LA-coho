import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../l10n/i18n.dart';
import '../rust/api/types.dart';
import '../services/heart_rate.dart';
import '../services/permissions.dart';
import '../services/profile_store.dart';
import '../ui/luxe.dart';
import '../ui/permission_gate.dart';
import 'reminders_screen.dart';

/// The "You" tab: details, coaching, sensors, health, permissions and
/// privacy.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with WidgetsBindingObserver {
  final _access = <AppPermission, Access>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refreshAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Settings: show what changed.
    if (state == AppLifecycleState.resumed) _refreshAccess();
  }

  Future<void> _refreshAccess() async {
    final permissions = Services.of(context).permissions;
    for (final p in AppPermission.values) {
      final a = await permissions.status(p);
      if (!mounted) return;
      setState(() => _access[p] = a);
    }
  }

  Future<void> _update(UserProfile p) => Services.of(context).user.update(p);

  void _pickLanguage(BuildContext context, UserProfile p) {
    final services = Services.of(context);
    showLuxeSheet<void>(
      context,
      title: t('Language'),
      children: [
        for (final (code, label) in [
          ('', t('Same as your phone')),
          for (final l in AppLanguage.values) (l.name, l.nativeName),
        ])
          Builder(
            builder: (sheet) => LuxeRow(
              key: Key('language-$code'),
              title: label,
              trailing: p.language == code
                  ? const Icon(Icons.check_rounded, color: Luxe.gold, size: 20)
                  : null,
              onTap: () async {
                Navigator.pop(sheet);
                await services.user.update(p.copyWith(language: code));
                // Reminder texts follow the language.
                await services.replanReminders();
              },
            ),
          ),
      ],
    );
  }

  Future<void> _erase() async {
    final services = Services.of(context);
    final ok = await showLuxeSheet<bool>(
      context,
      title: 'Erase everything?',
      message:
          'Your workouts, progress, badges and crew are deleted from this phone. '
          'There is no copy anywhere else, so this cannot be undone.',
      children: [
        Builder(
          builder: (sheet) => FilledButton(
            key: const Key('erase-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Luxe.ember),
            onPressed: () => Navigator.pop(sheet, true),
            child: const Text('Erase all data'),
          ),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (sheet) => TextButton(
            onPressed: () => Navigator.pop(sheet, false),
            child: const Text(
              'Keep my data',
              style: TextStyle(color: Luxe.stone),
            ),
          ),
        ),
      ],
    );
    if (ok != true) return;
    await services.history.clear();
    await services.crew.erase();
    await services.user.update(const UserProfile(onboarded: true));
    if (mounted) showLuxeToast(context, 'Everything has been erased.');
  }

  @override
  Widget build(BuildContext context) {
    final services = Services.of(context);
    final user = services.user;
    final iOS = Theme.of(context).platform == TargetPlatform.iOS;
    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([user, services.heartRate]),
        builder: (context, _) {
          final p = user.profile;
          return ListView(
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              PageHeader(
                eyebrow: 'You',
                title: p.name.trim().isEmpty
                    ? 'Your profile.'
                    : '${p.name.trim()}.',
              ),
              const SectionTitle('About you'),
              LuxeRow(
                title: 'Name',
                subtitle: p.name.isEmpty ? 'Add your name' : p.name,
                showChevron: true,
                onTap: () async {
                  final v = await _prompt(context, 'Your name', p.name);
                  if (v != null) await _update(p.copyWith(name: v));
                },
              ),
              const _Line(),
              LuxeRow(
                title: 'Age',
                subtitle: '${p.age}',
                showChevron: true,
                onTap: () async {
                  final v = int.tryParse(
                    await _prompt(context, 'Age', '${p.age}', number: true) ??
                        '',
                  );
                  if (v != null && v >= 10 && v <= 100) {
                    await _update(p.copyWith(age: v));
                  }
                },
              ),
              const _Line(),
              LuxeRow(
                title: 'Weight',
                subtitle: '${p.weightKg.toStringAsFixed(0)} kg',
                showChevron: true,
                onTap: () async {
                  final v = double.tryParse(
                    await _prompt(
                          context,
                          'Weight in kg',
                          p.weightKg.toStringAsFixed(0),
                          number: true,
                        ) ??
                        '',
                  );
                  if (v != null && v >= 25 && v <= 300) {
                    await _update(p.copyWith(weightKg: v));
                  }
                },
              ),
              const _Line(),
              LuxeRow(
                title: 'Maximum heart rate',
                subtitle:
                    '${p.maxHr} bpm${p.maxHrOverride == null ? ', estimated' : ''}',
                showChevron: true,
                onTap: () async {
                  final v = int.tryParse(
                    await _prompt(
                          context,
                          'Max heart rate (leave blank to estimate)',
                          '${p.maxHrOverride ?? ''}',
                          number: true,
                        ) ??
                        'x',
                  );
                  await _update(
                    p.copyWith(
                      maxHrOverride: () =>
                          (v != null && v > 100 && v < 230) ? v : null,
                    ),
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Luxe.gutter,
                  8,
                  Luxe.gutter,
                  0,
                ),
                child: Row(
                  children: [
                    for (final (s, label) in const [
                      (Sex.female, 'Female'),
                      (Sex.male, 'Male'),
                      (Sex.unspecified, 'Other'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: LuxeChoice(
                          label: label,
                          selected: p.sex == s,
                          onTap: () => _update(p.copyWith(sex: s)),
                        ),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(Luxe.gutter, 12, Luxe.gutter, 0),
                child: Text(
                  'Used only for calorie estimates and heart-rate zones.',
                  style: TextStyle(color: Luxe.ash, fontSize: 12),
                ),
              ),
              SectionTitle(t('Language')),
              LuxeRow(
                key: const Key('language-row'),
                leading: Icons.translate_rounded,
                title: AppLanguage.resolve(p.language).nativeName,
                subtitle: p.language.isEmpty ? t('Same as your phone') : null,
                showChevron: true,
                onTap: () => _pickLanguage(context, p),
              ),
              SectionTitle(t('Reminders')),
              ListenableBuilder(
                listenable: services.reminders,
                builder: (context, _) {
                  final r = services.reminders.settings;
                  final on = [
                    if (r.water) t('Water'),
                    if (r.meals) t('Meals'),
                    if (r.move) t('Move breaks'),
                    if (r.workout) t('Workouts'),
                  ];
                  return LuxeRow(
                    key: const Key('reminders-row'),
                    leading: Icons.notifications_none_rounded,
                    title: t('Water, meals, breaks and training'),
                    subtitle: on.isEmpty ? t('Off') : on.join(' · '),
                    showChevron: true,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RemindersScreen(),
                      ),
                    ),
                  );
                },
              ),
              const SectionTitle('Coaching'),
              LuxeRow(
                title: 'Voice coach',
                subtitle: 'Counts reps aloud and calls out form fixes.',
                trailing: Switch(
                  value: p.voiceCoach,
                  onChanged: (v) => _update(p.copyWith(voiceCoach: v)),
                ),
              ),
              const SectionTitle('Heart-rate sensor'),
              _HeartRateSection(monitor: services.heartRate),
              SectionTitle(iOS ? 'Apple Health' : 'Health Connect'),
              LuxeRow(
                title: p.healthConnected ? 'Connected' : 'Connect',
                subtitle: p.healthConnected
                    ? 'Readiness uses your sleep, resting heart rate and HRV.'
                    : 'Use sleep, resting heart rate and HRV from your watch or ring '
                          'for a daily readiness score.',
                showChevron: !p.healthConnected,
                onTap: p.healthConnected
                    ? null
                    : () async {
                        final ok = await services.health.connect();
                        if (ok) {
                          await _update(
                            user.profile.copyWith(healthConnected: true),
                          );
                        } else if (context.mounted) {
                          showLuxeToast(
                            context,
                            'Health data is not available on this device.',
                          );
                        }
                      },
              ),
              const _Line(),
              LuxeRow(
                title: 'Save workouts to Health',
                trailing: Switch(
                  value: p.saveToHealth,
                  onChanged: p.healthConnected
                      ? (v) => _update(p.copyWith(saveToHealth: v))
                      : null,
                ),
              ),
              const SectionTitle('Permissions'),
              for (final perm in AppPermission.values) ...[
                LuxeRow(
                  key: Key('permission-${perm.name}'),
                  leading: permissionCopy(perm).icon,
                  title: switch (perm) {
                    AppPermission.camera => 'Camera',
                    AppPermission.bluetooth => 'Bluetooth',
                    AppPermission.notifications => 'Notifications',
                  },
                  subtitle: switch (_access[perm]) {
                    Access.granted => 'Allowed',
                    Access.blocked => 'Off · turn on in Settings',
                    _ => 'Not allowed yet',
                  },
                  trailing: _access[perm] == Access.granted
                      ? const Icon(
                          Icons.check_rounded,
                          color: Luxe.sage,
                          size: 20,
                        )
                      : const Text(
                          'Allow',
                          style: TextStyle(
                            color: Luxe.gold,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                  onTap: _access[perm] == Access.granted
                      ? null
                      : () async {
                          await ensurePermission(context, perm);
                          await _refreshAccess();
                        },
                ),
                if (perm != AppPermission.values.last) const _Line(),
              ],
              const SectionTitle('Privacy'),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: Luxe.gutter),
                child: Text(
                  'Everything RepUp knows stays on this phone. There is no account, '
                  'no server and no internet access. The camera is analysed '
                  'on-device and never recorded, and friends sync directly '
                  'between phones over Bluetooth.',
                  style: TextStyle(color: Luxe.stone, height: 1.5),
                ),
              ),
              const SizedBox(height: 8),
              LuxeRow(
                key: const Key('erase-all'),
                title: 'Erase all data',
                subtitle: 'Workouts, progress, crew and profile.',
                trailing: const Icon(
                  Icons.delete_outline_rounded,
                  color: Luxe.ember,
                  size: 20,
                ),
                onTap: _erase,
              ),
              const SizedBox(height: 32),
              Center(
                child: Text('RepUp', style: Luxe.display(22, color: Luxe.ash)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) =>
      const Divider(indent: Luxe.gutter, endIndent: Luxe.gutter);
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
          child: const Text('Cancel', style: TextStyle(color: Luxe.stone)),
        ),
        TextButton(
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
    if (!await ensurePermission(context, AppPermission.bluetooth)) return;
    if (!context.mounted) return;
    unawaited(monitor.scan());
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: monitor,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Luxe.gutter, 0, Luxe.gutter, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Sensors nearby', style: Luxe.display(28)),
                    ),
                    if (monitor.connection == HrConnection.scanning)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      )
                    else
                      IconButton(
                        tooltip: 'Scan again',
                        onPressed: monitor.scan,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Chest straps, arm bands and watches broadcasting heart rate.',
                  style: TextStyle(color: Luxe.stone),
                ),
                const SizedBox(height: 12),
                if (monitor.connection == HrConnection.unavailable)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('Bluetooth is not available on this device.'),
                  ),
                for (final d in monitor.devices)
                  ListTile(
                    leading: const Icon(Icons.bluetooth_rounded),
                    title: Text(d.name),
                    subtitle: Text('Signal ${d.rssi} dBm'),
                    onTap: () {
                      Navigator.pop(context);
                      monitor.connect(d);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = monitor.connection;
    final connected = state == HrConnection.connected;
    return LuxeRow(
      leading: connected
          ? Icons.favorite_rounded
          : Icons.favorite_border_rounded,
      title: switch (state) {
        HrConnection.connected => '${monitor.deviceName}',
        HrConnection.connecting => 'Connecting…',
        HrConnection.scanning => 'Scanning…',
        HrConnection.unavailable => 'Bluetooth unavailable',
        HrConnection.disconnected => 'Pair a sensor',
      },
      subtitle: connected ? '${monitor.bpm ?? '–'} bpm · tap to disconnect' : 'Polar, Garmin, Wahoo, Coros straps or a watch broadcasting heart rate.',
      showChevron: !connected,
      onTap: connected ? monitor.disconnect : () => _pair(context),
    );
  }
}
