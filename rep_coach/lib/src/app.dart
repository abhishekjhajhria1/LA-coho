import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'screens/app_shell.dart';
import 'services/health_service.dart';
import 'services/heart_rate.dart';
import 'services/history_store.dart';
import 'services/profile_store.dart';
import 'services/progress_service.dart';
import 'services/social_api.dart';
import 'services/voice_coach.dart';

/// App-wide dependencies, injectable for tests.
class AppServices {
  AppServices({
    required this.history,
    required this.createVoice,
    this.cameraAvailable = true,
    ProfileStore? profileStore,
    HeartRateMonitor? heartRate,
    HeartRateMonitor? demoHeartRate,
    this.health = const NoHealthService(),
    http.Client? httpClient,
  }) : profileStore = profileStore ?? MemoryProfileStore(),
       heartRate = heartRate ?? SimulatedHeartRateMonitor(),
       demoHeartRate = demoHeartRate ?? SimulatedHeartRateMonitor() {
    social = SocialSession(this.profileStore, client: httpClient);
  }

  final HistoryStore history;
  final VoiceCoach Function() createVoice;

  /// False in tests / environments without a camera: workouts use demo mode.
  final bool cameraAvailable;
  final ProfileStore profileStore;

  /// The user's real heart-rate sensor (Bluetooth).
  final HeartRateMonitor heartRate;

  /// Heart rate for demo workouts, so the HR features can be tried.
  final HeartRateMonitor demoHeartRate;
  final HealthService health;

  /// The profile and community account.
  late final SocialSession social;

  ProgressService get progress => ProgressService(history);

  /// Loads persisted state before the first frame.
  Future<void> init() => social.load();
}

class Services extends InheritedWidget {
  const Services({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Services>()!.services;

  @override
  bool updateShouldNotify(Services old) => old.services != services;
}

ThemeData buildTheme() {
  const seed = Color(0xFF00C2A8);
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: Brightness.dark,
    surface: const Color(0xFF101418),
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFF0B0F12),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Color(0xFF101418),
      indicatorColor: Color(0x3300C2A8),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
  );
}

class RepCoachApp extends StatelessWidget {
  const RepCoachApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return Services(
      services: services,
      child: MaterialApp(
        title: 'Rep Coach',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const AppShell(),
      ),
    );
  }
}
