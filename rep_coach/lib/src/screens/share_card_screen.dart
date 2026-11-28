import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../rust/api/types.dart';
import '../widgets/share_card.dart';
import '../workout/workout_controller.dart';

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
  ShareCardStyle _style = ShareCardStyle.aurora;
  ShareCardShape _shape = ShareCardShape.story;
  bool _busy = false;

  Future<File> _render() async {
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/rep-coach-${DateTime.now().millisecondsSinceEpoch}.png',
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
          ? '${(r.holdMs / 1000).round()} s ${r.info.name}'
          : '${r.reps} ${r.info.name.toLowerCase()}s';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: 'Just crushed $what with Rep Coach 💪',
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not share: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final username = Services.of(context).social.profile.username;
    final card = ShareCard(
      result: widget.result,
      rewards: widget.rewards,
      style: _style,
      shape: _shape,
      username: username,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Share your workout')),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FittedBox(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: RepaintBoundary(key: _boundary, child: card),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              children: [
                SegmentedButton<ShareCardShape>(
                  segments: const [
                    ButtonSegment(
                      value: ShareCardShape.story,
                      label: Text('Story'),
                      icon: Icon(Icons.crop_portrait),
                    ),
                    ButtonSegment(
                      value: ShareCardShape.square,
                      label: Text('Post'),
                      icon: Icon(Icons.crop_square),
                    ),
                  ],
                  selected: {_shape},
                  onSelectionChanged: (s) => setState(() => _shape = s.first),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final s in ShareCardStyle.values)
                      ChoiceChip(
                        label: Text(switch (s) {
                          ShareCardStyle.aurora => 'Aurora',
                          ShareCardStyle.neon => 'Neon',
                          ShareCardStyle.mono => 'Mono',
                        }),
                        selected: _style == s,
                        onSelected: (_) => setState(() => _style = s),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _busy ? null : _share,
                  icon: const Icon(Icons.ios_share),
                  label: Text(_busy ? 'Preparing…' : 'Share'),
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
