// On-device smoke test: `flutter test integration_test` with a phone or
// emulator attached. Uses demo mode so no camera or athlete is needed.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/frb_generated.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/voice_coach.dart';
import 'package:rep_coach/src/widgets/rep_ring.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => RustLib.init());

  testWidgets('demo squats are counted end to end', (tester) async {
    await tester.pumpWidget(
      RepCoachApp(
        services: AppServices(
          history: MemoryHistoryStore(),
          createVoice: VoiceCoach.silent,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Squat'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Watch a demo'), 300);
    await tester.tap(find.text('Watch a demo'));
    await tester.pump(const Duration(milliseconds: 500));

    // Lead-in (1.5 s) + 3 demo reps (2.6 s each).
    await Future<void>.delayed(const Duration(seconds: 11));
    await tester.pump();

    final ring = tester.widget<RepRing>(find.byType(RepRing));
    expect(int.parse(ring.value), greaterThanOrEqualTo(3));

    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Squat results'), findsOneWidget);
  });
}
