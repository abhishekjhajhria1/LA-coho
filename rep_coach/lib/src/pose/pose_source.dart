import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Maps a landmark from detector image coordinates onto the preview canvas.
typedef PointMapper = Offset Function(double x, double y, Size canvas);

/// One analysed frame.
class PoseFrame {
  const PoseFrame({
    required this.landmarks,
    required this.timestampMs,
    required this.mapper,
    this.imageSize = const Size(720, 1280),
  });

  /// 33 x (x, y, z, likelihood), or `null` when nobody was detected.
  final Float32List? landmarks;

  /// Monotonic milliseconds since the source started.
  final int timestampMs;
  final PointMapper mapper;

  /// Size of the upright (display-oriented) image: passing it to [mapper]
  /// maps landmarks without distortion.
  final Size imageSize;
}

/// Something that produces poses: the camera + ML Kit, or the demo figure.
abstract class PoseSource {
  Stream<PoseFrame> get frames;

  /// Human-readable startup error (e.g. camera permission denied).
  String? get error;

  bool get canSwitchCamera;

  Future<void> start();
  Future<void> pause();
  Future<void> resume();
  Future<void> switchCamera();
  Future<void> dispose();

  /// Builds the background (camera preview) with [overlay] stacked on top so
  /// that both share exactly the same coordinate box.
  Widget buildPreview(BuildContext context, Widget overlay);
}
