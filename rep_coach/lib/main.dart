import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/rust/frb_generated.dart';
import 'src/services/crew.dart';
import 'src/services/health_service.dart';
import 'src/services/heart_rate.dart';
import 'src/services/history_store.dart';
import 'src/services/profile_store.dart';
import 'src/services/voice_coach.dart';

Future<void> main() async {
  runZonedGuarded(_start, (error, stack) {
    // Anything that escapes after start-up: log it instead of dying silently.
    debugPrint('Uncaught error: $error\n$stack');
  });
}

Future<void> _start() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await RustLib.init();
    final services = AppServices(
      history: PrefsHistoryStore(),
      profileStore: PrefsProfileStore(),
      crewStore: PrefsCrewStore(),
      createVoice: () => VoiceCoach(tts: FlutterTts()),
      heartRate: BleHeartRateMonitor(),
      health: PlatformHealthService(),
    );
    await services.init();
    runApp(RepUpApp(services: services));
  } catch (error, stack) {
    // Never leave the user staring at a blank screen: explain what failed.
    runApp(StartupErrorApp(error: error, stack: stack));
  }
  WidgetsBinding.instance.addPostFrameCallback((_) => _reportStarted());
}

/// Tells the Android side that the first frame is on screen, so its crash
/// recorder knows start-up succeeded.
Future<void> _reportStarted() async {
  try {
    await const MethodChannel('repup/startup').invokeMethod<void>('ready');
  } catch (_) {
    // Not on Android, or running in a test.
  }
}

/// Shown if the app cannot start (for example the native engine failed to
/// load on this device), with details the user can copy into a bug report.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.error, required this.stack});

  final Object error;
  final StackTrace stack;

  @override
  Widget build(BuildContext context) {
    final details = '$error\n\n$stack';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 48,
                    color: Colors.orangeAccent,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'RepUp couldn\'t start',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Something on this device stopped the app from starting. '
                    'Please copy the details below and send them to us.',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        details,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: details));
                      if (context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(const SnackBar(content: Text('Copied')));
                      }
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy details'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
