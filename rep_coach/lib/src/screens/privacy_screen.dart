import 'package:material_ui/material_ui.dart';

import '../l10n/i18n.dart';
import '../ui/luxe.dart';
import '../ui/repup_mark.dart';

/// What RepUp does with data, in plain words. Opened from You → Privacy, and
/// by Health Connect when it asks why RepUp wants access.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  static const route = '/privacy';

  @override
  Widget build(BuildContext context) {
    final sections = [
      (
        Icons.phone_iphone_rounded,
        t('On this phone'),
        t(
          'RepUp has no account, no server and no internet access. '
          'Everything it knows stays on this phone.',
        ),
      ),
      (
        Icons.videocam_outlined,
        t('Camera'),
        t(
          'The camera is analysed on the phone to count reps and check your '
          'form. Video is never recorded, stored or sent.',
        ),
      ),
      (
        Icons.favorite_border_rounded,
        t('Health data'),
        t(
          'With your permission, RepUp reads sleep, resting heart rate, '
          'heart-rate variability, steps and active energy from Health Connect '
          'or Apple Health to work out your daily readiness, and can save your '
          'workouts there. It is used only on this phone and never shared.',
        ),
      ),
      (
        Icons.bluetooth_rounded,
        t('Bluetooth'),
        t(
          'Bluetooth connects heart-rate sensors, and syncs with friends nearby '
          'when you choose to. Only your crew card, recent workouts and '
          'challenge scores are exchanged, directly between phones.',
        ),
      ),
      (
        Icons.notifications_none_rounded,
        t('Reminders'),
        t('Reminders are planned and shown by this phone.'),
      ),
      (
        Icons.delete_outline_rounded,
        t('Your choice'),
        t(
          'Erase everything at any time under You → Privacy; uninstalling '
          'RepUp deletes its data too. Your phone’s own backup may include '
          'RepUp, as it does other apps.',
        ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: const T('PRIVACY')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Luxe.gutter, 8, Luxe.gutter, 48),
        children: [
          const RepUpMark(size: 56),
          const SizedBox(height: 24),
          Text(t('Yours alone.'), style: Luxe.display(40, height: 1.05)),
          const SizedBox(height: 28),
          for (final (icon, title, body) in sections)
            Padding(
              padding: const EdgeInsets.only(bottom: 26),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: Luxe.gold, size: 22),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          body,
                          style: const TextStyle(
                            color: Luxe.stone,
                            height: 1.5,
                          ),
                        ),
                      ],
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
