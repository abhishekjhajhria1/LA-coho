import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'l10n/i18n.dart';
import 'rust/api/health.dart';
import 'rust/api/types.dart';
import 'screens/app_shell.dart';
import 'screens/privacy_screen.dart';
import 'services/crew.dart';
import 'services/health_service.dart';
import 'services/heart_rate.dart';
import 'services/history_store.dart';
import 'services/nearby.dart';
import 'services/permissions.dart';
import 'services/profile_store.dart';
import 'services/progress_service.dart';
import 'services/reminders.dart';
import 'services/voice_coach.dart';
import 'ui/luxe.dart';

/// App-wide dependencies, injectable for tests. Everything is stored on the
/// phone; RepUp has no server.
class AppServices {
  AppServices({
    required this.history,
    required this.createVoice,
    this.cameraAvailable = true,
    ProfileStore? profileStore,
    HeartRateMonitor? heartRate,
    HeartRateMonitor? demoHeartRate,
    this.health = const NoHealthService(),
    CrewStore? crewStore,
    Permissions? permissions,
    this.nearbyRadio,
    ReminderStore? reminderStore,
    NotificationScheduler? notifications,
    Future<void> Function(String text)? shareText,
  }) : profileStore = profileStore ?? MemoryProfileStore(),
       reminders = Reminders(
         reminderStore ?? MemoryReminderStore(),
         notifications ?? FakeNotificationScheduler(),
       ),
       heartRate = heartRate ?? SimulatedHeartRateMonitor(),
       demoHeartRate = demoHeartRate ?? SimulatedHeartRateMonitor(),
       crew = Crew(crewStore ?? MemoryCrewStore()),
       permissions = permissions ?? FakePermissions(),
       shareText = shareText ?? _systemShare {
    user = UserSession(this.profileStore);
  }

  static Future<void> _systemShare(String text) =>
      SharePlus.instance.share(ShareParams(text: text));

  final HistoryStore history;
  final VoiceCoach Function() createVoice;

  /// The selected tab, kept across the rebuild after a language change.
  int shellTab = 0;

  String? _launchRoute = PlatformDispatcher.instance.defaultRouteName;

  /// The route the platform opened the app with (Health Connect opens the
  /// privacy screen), used once: a language change rebuilds the app at home.
  String takeLaunchRoute() {
    final r = _launchRoute ?? Navigator.defaultRouteName;
    _launchRoute = null;
    return r;
  }

  /// False in tests / environments without a camera: workouts use demo mode.
  final bool cameraAvailable;
  final ProfileStore profileStore;

  /// The user's real heart-rate sensor (Bluetooth).
  final HeartRateMonitor heartRate;

  /// Heart rate for demo workouts, so the HR features can be tried.
  final HeartRateMonitor demoHeartRate;
  final HealthService health;

  /// The user's profile and settings.
  late final UserSession user;

  /// Friends, challenges and duels, synced phone to phone.
  final Crew crew;

  /// Camera and Bluetooth permission status and prompts.
  final Permissions permissions;

  /// Overrides the Bluetooth radio (tests).
  final NearbyRadio? nearbyRadio;

  /// Phone-to-phone sync over Bluetooth.
  late final NearbySync nearby = NearbySync(
    radio: nearbyRadio ?? BleNearbyRadio(),
    crew: crew,
    outgoing: _nearbyBundle,
  );

  Future<List<Map<String, Object?>>> _nearbyBundle() async {
    final records = await history.load();
    final report = await progress.report();
    final profile = user.profile;
    return crew.nearbyBundle(
      name: profile.displayName,
      records: records,
      report: report,
    );
  }

  /// Opens the system share sheet (injectable for tests).
  final Future<void> Function(String text) shareText;

  /// Water, meal, movement and workout reminders.
  final Reminders reminders;

  ProgressService get progress => ProgressService(history);

  /// Loads persisted state before the first frame. Never throws for a bad
  /// saved state: each store falls back to defaults.
  Future<void> init() async {
    await user.load();
    applyLanguage();
    user
      ..removeListener(_followLanguage)
      ..addListener(_followLanguage);
    await crew.load();
    await reminders.load();
    unawaited(replanReminders());
  }

  /// Switches language as soon as the profile changes (before the next
  /// frame) and re-words pending reminders.
  void _followLanguage() {
    if (AppLanguage.resolve(user.profile.language) == currentLanguage) return;
    applyLanguage();
    unawaited(replanReminders());
  }

  /// Applies the profile's language to the app, the engine and the voice.
  void applyLanguage() =>
      setAppLanguage(AppLanguage.resolve(user.profile.language));

  /// What the reminder planner needs to know about today.
  Future<ReminderContext> reminderContext() async {
    final records = await history.load();
    final report = await progress.report();
    var level = ReadinessLevel.unknown;
    final profile = user.profile;
    if (profile.healthConnected) {
      try {
        final snap = await health.snapshot();
        final (week, monthly) = ProgressService.trainingLoad(
          records,
          DateTime.now(),
        );
        level = computeReadiness(
          input: ReadinessInput(
            restingHr: snap?.restingHr,
            restingHrBaseline: snap?.restingHrBaseline,
            hrvMs: snap?.hrvMs,
            hrvBaselineMs: snap?.hrvBaselineMs,
            sleepHours: snap?.sleepHours,
            load7D: week,
            load28DWeeklyAvg: monthly,
          ),
        ).level;
      } catch (_) {}
    }
    return ReminderContext(
      now: DateTime.now(),
      lastWorkout: records.firstOrNull,
      streakDays: report.currentStreakDays,
      readiness: level,
    );
  }

  /// Re-plans upcoming reminders; never throws.
  Future<void> replanReminders() async {
    try {
      await reminders.replan(await reminderContext());
    } catch (e) {
      debugPrint('Reminder planning failed: $e');
    }
  }
}

class Services extends InheritedWidget {
  const Services({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Services>()!.services;

  @override
  bool updateShouldNotify(Services old) => old.services != services;
}

ThemeData buildTheme() => buildLuxeTheme();

class RepUpApp extends StatelessWidget {
  const RepUpApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return Services(
      services: services,
      child: ListenableBuilder(
        listenable: services.user,
        builder: (context, _) {
          final language = AppLanguage.resolve(services.user.profile.language);
          if (language != currentLanguage) services.applyLanguage();
          return MaterialApp(
            // A new key rebuilds every screen in the new language.
            key: ValueKey(language),
            title: 'RepUp',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            locale: language.locale,
            supportedLocales: [for (final l in AppLanguage.values) l.locale],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const AppShell(),
            routes: {PrivacyScreen.route: (_) => const PrivacyScreen()},
            initialRoute: services.takeLaunchRoute(),
          );
        },
      ),
    );
  }
}
