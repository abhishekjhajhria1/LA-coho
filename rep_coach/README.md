# RepUp

An Android and iOS app that **counts your exercise reps through the camera**,
**coaches your form out loud**, reads your **wearables**, and lets you **share
and compete** with friends. Built with **Flutter** for the UI and **Rust** for
the analysis engine (connected with
[flutter_rust_bridge](https://cjycode.com/flutter_rust_bridge/)), plus a
self-hostable **Rust community server**.

Prop your phone up, step back, and start moving. The app tracks 33 body
landmarks, counts every full rep, ignores half reps, and tells you when to go
deeper, keep your chest up, stop your hips sagging, slow down on the way down,
and more.

## Features

### Counting
- **16 exercises**: 13 rep-based plus 2 timed holds. Bicep curls, high knees and
  mountain climbers are counted **per side**.
- **Workout modes**: sets × reps with a rest timer, **AMRAP** (as many reps as
  possible in a time cap), and **Tabata** intervals (e.g. 8 × 20 s on / 10 s off).
- **Programs**: guided multi-exercise circuits (Full Body Blast, Leg Day, Upper
  Body Burn, Core Crusher, HIIT Inferno) with rest screens between moves.
- **Per-rep analytics**: form score (0–100), range of motion, and tempo split
  into the lowering and lifting halves, plus left/right balance.
- A 3-2-1 countdown, spoken rep counts, and timed-phase callouts.
- **Today's pick**: a one-tap workout on the Train tab chosen from your
  readiness (HIIT when you're fresh, a lighter core session when you need
  recovery).

### Coaching
- **Real-time form cues**, spoken and on screen, with the faulty joints
  highlighted on the skeleton overlay.
- "Control the way down" when you drop through the lowering phase too fast.
- Setup help: step into view, move back, turn sideways, face the camera.
- **Coach-suggested targets** (progressive overload) based on your last set.
- End-of-workout summary with tips for your most common faults.

### Wearables & health
- **Live heart rate** from any Bluetooth LE heart-rate sensor: Polar, Garmin,
  Wahoo and Coros straps, and watches broadcasting heart rate. The workout
  screen shows BPM and zone; the summary shows average/max and time in each zone.
- **Apple Health / Health Connect**: sleep, resting heart rate, HRV, steps and
  active energy from your Apple Watch, Galaxy Watch, Pixel Watch, Fitbit,
  Garmin, Oura or Whoop.
- **Daily readiness score** (Push / Steady / Recover), from sleep, resting HR
  and HRV against your own baseline, plus your recent training load.
- **Calories**: from heart rate (Keytel formula) when a sensor is connected,
  otherwise from MET values.
- Workouts are **saved back to Health** (optional).

### Progress
- **XP and levels** (Rookie → Legend), weighted by form so clean reps earn more.
- **21 badges** from Bronze to Legendary (Century, Iron Core, Bar Boss,
  Week Warrior, Completionist…), with progress rings for the locked ones.
- **Personal records** (most reps, longest hold, best form), a 7-day chart and
  day streaks.

### Share & compete
- **Share cards**: Instagram-story or square posters with your big number, form
  score, stats, new badges and PRs, and **glowing skeleton art of your best
  rep**. Aurora, Neon or Mono styles, shared via the system share sheet.
- **Crew mode (no server needed)**: friends swap short share codes over
  WhatsApp, SMS, AirDrop or any chat app. No account, works offline:
  - "Share my code" adds you to a friend's crew with your level, streak and reps
  - a crew feed of workouts your friends send you
  - a crew leaderboard (reps over 7 days or all time, streak, level)
  - **crew challenges** ("300 squats in 7 days") and **duels** (best single
    set wins); scores travel back as codes and the winner is worked out on
    the phone
  - codes carry a checksum, so damaged or mistyped ones are ignored
- **Online community** (needs a [community server](server/README.md)):
  - an activity feed with **hype reactions** (🔥 💪 👏 🚀 🏆 😤) and comments
  - follows and people search
  - **leaderboards** per exercise: week, month or all time; most reps, best
    set or best form; global or friends only
  - **weekly community challenges** (500 Squat Week, Plank Marathon…) and
    challenges you create yourself
  - **duels**: challenge a friend to a 1-on-1 where the best single set wins
  - lost your connection? Posts are saved and sent automatically later, and
    the app offers to switch to Crew mode

### Also
- **Demo mode**: a synthetic athlete generated in Rust performs any exercise,
  mistakes included, with a simulated heart rate, so you can try everything
  without a camera.
- **Private by design**: pose detection runs on-device (Google ML Kit), no video
  is recorded or uploaded, and workouts stay on your phone unless you post them.

| Exercise        | Camera | Counts on                         | Coaching |
| --------------- | ------ | --------------------------------- | -------- |
| Squat           | Side   | Knee angle                        | Depth, lockout, chest dropping, knees caving (front), tempo, lowering speed |
| Push-up         | Side   | Elbow angle                       | Depth, lockout, hips sagging / piking, tempo, lowering speed |
| Bicep curl      | Side   | Elbow angle, each arm             | Full curl, full extension, elbows drifting, swinging, lowering speed |
| Shoulder press  | Front  | Elbow angle                       | Full press, back to shoulders, uneven arms, lowering speed |
| Lunge           | Side   | Most bent knee                    | Depth, lockout, torso leaning, lowering speed |
| Jumping jack    | Front  | Arm elevation                     | Hands overhead, feet wide enough |
| Sit-up          | Side   | Hip angle                         | Full sit-up, tempo |
| Lateral raise   | Front  | Arm elevation                     | Shoulder height, too high, uneven arms, swinging |
| Pull-up         | Front  | Elbow angle (hanging)             | Chin over bar, dead hang, swinging/kipping, lowering speed |
| Bench dip       | Side   | Elbow angle (upright)             | Depth, lockout, torso leaning, lowering speed |
| Glute bridge    | Side   | Hip extension                     | Hips high enough |
| High knees      | Side   | Hip flexion, each leg             | Knees to hip height |
| Burpee          | Side   | Stand → plank (legs straight)     | Kick back fully |
| Mountain climber| Side   | Hip flexion, each leg (in plank)  | Knee drive |
| Plank (timed)   | Side   | Body line                         | Hips sagging / piking (timer pauses) |
| Wall sit (timed)| Side   | Knee angle, upright torso         | Thighs parallel, back against the wall (timer pauses) |

## Architecture

```
Camera ─► ML Kit pose (on-device) ─► 33 landmarks ─► Rust engine (sync FFI) ─► reps, cues, scores
BLE strap ─► 0x2A37 packets ─────────────────────────► Rust health (HR, zones, kcal)
Health app ─► sleep / RHR / HRV ─────────────────────► Rust readiness
History ─────────────────────────────────────────────► Rust progress (XP, badges, PRs)
Flutter UI ◄── voice coach, share cards ──► Community server (Rust · axum · SQLite)
```

The Rust crate (`rust/src/engine`):
- **metrics**: joint angles, body line, torso lean, symmetry and camera view
- **filter**: a One Euro filter that removes detector jitter without adding lag
- **counter**: a hysteresis rep state machine
  (`Waiting → Rest → Moving → Peak → Returning`) that also splits each rep into
  its two halves
- **session**: form checks, cue rate-limiting, per-side merging, holds, summary
- **exercises**: thresholds and coaching text for all 16 exercises
- **health**: BLE heart-rate decoding, zones, training load, calories, readiness
- **progress**: XP, levels, badges, personal records, streaks, target suggestions
- **synth**: physically plausible synthetic athletes for tests and demo mode

## Project layout

```
rep_coach/
├── lib/src/
│   ├── pose/          camera + ML Kit source, demo source
│   ├── workout/       plans (sets/AMRAP/Tabata) and WorkoutController
│   ├── services/      voice coach, history, profile, heart rate (BLE),
│   │                  health (HealthKit/Health Connect), progress, social API,
│   │                  crew (serverless share codes, offline post queue)
│   ├── screens/       train, exercise guide, workout, summary, share card,
│   │                  programs, progress, profile, community/*
│   ├── widgets/       skeleton overlay, rep ring, cue banner, readiness, share card
│   └── rust/          generated bindings (do not edit)
├── rust/              Rust crate `rep_core` (engine + Flutter API)
├── server/            Rust community server (see server/README.md)
├── rust_builder/      cargokit: builds Rust during Gradle/Xcode builds
├── test/              Dart tests (use the real Rust engine)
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

Use a **real device** for camera tracking; emulators can still run **Watch a
demo**.

**Supported devices**: phones and tablets from roughly the last four years.
- **Android 12+** (API 31) on 64-bit and 32-bit ARM. Some budget Android Go
  phones still run 32-bit Android. `x86_64` is included for emulators and
  Chromebooks. Targets Android 16 (API 36), and every native library is
  aligned for the 16 KB memory pages newer phones use.
- **iOS 16+** (iPhone 14 / SE 3rd gen and newer, recent iPads).

`flutter build apk --release` produces one APK for all of these. For Google
Play, `flutter build appbundle` lets the store deliver the right slice to each
phone.

### When the app won't start

- A Dart error during start-up shows a "RepUp couldn't start" screen.
- A crash below Flutter (Java/Kotlin, native engine or GPU driver, ANR) is
  recorded by `CrashRecorder` (uncaught-exception handler plus Android's
  `ApplicationExitInfo`, including the native tombstone). The next launch
  shows a plain Android screen with the details, **Copy details** /
  **Share details**, and **Try compatibility mode**, which restarts with the
  Skia renderer instead of Impeller.
- The launcher entry (`LaunchActivity`) runs in a separate `:launcher`
  process, so it works even when the main process dies in a plugin's start-up
  code.
- Release builds skip R8 shrinking (`shrink=false` in `android/gradle.properties`).

### Community server

```bash
cd server && cargo run --release   # or: docker build -t repup-server .
```

Then enter its URL in the Community tab, or build the app with
`--dart-define=REP_COACH_SERVER=https://your-server`.

### iOS notes

HealthKit is enabled through `ios/Runner/Runner.entitlements`. Your Apple
developer team needs the HealthKit capability when you sign the app.

### Tests

```bash
cd rust && cargo test --release          # engine: 68 tests
cd server && cargo test                  # community API: 10 tests
cd rust && cargo build --release && cd .. && flutter test   # app: 38 tests
flutter test integration_test            # on a phone/emulator
```

### Changing the Rust API

```bash
cargo install flutter_rust_bridge_codegen --version 2.13.0
flutter_rust_bridge_codegen generate
```

## Tips for good tracking

- Keep your **whole body** in the frame (head to hips for curls, presses and
  raises; hands and hips for pull-ups).
- Use the camera placement shown for each exercise.
- Good, even lighting and fitted clothing help the pose detector.
- About 2–3 m from the camera works well.

## Limitations

- Angles are measured in the 2D image plane, so camera placement matters. The
  app warns you when you're facing the wrong way.
- Tracks a single person.
- Readiness and calories are estimates, not medical advice. The coach gives
  general technique cues, not a substitute for a qualified trainer.
