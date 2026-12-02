import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../services/permissions.dart';
import '../ui/luxe.dart';
import '../ui/repup_mark.dart';
import '../ui/permission_gate.dart';
import '../l10n/i18n.dart';

/// First launch: what RepUp is, the permissions it needs (each asked in
/// context and skippable), and the user's name.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  final _name = TextEditingController();
  int _page = 0;
  bool _busy = false;
  final _granted = <String>{};

  static const _count = 6;

  @override
  void dispose() {
    _pages.dispose();
    _name.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < _count - 1) {
      _pages.nextPage(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _ask(AppPermission permission) async {
    setState(() => _busy = true);
    final permissions = Services.of(context).permissions;
    var access = await permissions.request(permission);
    if (access == Access.blocked && mounted) {
      // Already refused earlier: offer Settings instead of a dead button.
      access = await ensurePermission(context, permission)
          ? Access.granted
          : Access.blocked;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (access == Access.granted) _granted.add(permission.name);
    });
    _next();
  }

  /// Notifications on: start with water and a daily workout reminder.
  Future<void> _allowReminders() async {
    setState(() => _busy = true);
    final services = Services.of(context);
    final access = await services.permissions.request(
      AppPermission.notifications,
    );
    if (access == Access.granted) {
      await services.reminders.update(
        services.reminders.settings.copyWith(water: true, workout: true),
        await services.reminderContext(),
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (access == Access.granted) _granted.add('notifications');
    });
    _next();
  }

  Future<void> _connectHealth() async {
    setState(() => _busy = true);
    final services = Services.of(context);
    final ok = await services.health.connect();
    if (ok) {
      await services.user.update(
        services.user.profile.copyWith(healthConnected: true),
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _granted.add('health');
    });
    _next();
  }

  Future<void> _finish() async {
    final user = Services.of(context).user;
    final name = _name.text.trim();
    await user.update(
      user.profile.copyWith(onboarded: true, name: name.isEmpty ? null : name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _Page(
        eyebrow: 'RepUp',
        title: t('Train with\nquiet precision.'),
        body: t(
          'A private coach that counts every rep, refines your form and '
          'keeps everything on your phone.',
        ),
        primary: t('Begin'),
        onPrimary: _next,
      ),
      _Page(
        eyebrow: t('Camera'),
        title: permissionCopy(AppPermission.camera).title,
        body: permissionCopy(AppPermission.camera).message,
        icon: Icons.videocam_outlined,
        primary: _granted.contains('camera')
            ? t('Continue')
            : t('Allow camera'),
        onPrimary: _granted.contains('camera')
            ? _next
            : () => _ask(AppPermission.camera),
        onSkip: _next,
      ),
      _Page(
        eyebrow: t('Nearby'),
        title: permissionCopy(AppPermission.bluetooth).title,
        body: permissionCopy(AppPermission.bluetooth).message,
        icon: Icons.bluetooth_rounded,
        primary: _granted.contains('bluetooth')
            ? t('Continue')
            : t('Allow Bluetooth'),
        onPrimary: _granted.contains('bluetooth')
            ? _next
            : () => _ask(AppPermission.bluetooth),
        onSkip: _next,
      ),
      _Page(
        eyebrow: t('Readiness'),
        title: t('Know when\nto push.'),
        body: t(
          'Connect Apple Health or Health Connect to read sleep, resting '
          'heart rate and HRV for a daily readiness score. It never leaves '
          'your phone.',
        ),
        icon: Icons.favorite_border_rounded,
        primary: _granted.contains('health')
            ? t('Continue')
            : t('Connect Health'),
        onPrimary: _granted.contains('health') ? _next : _connectHealth,
        onSkip: _next,
      ),
      _Page(
        eyebrow: t('Reminders'),
        title: permissionCopy(AppPermission.notifications).title,
        body: permissionCopy(AppPermission.notifications).message,
        icon: Icons.notifications_none_rounded,
        primary: _granted.contains('notifications')
            ? t('Continue')
            : t('Allow notifications'),
        onPrimary: _granted.contains('notifications') ? _next : _allowReminders,
        onSkip: _next,
      ),
      _Page(
        eyebrow: t('Almost there'),
        title: t('What should we\ncall you?'),
        body: t(
          'Shown to friends when your phones sync. You can change it any time.',
        ),
        icon: Icons.person_outline_rounded,
        primary: t('Enter RepUp'),
        onPrimary: _finish,
        field: TextField(
          key: const Key('onboarding-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          maxLength: 40,
          style: Luxe.display(30),
          decoration: InputDecoration(
            hintText: t('Your name'),
            counterText: '',
            filled: false,
            border: UnderlineInputBorder(
              borderSide: BorderSide(color: Luxe.line),
            ),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: Luxe.line),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: Luxe.gold),
            ),
          ),
          onSubmitted: (_) => _finish(),
        ),
      ),
    ];
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Luxe.gutter,
                16,
                Luxe.gutter,
                0,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < _count; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        height: 2,
                        margin: EdgeInsets.only(right: i == _count - 1 ? 0 : 6),
                        color: i <= _page ? Luxe.ivory : Luxe.line,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (p) => setState(() => _page = p),
                children: [
                  for (final p in pages) _PageView(page: p, busy: _busy),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Page {
  const _Page({
    required this.eyebrow,
    required this.title,
    required this.body,
    this.icon,
    required this.primary,
    required this.onPrimary,
    this.onSkip,
    this.field,
  });
  final String eyebrow;
  final String title;
  final String body;

  /// Shown in a halo; the welcome page shows the RepUp mark instead.
  final IconData? icon;
  final String primary;
  final VoidCallback onPrimary;
  final VoidCallback? onSkip;
  final Widget? field;
}

class _PageView extends StatelessWidget {
  const _PageView({required this.page, required this.busy});
  final _Page page;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: Luxe.gutter),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(flex: 2),
                if (page.icon case final icon?)
                  _Halo(icon: icon)
                else
                  const RepUpMark(size: 88),
                const SizedBox(height: 48),
                Eyebrow(page.eyebrow, color: Luxe.gold),
                const SizedBox(height: 16),
                Text(page.title, style: Luxe.display(46, height: 1.02)),
                const SizedBox(height: 20),
                Text(
                  page.body,
                  style: const TextStyle(
                    fontSize: 16,
                    color: Luxe.stone,
                    height: 1.5,
                  ),
                ),
                if (page.field != null) ...[
                  const SizedBox(height: 28),
                  page.field!,
                ],
                const Spacer(flex: 3),
                FilledButton(
                  onPressed: busy ? null : page.onPrimary,
                  child: busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(page.primary),
                ),
                SizedBox(
                  height: 56,
                  child: page.onSkip == null
                      ? null
                      : Center(
                          child: TextButton(
                            onPressed: busy ? null : page.onSkip,
                            child: const T(
                              'Not now',
                              style: TextStyle(color: Luxe.stone),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin gold ring around an icon: the onboarding illustration.
class _Halo extends StatelessWidget {
  const _Halo({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 88,
    height: 88,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: Luxe.goldDim),
      gradient: const RadialGradient(
        colors: [Color(0x22CFB27C), Color(0x00CFB27C)],
      ),
    ),
    child: Icon(icon, color: Luxe.gold, size: 34),
  );
}
