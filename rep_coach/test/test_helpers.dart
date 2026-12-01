import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rep_coach/src/pose/pose_source.dart';
import 'package:rep_coach/src/rust/api/session.dart';
import 'package:rep_coach/src/rust/api/types.dart';
import 'package:rep_coach/src/rust/frb_generated.dart';

bool _rustReady = false;

/// Loads the Rust engine compiled for the host machine.
///
/// Build it first with `cargo build --release` inside `rust/`.
Future<void> initRustForTests() async {
  if (_rustReady) return;
  final name = Platform.isMacOS
      ? 'librep_core.dylib'
      : Platform.isWindows
      ? 'rep_core.dll'
      : 'librep_core.so';
  final path = 'rust/target/release/$name';
  if (!File(path).existsSync()) {
    throw StateError(
      'Missing $path. Run `cargo build --release` in rust/ before flutter test.',
    );
  }
  await RustLib.init(externalLibrary: ExternalLibrary.open(path));
  _rustReady = true;
}

/// A pose source driven explicitly by the test (no timers, no camera).
class ScriptedPoseSource implements PoseSource {
  ScriptedPoseSource(this.exercise);

  final ExerciseKind exercise;
  final _frames = StreamController<PoseFrame>.broadcast();
  int t = 0;

  @override
  Stream<PoseFrame> get frames => _frames.stream;

  @override
  String? get error => null;

  @override
  bool get canSwitchCamera => false;

  /// Emits synthetic frames covering [duration] at ~30 fps.
  void play(Duration duration) {
    final end = t + duration.inMilliseconds;
    while (t < end) {
      final f = demoFrame(exercise: exercise, timestampMs: t);
      final w = f.imageWidth;
      final h = f.imageHeight;
      _frames.add(
        PoseFrame(
          landmarks: f.landmarks,
          timestampMs: t,
          mapper: (x, y, c) => Offset(x * c.width / w, y * c.height / h),
          imageSize: Size(w, h),
        ),
      );
      t += 33;
    }
  }

  void emitNobody() {
    _frames.add(
      PoseFrame(
        landmarks: null,
        timestampMs: t,
        mapper: (x, y, c) => Offset.zero,
      ),
    );
    t += 33;
  }

  @override
  Future<void> start() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> switchCamera() async {}
  @override
  Future<void> dispose() async => _frames.close();

  @override
  Widget buildPreview(BuildContext context, Widget overlay) =>
      Stack(fit: StackFit.expand, children: [overlay]);
}
