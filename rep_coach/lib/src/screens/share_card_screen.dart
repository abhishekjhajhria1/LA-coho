import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../ui/luxe.dart';
import '../widgets/share_card.dart';
import '../workout/workout_controller.dart';
import '../l10n/i18n.dart';

/// Pick a style and share a poster of the workout to Instagram stories,
/// WhatsApp, X, etc.
class ShareCardScreen extends StatefulWidget {
  const ShareCardScreen({super.key, required this.result, this.rewards});

  final WorkoutResult result;
  final WorkoutRewards? rewards;

  @override
  State<ShareCardScreen> createState() => _ShareCardScreenState();
}

class _ShareCardScreenState extends State<ShareCardScreen> {
  final _boundary = GlobalKey();
  ShareCardStyle _style = ShareCardStyle.noir;
  ShareCardShape _shape = ShareCardShape.story;
  bool _busy = false;

  Future<File> _render() async {
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/repup-${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    return file;
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final file = await _render();
      final r = widget.result;
      final what = r.info.isTimed
          ? tf('{0} s of {1}', [(r.holdMs / 1000).round(), r.info.name])
          : tf('{0} reps of {1}', [r.reps, r.info.name]);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: tf('{0} with RepUp.', [what]),
        ),
      );
    } catch (e) {
      if (mounted) showLuxeToast(context, tf('Could not share: {0}', [e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final username = Services.of(context).user.profile.name.trim();
    final card = ShareCard(
      result: widget.result,
      rewards: widget.rewards,
      style: _style,
      shape: _shape,
      username: username,
    );
    return Scaffold(
      appBar: AppBar(title: const T('SHARE')),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(Luxe.gutter),
                child: FittedBox(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: Luxe.line),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: RepaintBoundary(key: _boundary, child: card),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Luxe.gutter, 0, Luxe.gutter, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final (shape, name) in [
                      (ShareCardShape.story, t('Story')),
                      (ShareCardShape.square, t('Post')),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: LuxeChoice(
                          label: name,
                          selected: _shape == shape,
                          onTap: () => setState(() => _shape = shape),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final s in ShareCardStyle.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: LuxeChoice(
                          label: switch (s) {
                            ShareCardStyle.noir => t('Noir'),
                            ShareCardStyle.ivory => t('Ivory'),
                            ShareCardStyle.mono => t('Mono'),
                          },
                          selected: _style == s,
                          onTap: () => setState(() => _style = s),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _share,
                  child: Text(_busy ? t('Preparing…') : t('Share')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
