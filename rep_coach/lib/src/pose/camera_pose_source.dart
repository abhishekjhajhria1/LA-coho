import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:material_ui/material_ui.dart';

import 'pose_source.dart';
import '../l10n/i18n.dart';

/// Live camera frames analysed on-device by Google ML Kit pose detection
/// (BlazePose, 33 landmarks). Nothing leaves the phone.
class CameraPoseSource implements PoseSource {
  CameraPoseSource({this.preferFrontCamera = true});

  final bool preferFrontCamera;

  final _frames = StreamController<PoseFrame>.broadcast();
  final _clock = Stopwatch();
  final _detector = PoseDetector(
    options: PoseDetectorOptions(
      mode: PoseDetectionMode.stream,
      model: PoseDetectionModel.base,
    ),
  );

  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  CameraController? _controller;
  bool _busy = false;
  bool _disposed = false;
  String? _error;

  /// Rebuilt whenever the controller changes (start, switch, resume).
  final controllerListenable = ValueNotifier<CameraController?>(null);

  @override
  Stream<PoseFrame> get frames => _frames.stream;

  @override
  String? get error => _error;

  @override
  bool get canSwitchCamera => _cameras.length > 1;

  @override
  Future<void> start() async {
    try {
      _cameras = await availableCameras();
    } on CameraException catch (e) {
      _error = _describe(e);
      return;
    }
    if (_cameras.isEmpty) {
      _error = t('No camera found on this device.');
      return;
    }
    final wanted = preferFrontCamera
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    final i = _cameras.indexWhere((c) => c.lensDirection == wanted);
    _cameraIndex = i >= 0 ? i : 0;
    _clock.start();
    await _openCamera();
  }

  Future<void> _openCamera() async {
    final controller = CameraController(
      _cameras[_cameraIndex],
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );
    try {
      await controller.initialize();
      if (_disposed) {
        await controller.dispose();
        return;
      }
      await controller.startImageStream(_onImage);
      _controller = controller;
      controllerListenable.value = controller;
      _error = null;
    } on CameraException catch (e) {
      _error = _describe(e);
      await controller.dispose();
    }
  }

  Future<void> _closeCamera() async {
    final c = _controller;
    _controller = null;
    controllerListenable.value = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c.dispose();
  }

  String _describe(CameraException e) => switch (e.code) {
    'CameraAccessDenied' ||
    'CameraAccessDeniedWithoutPrompt' ||
    'CameraAccessRestricted' => t(
      'Camera access is needed to count your reps. '
      'Please allow it in your phone settings.',
    ),
    _ => tf('Could not start the camera ({0}).', [e.description ?? e.code]),
  };

  Future<void> _onImage(CameraImage image) async {
    if (_busy || _disposed) return;
    final controller = _controller;
    if (controller == null) return;
    final camera = _cameras[_cameraIndex];
    final rotation = _rotationFor(camera, controller);
    if (rotation == null) return;
    final input = _toInputImage(image, rotation);
    if (input == null) return;

    _busy = true;
    try {
      final poses = await _detector.processImage(input);
      if (_disposed) return;
      final imageSize = Size(image.width.toDouble(), image.height.toDouble());
      final lens = camera.lensDirection;
      final sideways =
          rotation == InputImageRotation.rotation90deg ||
          rotation == InputImageRotation.rotation270deg;
      final upright = sideways && !Platform.isIOS
          ? imageSize.flipped
          : imageSize;
      _frames.add(
        PoseFrame(
          landmarks: poses.isEmpty ? null : _flatten(poses.first),
          timestampMs: _clock.elapsedMilliseconds,
          mapper: (x, y, canvas) => Offset(
            _translateX(x, canvas, imageSize, rotation, lens),
            _translateY(y, canvas, imageSize, rotation),
          ),
          imageSize: upright,
        ),
      );
    } catch (_) {
      // A single failed frame is not fatal; keep streaming.
    } finally {
      _busy = false;
    }
  }

  static Float32List _flatten(Pose pose) {
    final out = Float32List(PoseLandmarkType.values.length * 4);
    pose.landmarks.forEach((type, l) {
      final o = type.index * 4;
      out[o] = l.x;
      out[o + 1] = l.y;
      out[o + 2] = l.z;
      out[o + 3] = l.likelihood;
    });
    return out;
  }

  static const _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  InputImageRotation? _rotationFor(
    CameraDescription camera,
    CameraController controller,
  ) {
    final sensor = camera.sensorOrientation;
    if (Platform.isIOS) return InputImageRotationValue.fromRawValue(sensor);
    var compensation = _orientations[controller.value.deviceOrientation];
    if (compensation == null) return null;
    compensation = camera.lensDirection == CameraLensDirection.front
        ? (sensor + compensation) % 360
        : (sensor - compensation + 360) % 360;
    return InputImageRotationValue.fromRawValue(compensation);
  }

  InputImage? _toInputImage(CameraImage image, InputImageRotation rotation) {
    final format = InputImageFormatValue.fromRawValue(image.format.raw as int);
    final expected = Platform.isAndroid
        ? InputImageFormat.nv21
        : InputImageFormat.bgra8888;
    if (format != expected || image.planes.length != 1) return null;
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format!,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  // Coordinate translation as in the official ML Kit Flutter examples.
  static double _translateX(
    double x,
    Size canvas,
    Size image,
    InputImageRotation rotation,
    CameraLensDirection lens,
  ) {
    switch (rotation) {
      case InputImageRotation.rotation90deg:
        return x * canvas.width / (Platform.isIOS ? image.width : image.height);
      case InputImageRotation.rotation270deg:
        return canvas.width -
            x * canvas.width / (Platform.isIOS ? image.width : image.height);
      case InputImageRotation.rotation0deg:
      case InputImageRotation.rotation180deg:
        return lens == CameraLensDirection.back
            ? x * canvas.width / image.width
            : canvas.width - x * canvas.width / image.width;
    }
  }

  static double _translateY(
    double y,
    Size canvas,
    Size image,
    InputImageRotation rotation,
  ) {
    switch (rotation) {
      case InputImageRotation.rotation90deg:
      case InputImageRotation.rotation270deg:
        return y *
            canvas.height /
            (Platform.isIOS ? image.height : image.width);
      case InputImageRotation.rotation0deg:
      case InputImageRotation.rotation180deg:
        return y * canvas.height / image.height;
    }
  }

  @override
  Future<void> pause() => _closeCamera();

  @override
  Future<void> resume() async {
    if (_disposed || _controller != null || _cameras.isEmpty) return;
    await _openCamera();
  }

  @override
  Future<void> switchCamera() async {
    if (!canSwitchCamera) return;
    await _closeCamera();
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _openCamera();
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _closeCamera();
    await _detector.close();
    await _frames.close();
    controllerListenable.dispose();
  }

  @override
  Widget buildPreview(BuildContext context, Widget overlay) {
    return ValueListenableBuilder<CameraController?>(
      valueListenable: controllerListenable,
      builder: (context, controller, _) {
        if (controller == null || !controller.value.isInitialized) {
          return const ColoredBox(color: Colors.black);
        }
        final preview = controller.value.previewSize ?? const Size(640, 480);
        final portrait =
            MediaQuery.orientationOf(context) == Orientation.portrait;
        // previewSize is reported in landscape; swap for portrait layouts.
        final box = portrait
            ? Size(preview.shortestSide, preview.longestSide)
            : Size(preview.longestSide, preview.shortestSide);
        return ClipRect(
          child: SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: box.width,
                height: box.height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [CameraPreview(controller), overlay],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
