import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'screens/app_shell.dart';
import 'services/crew.dart';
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
    CrewStore? crewStore,
    Future<void> Function(String text)? shareText,
  }) : profileStore = profileStore ?? MemoryProfileStore(),
       heartRate = heartRate ?? SimulatedHeartRateMonitor(),
       demoHeartRate = demoHeartRate ?? SimulatedHeartRateMonitor(),
       crew = Crew(crewStore ?? MemoryCrewStore()),
       shareText = shareText ?? _systemShare {
    social = SocialSession(this.profileStore, client: httpClient);
  }

  static Future<void> _systemShare(String text) =>
      SharePlus.instance.share(ShareParams(text: text));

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

  /// Serverless community: friends, challenges and duels via share codes.
  final Crew crew;

  /// Opens the system share sheet (injectable for tests).
  final Future<void> Function(String text) shareText;

  ProgressService get progress => ProgressService(history);

  /// Loads persisted state before the first frame. Never throws for a bad
  /// saved state: each store falls back to defaults.
  Future<void> init() async {
    await social.load();
    await crew.load();
    unawaited(flushPendingPosts());
  }

  /// Sends community posts that were saved while offline.
  Future<int> flushPendingPosts() async {
    final api = social.api;
    if (api == null || !social.signedIn || crew.pendingPostCount == 0) {
      return 0;
    }
    try {
      return await crew.flushPending(api);
    } catch (_) {
      return 0;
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

class RepUpApp extends StatelessWidget {
  const RepUpApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return Services(
      services: services,
      child: MaterialApp(
        title: 'RepUp',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const AppShell(),
      ),
    );
  }
}
