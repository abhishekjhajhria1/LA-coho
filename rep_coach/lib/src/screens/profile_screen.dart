import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../l10n/i18n.dart';
import '../rust/api/types.dart';
import '../services/heart_rate.dart';
import '../services/permissions.dart';
import '../services/profile_store.dart';
import '../ui/luxe.dart';
import 'privacy_screen.dart';
import '../ui/repup_mark.dart';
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
                // The app, engine and reminders follow (see AppServices).
                await services.user.update(p.copyWith(language: code));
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
      title: t('Erase everything?'),
      message: t(
        'Your workouts, progress, badges and crew are deleted from this phone. '
        'There is no copy anywhere else, so this cannot be undone.',
      ),
      children: [
        Builder(
          builder: (sheet) => FilledButton(
            key: const Key('erase-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Luxe.ember),
            onPressed: () => Navigator.pop(sheet, true),
            child: const T('Erase all data'),
          ),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (sheet) => TextButton(
            onPressed: () => Navigator.pop(sheet, false),
            child: const T('Keep my data', style: TextStyle(color: Luxe.stone)),
          ),
        ),
      ],
    );
    if (ok != true) return;
    await services.history.clear();
    await services.crew.erase();
    await services.user.update(const UserProfile(onboarded: true));
    if (mounted) showLuxeToast(context, t('Everything has been erased.'));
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
                eyebrow: t('You'),
                title: p.name.trim().isEmpty
                    ? t('Your profile.')
                    : '${p.name.trim()}.',
              ),
              SectionTitle(t('About you')),
              LuxeRow(
                title: t('Name'),
                subtitle: p.name.isEmpty ? t('Add your name') : p.name,
                showChevron: true,
                onTap: () async {
                  final v = await _prompt(context, t('Your name'), p.name);
                  if (v != null) await _update(p.copyWith(name: v));
                },
              ),
              const _Line(),
              LuxeRow(
                title: t('Age'),
                subtitle: '${p.age}',
                showChevron: true,
                onTap: () async {
                  final v = int.tryParse(
                    await _prompt(
                          context,
                          t('Age'),
                          '${p.age}',
                          number: true,
                        ) ??
                        '',
                  );
                  if (v != null && v >= 10 && v <= 100) {
                    await _update(p.copyWith(age: v));
                  }
                },
              ),
              const _Line(),
              LuxeRow(
                title: t('Weight'),
                subtitle: tf('{0} kg', [p.weightKg.toStringAsFixed(0)]),
                showChevron: true,
                onTap: () async {
                  final v = double.tryParse(
                    await _prompt(
                          context,
                          t('Weight in kg'),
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
                title: t('Maximum heart rate'),
                subtitle: tf(
                  p.maxHrOverride == null
                      ? t('{0} bpm, estimated')
                      : t('{0} bpm'),
                  [p.maxHr],
                ),
                showChevron: true,
                onTap: () async {
                  final v = int.tryParse(
                    await _prompt(
                          context,
                          t('Max heart rate (leave blank to estimate)'),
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
                    for (final (s, label) in [
                      (Sex.female, t('Female')),
                      (Sex.male, t('Male')),
                      (Sex.unspecified, t('Other')),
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
                child: T(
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
              SectionTitle(t('Coaching')),
              LuxeRow(
                title: t('Voice coach'),
                subtitle: t('Counts reps aloud and calls out form fixes.'),
                trailing: Switch(
                  value: p.voiceCoach,
                  onChanged: (v) => _update(p.copyWith(voiceCoach: v)),
                ),
              ),
              SectionTitle(t('Heart-rate sensor')),
              _HeartRateSection(monitor: services.heartRate),
              SectionTitle(iOS ? t('Apple Health') : t('Health Connect')),
              LuxeRow(
                title: p.healthConnected ? t('Connected') : t('Connect'),
                subtitle: p.healthConnected
                    ? t('Readiness uses your sleep, resting heart rate and HRV.')
                    : t(
                        'Use sleep, resting heart rate and HRV from your watch or ring '
                        'for a daily readiness score.',
                      ),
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
                            t('Health data is not available on this device.'),
                          );
                        }
                      },
              ),
              const _Line(),
              LuxeRow(
                title: t('Save workouts to Health'),
                trailing: Switch(
                  value: p.saveToHealth,
                  onChanged: p.healthConnected
                      ? (v) => _update(p.copyWith(saveToHealth: v))
                      : null,
                ),
              ),
              SectionTitle(t('Permissions')),
              for (final perm in AppPermission.values) ...[
                LuxeRow(
                  key: Key('permission-${perm.name}'),
                  leading: permissionCopy(perm).icon,
                  title: switch (perm) {
                    AppPermission.camera => t('Camera'),
                    AppPermission.bluetooth => t('Bluetooth'),
                    AppPermission.notifications => t('Notifications'),
                  },
                  subtitle: switch (_access[perm]) {
                    Access.granted => t('Allowed'),
                    Access.blocked => t('Off · turn on in Settings'),
                    _ => t('Not allowed yet'),
                  },
                  trailing: _access[perm] == Access.granted
                      ? const Icon(
                          Icons.check_rounded,
                          color: Luxe.sage,
                          size: 20,
                        )
                      : const T(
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
              SectionTitle(t('Privacy')),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: Luxe.gutter),
                child: T(
                  'Everything RepUp knows stays on this phone. There is no account, '
                  'no server and no internet access. The camera is analysed '
                  'on-device and never recorded, and friends sync directly '
                  'between phones over Bluetooth.',
                  style: TextStyle(color: Luxe.stone, height: 1.5),
                ),
              ),
              const SizedBox(height: 8),
              LuxeRow(
                key: const Key('privacy-row'),
                leading: Icons.shield_outlined,
                title: t('How RepUp handles your data'),
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PrivacyScreen(),
                  ),
                ),
              ),
              LuxeRow(
                key: const Key('erase-all'),
                title: t('Erase all data'),
                subtitle: t('Workouts, progress, crew and profile.'),
                trailing: const Icon(
                  Icons.delete_outline_rounded,
                  color: Luxe.ember,
                  size: 20,
                ),
                onTap: _erase,
              ),
              const SizedBox(height: 32),
              const Center(child: RepUpLogo(height: 26, color: Luxe.ash)),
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
          child: const T('Cancel', style: TextStyle(color: Luxe.stone)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, ctrl.text.trim()),
          child: const T('Save'),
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
                      child: T('Sensors nearby', style: Luxe.display(28)),
                    ),
                    if (monitor.connection == HrConnection.scanning)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 1.5),
                      )
                    else
                      IconButton(
                        tooltip: t('Scan again'),
                        onPressed: monitor.scan,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                const T(
                  'Chest straps, arm bands and watches broadcasting heart rate.',
                  style: TextStyle(color: Luxe.stone),
                ),
                const SizedBox(height: 12),
                if (monitor.connection == HrConnection.unavailable)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: T('Bluetooth is not available on this device.'),
                  ),
                for (final d in monitor.devices)
                  ListTile(
                    leading: const Icon(Icons.bluetooth_rounded),
                    title: Text(d.name),
                    subtitle: Text(tf('Signal {0} dBm', [d.rssi])),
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
        HrConnection.connecting => t('Connecting…'),
        HrConnection.scanning => t('Scanning…'),
        HrConnection.unavailable => t('Bluetooth unavailable'),
        HrConnection.disconnected => t('Pair a sensor'),
      },
      subtitle: connected
          ? tf('{0} bpm · tap to disconnect', [monitor.bpm ?? '–'])
          : t(
              'Polar, Garmin, Wahoo, Coros straps or a watch broadcasting heart rate.',
            ),
      showChevron: !connected,
      onTap: connected ? monitor.disconnect : () => _pair(context),
    );
  }
}
