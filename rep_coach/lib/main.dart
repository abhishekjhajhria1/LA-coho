import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/rust/frb_generated.dart';
import 'src/services/history_store.dart';
import 'src/services/voice_coach.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(
    RepCoachApp(
      services: AppServices(
        history: PrefsHistoryStore(),
        createVoice: () => VoiceCoach(tts: FlutterTts()),
      ),
    ),
  );
}
