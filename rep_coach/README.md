# RepUp

<img src="assets/brand/repup-logo.svg" alt="RepUp" width="320">

A private, camera-based training coach for Android and iOS. RepUp **counts your
reps**, **coaches your form out loud**, reads your **wearables**, and lets you
**compete with friends nearby**. Everything stays on the phone: there is no
account, no server and no internet access. Built with **Flutter** for the UI
and **Rust** for the analysis engine, connected with
[flutter_rust_bridge](https://cjycode.com/flutter_rust_bridge/).

Prop your phone up, step back and move. RepUp tracks 33 body landmarks, counts
every full rep, ignores half reps, and tells you when to go deeper, keep your
chest up, stop your hips sagging, slow the way down, and more.

## Features

### Counting
- **16 movements**: 13 rep-based plus 2 timed holds. Bicep curls, high knees and
  mountain climbers are counted **per side**.
- **Session modes**: sets × reps with a rest timer, **AMRAP** (as many reps as
  possible in a time cap) and **Tabata** intervals.
- **Programs**: guided circuits (Full Body Blast, Leg Day, Upper Body Burn, Core
  Crusher, HIIT Inferno) with rest screens between movements.
- **Today's session**: a one-tap workout on the Train tab, chosen from your
  readiness (HIIT when you're fresh, something lighter when you need recovery).
- **Per-rep analytics**: form score (0–100), range of motion, and tempo split into
  the lowering and lifting halves, plus left/right balance.

### Coaching
- **Real-time form cues**, spoken and on screen, with the faulty joints
  highlighted on the skeleton overlay.
- Setup help: step into view, move back, turn sideways, face the camera.
- **Coach-suggested targets** (progressive overload) from your last session.
- A results screen with tips for your most common faults.

### Smart reminders
- **During a workout** the coach suggests water about every 10 minutes of
  activity (every 7 when your heart rate is high), always at a natural pause:
  rest, the countdown, or when the target is reached. It suggests a **breather**
  when your form fades or your reps slow within a set, and asks you to **ease
  off** when your heart rate stays above 92% of maximum.
- **After a workout** the results screen suggests how much to drink and whether
  to eat soon, and can remind you to refuel in 45 minutes.
- **Through the day**, optional local notifications for water, meals, movement
  breaks and training, planned around what you did. You get more water after
  training, a protein-focused meal after a workout, no move break right after
  one, and no workout nudge once you've trained. The wording follows your
  readiness and streak. Everything is planned on the phone; nothing comes from
  a server.

### Languages
- **English, हिन्दी, Español, Français, Deutsch**. By default RepUp follows the
  phone's language; change it under You → Language. The coach's voice, exercise
  guides, readiness text, dates and reminders all switch too.

### Wearables & health
- **Live heart rate** from any Bluetooth LE strap or watch broadcasting heart
  rate: BPM, zones, time in zone and HR-based calories.
- **Apple Health / Health Connect**: sleep, resting heart rate, HRV, steps and
  active energy feed a **daily readiness score** (Push / Steady / Recover).
  Workouts can be saved back to Health.

### Progress
- **XP and levels**, weighted by form, **21 badges**, **personal records**, a
  weekly chart and day streaks.

### Crew: friends, without a server
- **Nearby sync over Bluetooth.** Open Crew on two phones and tap *Search
  nearby*. The phones find each other and swap crew cards, recent workouts,
  challenges and live scores directly. Nothing goes through the internet.
- **Challenges** (for example "500 squats this week") and **duels** (best single
  set wins). Standings update every time you meet.
- **Leaderboard** across your crew: reps this week or all time, streak, level.
- **Friends far away**: send a checksummed code over any chat app (crew card,
  workout, invite or score) and paste theirs in.
- **Share cards**: Noir, Ivory or Mono posters for stories or posts, with a
  fine-line drawing of your best rep.

### Privacy and permissions
- Pose detection runs **on-device** (Google ML Kit). No video is recorded.
- **No internet permission** in release builds. Plugins' usage logging, such as
  ML Kit's, is removed in the manifest.
- **Asked in context**: first launch walks through camera, Bluetooth, Health and
  notifications, each skippable. Later, RepUp explains why before the system prompt (starting
  a camera workout, searching nearby, pairing a sensor) and points to Settings
  if access was turned off.
- **Erase all data** under You → Privacy.

### Design
A near-black canvas, warm ivory type and a single champagne accent, with
hairline structure and generous space. Headlines and numerals use
**Instrument Serif**, and text uses **Inter**. Both are bundled under the SIL
Open Font License (`assets/fonts`), so nothing is fetched at runtime.
Design tokens and shared components live in `lib/src/ui/luxe.dart`.

The logo is a rep ring whose dot rises out of it, around a serif R. Every icon
(adaptive Android icon with a themed variant, iOS icons, the notification icon,
the Play Store icon and the in-app mark) is generated from one geometry source,
`tool/brand/brand.py`, into `assets/brand/` and the platform folders. Launch
screens are dark on both platforms, so there is no white flash.

## Google Play

Store text, graphics and screenshots in five languages are in
`fastlane/metadata/android/`. [`store/README.md`](store/README.md) walks
through publishing: upload key (`tool/make_upload_key.sh`), app bundle, privacy
policy (`store/privacy-policy.md`), and the Data safety, Health Connect and
content-rating answers.

## How Nearby sync works

Each phone is both a Bluetooth LE GATT **server** (advertising the RepUp
service) and a **client** (scanning for it). When a client finds a phone:

1. It connects and negotiates the MTU.
2. It **pulls** the other phone's bundle page by page (write the page index to a
   control characteristic, read the page from a data characteristic).
3. It **pushes** its own bundle in frames to an inbox characteristic.
4. Both phones import, so one connection syncs both ways.

A bundle is gzip-compressed JSON containing: a fresh crew card, workouts from
the last 14 days, the challenges you're in and your live score in each.
Friends' data is never passed on to third phones. Searching stops after three
minutes, or when the app goes to the background, to save battery. The protocol
lives in `lib/src/services/nearby.dart` and is tested with an in-memory radio.

## Supported devices

Phones and tablets from roughly the last four years:
- **Android 12+** (API 31) on 64-bit and 32-bit ARM. Some budget Android Go
  phones still run 32-bit Android. `x86_64` is included for emulators and
  Chromebooks. Targets Android 16 (API 36), and every 64-bit native library is
  aligned for 16 KB memory pages.
- **iOS 16+** (iPhone 14 / SE 3rd gen and newer).

`flutter build apk --release` produces one APK for all of these. For Google
Play, `flutter build appbundle` lets the store deliver the right slice to each
phone.

### When the app won't start
- A Dart error during start-up shows a "RepUp couldn't start" screen.
- A crash below Flutter (Java/Kotlin, native engine or GPU driver, ANR) is
  recorded by `CrashRecorder`, using an uncaught-exception handler plus
  Android's `ApplicationExitInfo` and the native tombstone. The next launch
  shows the details with **Copy details** / **Share details** and **Try
  compatibility mode**, which restarts with the Skia renderer.
- The launcher entry (`LaunchActivity`) runs in a separate `:launcher` process,
  so it works even when the main process dies in a plugin's start-up code.
- Release builds skip R8 shrinking (`shrink=false` in `android/gradle.properties`).

## Architecture

```
Camera ─► ML Kit pose (on-device) ─► 33 landmarks ─► Rust engine (sync FFI) ─► reps, cues, scores
BLE strap ─► 0x2A37 packets ───────────────────────► Rust health (HR, zones, kcal)
Health app ─► sleep / RHR / HRV ───────────────────► Rust readiness
History ───────────────────────────────────────────► Rust progress (XP, badges, PRs)
Crew ◄── Bluetooth LE (phone to phone) / message codes ──► friends' phones
```

The Rust crate (`rust/src/engine`):
- **metrics**: joint angles, body line, torso lean, symmetry and camera view
- **filter**: a One Euro filter that removes detector jitter without adding lag
- **counter**: a hysteresis rep state machine
  (`Waiting → Rest → Moving → Peak → Returning`)
- **session**: form checks, cue rate-limiting, per-side merging, holds, summary
- **exercises**: thresholds and coaching text for all 16 movements
- **health**: BLE heart-rate decoding, zones, training load, calories, readiness
- **progress**: XP, levels, badges, personal records, streaks, target suggestions
- **i18n**: engine text in five languages (`strings.tsv`, keyed by the English)
- **synth**: synthetic athletes for tests and demo mode

## Project layout

```
rep_coach/
├── lib/src/
│   ├── pose/          camera + ML Kit source, demo source
│   ├── workout/       plans (sets/AMRAP/Tabata) and WorkoutController
│   ├── services/      voice coach, history, profile, heart rate (BLE), health,
│   │                  progress, crew (codes), nearby (BLE sync), permissions,
│   │                  wellness (in-workout coach), reminders (notifications)
│   ├── l10n/          t()/tf()/tp(), the T widget, strings.tsv → strings.g.dart
│   ├── screens/       onboarding, train, exercise, workout, results, share card,
│   │                  programs, progress, you, community/crew
│   ├── ui/            design system (luxe.dart) and permission prompts
│   ├── widgets/       skeleton overlay, rep ring, cue banner, readiness, share card
│   └── rust/          generated bindings (do not edit)
├── assets/fonts/      Instrument Serif, Inter (OFL)
├── rust/              Rust crate `rep_core` (engine + Flutter API)
├── rust_builder/      cargokit: builds Rust during Gradle/Xcode builds
├── test/              Dart tests (use the real Rust engine)
├── tool/              translation tools, brand/ (logo and icons), store/ (Play
│                      listing text and graphics), make_upload_key.sh
├── store/             Play publishing guide, privacy policy, 512 px icon
├── fastlane/          Play listing in five languages
└── integration_test/  on-device smoke test
```

## Getting started

Prerequisites: Flutter 3.50+ (Dart 3.14), Rust via [rustup](https://rustup.rs),
the Android SDK + NDK, and Xcode 16+ for iOS. Rust is compiled automatically by
the Flutter build.

```bash
cd rep_coach
flutter pub get
flutter run
```

Use a **real device** for camera tracking and Nearby sync; emulators can still
run **Watch a demo**.

### iOS notes
HealthKit is enabled through `ios/Runner/Runner.entitlements`; your Apple team
needs the HealthKit capability. Camera and Bluetooth permission prompts come
from a small channel in `ios/Runner/AppDelegate.swift`.

### Tests

```bash
cd rust && cargo test --release                              # engine: 72 tests
cd rust && cargo build --release && cd .. && flutter test   # app: 82 tests
cd android && ./gradlew :app:testDebugUnitTest               # crash report parser
flutter test integration_test                                # on a phone/emulator
REPUP_SHOTS=/tmp/shots flutter test test/screenshots_test.dart   # design screenshots
REPUP_SHOTS=/tmp/shots REPUP_SHOTS_LANG=hi \
  REPUP_SHOTS_FALLBACK_FONT=/path/NotoSansDevanagari-Regular.ttf \
  flutter test test/screenshots_test.dart                    # in Hindi
```

### Translations

App text is written in English and wrapped: `t('Save')`, `tf('Level {0}', [n])`,
`tp(n, '{0} day', '{0} days')` or `const T('Save')` for a `Text`. English is the
key; Hindi, Spanish, French and German live in `lib/src/l10n/strings.tsv`
(one row per string, tab-separated). After adding or changing text:

```bash
dart run tool/gen_strings.dart --missing   # strings that still need translating
dart run tool/gen_strings.dart             # rebuild lib/src/l10n/strings.g.dart
dart run tool/untranslated.dart            # visible text that isn't wrapped yet
```

`test/i18n_test.dart` fails if any wrapped string lacks a translation or
changes its `{0}` placeholders. Engine text (guides, cues, readiness) is in
`rust/src/engine/strings.tsv` with its own test.

### Changing the Rust API

```bash
cargo install flutter_rust_bridge_codegen --version 2.13.0
flutter_rust_bridge_codegen generate
```

## Tips for good tracking

- Keep your **whole body** in the frame.
- Use the camera placement shown for each movement.
- Even lighting and fitted clothing help the pose detector.
- About 2–3 m from the camera works well.

## Limitations

- Angles are measured in the 2D image plane, so camera placement matters.
- Tracks a single person.
- Nearby sync works while RepUp is open on both phones (not in the background).
- Readiness and calories are estimates, not medical advice.
- Reminders are planned a week ahead and refreshed each time you open RepUp or
  finish a workout. Android may deliver them a few minutes late to save battery.
- Hydration and food suggestions are general guidance, not medical or dietary
  advice.
