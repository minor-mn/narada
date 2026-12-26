import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';

import '../player_controller.dart';
import '../theme.dart';
import '../track_importer.dart';

/// Area where dropping mp3 files (or folders) puts them at the top of the history and plays them at once.
class DropToPlay extends StatefulWidget {
  const DropToPlay({
    super.key,
    required this.player,
    required this.child,
    this.onDropped,
  });

  final PlayerController player;
  final Widget child;

  /// Called right after a drop is received (does not wait for playback to start).
  final VoidCallback? onDropped;

  @override
  State<DropToPlay> createState() => _DropToPlayState();
}

class _DropToPlayState extends State<DropToPlay> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragEntered: (_) => setState(() => _hover = true),
      onDragExited: (_) => setState(() => _hover = false),
      onDragDone: (detail) async {
        setState(() => _hover = false);
        widget.onDropped?.call();
        final tracks = await importPaths([
          for (final f in detail.files) f.path,
        ]);
        await widget.player.playOpened(tracks);
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (_hover)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.glow, width: 2),
                  ),
                  child: const Center(
                    child: Icon(Icons.play_circle_outline_rounded, size: 44),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
