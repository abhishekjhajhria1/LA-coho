import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/app.dart';
import 'package:rep_coach/src/l10n/i18n.dart';
import 'package:rep_coach/src/l10n/strings.g.dart';
import 'package:rep_coach/src/rust/api/exercises.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/screens/programs.dart';
import 'package:rep_coach/src/services/history_store.dart';
import 'package:rep_coach/src/services/permissions.dart';
import 'package:rep_coach/src/services/profile_store.dart';
import 'package:rep_coach/src/services/reminders.dart';
import 'package:rep_coach/src/services/voice_coach.dart';

import '../tool/i18n_scanner.dart';
import 'test_helpers.dart';

void main() {
  setUpAll(initRustForTests);
  tearDown(() => setAppLanguage(AppLanguage.en));

  group('coverage', () {
    final tsv = readTsv(File('lib/src/l10n/strings.tsv').readAsStringSync());
    final used = <String>{
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            !f.path.contains('/rust/') &&
            !f.path.endsWith('.g.dart'))
          ...translationKeys(f.readAsStringSync()),
    };

    test('every string in the app is translated into every language', () {
      expect(used.length, greaterThan(400));
      expect(problems(tsv, used), isEmpty);
    });

    test('preset programs, named by English ids, are translated too', () {
      final dynamicKeys = {
        for (final p in presetPrograms) ...[p.name, p.description],
      };
      expect(problems(tsv, dynamicKeys), isEmpty);
    });

    test('strings.g.dart is up to date with strings.tsv', () {
      expect(kStrings.keys.toSet(), tsv.keys.toSet());
      for (final MapEntry(:key, :value) in tsv.entries) {
        expect(kStrings[key], value, reason: key);
      }
    });

    test('the scanner sees through layouts the app uses', () {
      const src = r'''
        T('Plain'); const T('Const', style: s);
        t("Double"); tf('Hi {0}', [n]); t('Two ' 'parts');
        tp(n, 'One {0}', 'Many {0}'); tp(x.days, 'A', 'B', [y]);
        Text('Not this'); foo.t('Nor this'); '$skip';
      ''';
      expect(translationKeys(src).toList(), [
        'Plain',
        'Const',
        'Double',
        'Hi {0}',
        'Two parts',
        'One {0}',
        'Many {0}',
        'A',
        'B',
      ]);
    });
  });

  group('helpers', () {
    test('English is the key and the fallback', () {
      expect(t('Cancel'), 'Cancel');
      setAppLanguage(AppLanguage.hi);
      expect(t('Cancel'), 'रद्द करें');
      expect(t('Not a key at all'), 'Not a key at all');
    });

    test('templates and plurals fill their placeholders', () {
      setAppLanguage(AppLanguage.de);
      expect(tf('Synced with {0}', ['Bo']), 'Mit Bo synchronisiert');
      expect(tp(1, '{0} day', '{0} days'), '1 Tag');
      expect(tp(3, '{0} day', '{0} days'), '3 Tage');
      setAppLanguage(AppLanguage.es);
      expect(
        tp(2, '{1} reps in {0} day', '{1} reps in {0} days', [100]),
        '100 repeticiones en 2 días',
      );
    });

    test('dates use the language too', () {
      final d = DateTime(2026, 3, 2, 18, 30); // A Monday.
      setAppLanguage(AppLanguage.en);
      expect(formatDayDate(d), contains('Monday'));
      setAppLanguage(AppLanguage.de);
      expect(formatDayDate(d), contains('Montag'));
      expect(formatShortDateTime(d), contains('18:30'));
      setAppLanguage(AppLanguage.fr);
      expect(formatDate(d), contains('2026'));
      expect(formatDayDate(d), contains('lundi'));
      setAppLanguage(AppLanguage.hi);
      expect(formatDayDate(d), contains('सोमवार'));
      setAppLanguage(AppLanguage.es);
      expect(formatDayDate(d), contains('lunes'));
    });

    test('codes resolve, unknown ones fall back to the phone', () {
      expect(AppLanguage.fromCode('hi-IN'), AppLanguage.hi);
      expect(AppLanguage.fromCode('de_AT'), AppLanguage.de);
      expect(AppLanguage.fromCode('ja'), isNull);
      expect(AppLanguage.resolve('fr'), AppLanguage.fr);
      expect(AppLanguage.resolve(''), AppLanguage.system);
    });
  });

  testWidgets('picking Hindi switches the app, the engine and reminders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final store = MemoryProfileStore(
      const UserProfile(name: 'Asha', onboarded: true),
    );
    final scheduler = FakeNotificationScheduler();
    final services = AppServices(
      history: MemoryHistoryStore(),
      createVoice: VoiceCoach.silent,
      cameraAvailable: false,
      profileStore: store,
      permissions: FakePermissions(),
      reminderStore: MemoryReminderStore(const ReminderSettings(water: true)),
      notifications: scheduler,
    );
    await services.init();
    await tester.pumpWidget(RepUpApp(services: services));
    await tester.pumpAndSettle();

    await tester.tap(find.text('You'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('language-row')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('language-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('language-hi')));
    await tester.pumpAndSettle();

    expect(currentLanguage, AppLanguage.hi);
    expect((await store.load()).language, 'hi');
    // Still on the You tab, now in Hindi.
    expect(find.text('आप'), findsWidgets);
    expect(find.text('ट्रेन'), findsOneWidget);
    expect(find.text('You'), findsNothing);
    // The engine speaks Hindi too.
    expect(exerciseInfo(kind: ExerciseKind.squat).name, 'स्क्वाट');
    // Reminders were re-planned in Hindi.
    expect(scheduler.scheduled.first.title, 'पानी का ब्रेक');

    // And back to following the phone.
    await tester.scrollUntilVisible(
      find.byKey(const Key('language-row')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('language-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('language-')));
    await tester.pumpAndSettle();
    expect((await store.load()).language, '');
    expect(currentLanguage, AppLanguage.system);
  });
}
