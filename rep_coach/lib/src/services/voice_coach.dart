import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

import '../l10n/i18n.dart';

enum SpeechPriority { low, normal, high }

class _Utterance {
  _Utterance(this.text, this.priority);
  final String text;
  final SpeechPriority priority;
}

/// Speaks rep counts and coaching cues without ever talking over itself.
///
/// Utterances are queued by priority; when the queue backs up, the least
/// important (and stalest) messages are dropped so the coach stays current.
class VoiceCoach {
  VoiceCoach({this.tts});

  /// A coach that never speaks (tests, or when TTS is unavailable).
  VoiceCoach.silent() : tts = null, enabled = false;

  final FlutterTts? tts;
  bool enabled = true;
  bool _ready = false;
  bool _busy = false;
  final List<_Utterance> _queue = [];

  static const _maxQueue = 3;

  Future<void> init() async {
    final tts = this.tts;
    if (tts == null) return;
    try {
      await tts.awaitSpeakCompletion(true);
      try {
        // Speak in the app's language when the phone has that voice.
        await tts.setLanguage(currentLanguage.speechLocale);
      } catch (_) {}
      await tts.setSpeechRate(0.5);
      await tts.setPitch(1.0);
      await tts.setVolume(1.0);
      _ready = true;
    } catch (_) {
      // No TTS engine on this device: stay silent, the UI still shows cues.
      _ready = false;
    }
  }

  void say(String text, {SpeechPriority priority = SpeechPriority.normal}) {
    if (!enabled || !_ready || text.isEmpty) return;
    _queue.add(_Utterance(text, priority));
    // Stable sort: higher priority first, FIFO within a priority.
    final sorted = [..._queue]
      ..sort((a, b) => b.priority.index.compareTo(a.priority.index));
    _queue
      ..clear()
      ..addAll(sorted.take(_maxQueue));
    unawaited(_pump());
  }

  Future<void> _pump() async {
    final tts = this.tts;
    if (_busy || tts == null) return;
    _busy = true;
    while (_queue.isNotEmpty) {
      final next = _queue.removeAt(0);
      try {
        await tts.speak(next.text);
      } catch (_) {
        break;
      }
    }
    _busy = false;
  }

  Future<void> stop() async {
    _queue.clear();
    try {
      await tts?.stop();
    } catch (_) {}
  }
}
