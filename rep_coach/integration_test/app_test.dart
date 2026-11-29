// On-device smoke test: `flutter test integration_test` with a phone or
// emulator attached. Uses demo mode so no camera or athlete is needed.
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:integration_test/integration_test.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/rust/frb_generated.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/voice_coach.dart';
import 'package:rep_coach/src/widgets/rep_ring.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => RustLib.init());

  testWidgets('demo squats are counted end to end', (tester) async {
    await tester.pumpWidget(
      RepUpApp(
        services: AppServices(
          history: MemoryHistoryStore(),
          createVoice: VoiceCoach.silent,
          profileStore: MemoryProfileStore(const UserProfile(onboarded: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Squat'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Squat'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Watch a demo'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Watch a demo'));
    await tester.pump(const Duration(milliseconds: 500));

    // Countdown (3 s) + lead-in (1.5 s) + 3 demo reps (2.6 s each).
    await Future<void>.delayed(const Duration(seconds: 14));
    await tester.pump();

    final ring = tester.widget<RepRing>(find.byType(RepRing));
    expect(int.parse(ring.value), greaterThanOrEqualTo(2));

    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Squat results'), findsOneWidget);
  });
}
