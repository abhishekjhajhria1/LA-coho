import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/rust/frb_generated.dart';
import 'src/services/health_service.dart';
import 'src/services/heart_rate.dart';
import 'src/services/history_store.dart';
import 'src/services/profile_store.dart';
import 'src/services/voice_coach.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  final services = AppServices(
    history: PrefsHistoryStore(),
    profileStore: PrefsProfileStore(),
    createVoice: () => VoiceCoach(tts: FlutterTts()),
    heartRate: BleHeartRateMonitor(),
    health: PlatformHealthService(),
  );
  await services.init();
  runApp(RepCoachApp(services: services));
}
