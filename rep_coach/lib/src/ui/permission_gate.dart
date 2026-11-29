import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../services/permissions.dart';
import 'luxe.dart';
import '../l10n/i18n.dart';

class PermissionCopy {
  const PermissionCopy({
    required this.icon,
    required this.title,
    required this.message,
    required this.allow,
    required this.blocked,
  });
  final IconData icon;
  final String title;
  final String message;
  final String allow;
  final String blocked;
}

PermissionCopy permissionCopy(AppPermission permission) => switch (permission) {
  AppPermission.camera => PermissionCopy(
    icon: Icons.videocam_outlined,
    title: t('Your camera,\nyour coach.'),
    message: t(
      'RepUp watches your movement to count every rep and refine your form. '
      'Frames are analysed on this phone and never recorded, stored or sent.',
    ),
    allow: t('Allow camera'),
    blocked: t(
      'Camera access is turned off for RepUp. Turn it on in Settings to '
      'count reps with the camera.',
    ),
  ),
  AppPermission.notifications => PermissionCopy(
    icon: Icons.notifications_none_rounded,
    title: t('Little nudges,\nright on time.'),
    message: t(
      'Reminders to drink water, eat well, move during long days and keep '
      'your training going. Planned on this phone, never sent from a server.',
    ),
    allow: t('Allow notifications'),
    blocked: t(
      'Notifications are turned off for RepUp. Turn them on in Settings to '
      'get reminders.',
    ),
  ),
  AppPermission.bluetooth => PermissionCopy(
    icon: Icons.bluetooth_rounded,
    title: t('Your crew,\nin the room.'),
    message: t(
      'When friends are near, RepUp syncs challenges and progress directly '
      'between phones over Bluetooth, and reads heart-rate straps. '
      'No accounts, no cloud.',
    ),
    allow: t('Allow Bluetooth'),
    blocked: t(
      'Bluetooth ("Nearby devices") is turned off for RepUp. Turn it on in '
      'Settings to sync with friends nearby.',
    ),
  ),
};

/// Makes sure [permission] is granted, explaining why before the system
/// prompt and pointing to Settings when the system won't ask again.
/// Returns true when granted.
Future<bool> ensurePermission(
  BuildContext context,
  AppPermission permission,
) async {
  final permissions = Services.of(context).permissions;
  var access = await permissions.status(permission);
  if (access == Access.granted) return true;
  if (!context.mounted) return false;
  final copy = permissionCopy(permission);

  if (access != Access.blocked) {
    final go = await showLuxeSheet<bool>(
      context,
      title: copy.title,
      message: copy.message,
      children: [
        Builder(
          builder: (sheet) => FilledButton(
            key: const Key('permission-allow'),
            onPressed: () => Navigator.pop(sheet, true),
            child: Text(copy.allow),
          ),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (sheet) => TextButton(
            onPressed: () => Navigator.pop(sheet, false),
            child: const T('Not now', style: TextStyle(color: Luxe.stone)),
          ),
        ),
      ],
    );
    if (go != true) return false;
    access = await permissions.request(permission);
    if (access == Access.granted) return true;
  }
  if (access == Access.blocked && context.mounted) {
    final open = await showLuxeSheet<bool>(
      context,
      title: t('Turn it on\nin Settings.'),
      message: copy.blocked,
      children: [
        Builder(
          builder: (sheet) => FilledButton(
            onPressed: () => Navigator.pop(sheet, true),
            child: const T('Open Settings'),
          ),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (sheet) => TextButton(
            onPressed: () => Navigator.pop(sheet, false),
            child: const T('Not now', style: TextStyle(color: Luxe.stone)),
          ),
        ),
      ],
    );
    if (open == true) await permissions.openSettings();
  }
  return false;
}
