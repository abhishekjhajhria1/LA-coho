import 'package:material_ui/material_ui.dart';

import '../rust/api/types.dart';
import '../util/exercise_ui.dart';

/// The coach's latest message, colour coded by severity.
class CueBanner extends StatelessWidget {
  const CueBanner({super.key, required this.cue, this.onDismiss});

  final CoachCue? cue;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -0.3),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      ),
      child: cue == null ? const SizedBox.shrink() : _banner(context, cue!),
    );
  }

  Widget _banner(BuildContext context, CoachCue cue) {
    final color = severityColor(cue.severity);
    return Semantics(
      liveRegion: true,
      child: GestureDetector(
        key: ValueKey('${cue.kind}-${cue.message}'),
        onTap: onDismiss,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color, width: 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(severityIcon(cue.severity), color: color),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  cue.message,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
