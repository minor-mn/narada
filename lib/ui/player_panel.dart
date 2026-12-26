import 'package:flutter/material.dart';

import '../player_controller.dart';
import '../theme.dart';

/// Control panel opened from the menu bar. On Android it is the main screen.
class PlayerPanel extends StatelessWidget {
  const PlayerPanel({
    super.key,
    required this.player,
    required this.onEditPlaylists,
    required this.onOpenFiles,
    required this.visualizerOpen,
    required this.onToggleVisualizer,
  });

  final PlayerController player;
  final VoidCallback onEditPlaylists;

  /// Picks mp3 files and plays them right away.
  final VoidCallback onOpenFiles;
  final bool visualizerOpen;
  final VoidCallback onToggleVisualizer;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.track;
        final text = Theme.of(context).textTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _PlaylistPicker(player: player)),
                  IconButton(
                    tooltip: 'Open files and play',
                    icon: const Icon(Icons.folder_open_rounded),
                    onPressed: onOpenFiles,
                  ),
                  IconButton(
                    tooltip: 'Edit playlists',
                    icon: const Icon(Icons.queue_music_rounded),
                    onPressed: onEditPlaylists,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                track?.title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(
                  color: AppColors.glow,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                track == null
                    ? ''
                    : (track.artist.isEmpty ? 'Unknown artist' : track.artist),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(color: AppColors.accent),
              ),
              const SizedBox(height: 12),
              _SeekBar(player: player),
              const SizedBox(height: 6),
              Stack(
                alignment: Alignment.center,
                children: [
                  TransportButtons(player: player),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SmallToggle(
                          icon: Icons.graphic_eq_rounded,
                          tooltip: visualizerOpen
                              ? 'Hide waveform'
                              : 'Show waveform',
                          active: visualizerOpen,
                          onPressed: onToggleVisualizer,
                        ),
                        _SmallToggle(
                          icon: player.loopState == LoopState.one
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          tooltip: switch (player.loopState) {
                            LoopState.all => 'Loop: all',
                            LoopState.one => 'Loop: one',
                            LoopState.off => 'Loop: off',
                          },
                          active: player.loopState != LoopState.off,
                          onPressed: player.cycleLoop,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Previous / play-pause / next.
class TransportButtons extends StatelessWidget {
  const TransportButtons({
    super.key,
    required this.player,
    this.compact = false,
  });

  final PlayerController player;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final enabled = player.track != null;
    final big = compact ? 36.0 : 52.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Previous',
          iconSize: compact ? 22 : 30,
          icon: const Icon(Icons.skip_previous_rounded),
          onPressed: enabled ? player.previous : null,
        ),
        SizedBox(width: compact ? 4 : 14),
        InkResponse(
          onTap: enabled ? player.togglePlay : null,
          radius: big * 0.7,
          child: Tooltip(
            message: player.isPlaying ? 'Pause' : 'Play',
            child: Container(
              width: big,
              height: big,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: enabled
                      ? const [
                          AppColors.accent,
                          AppColors.primary,
                          AppColors.violet,
                        ]
                      : [Colors.white24, Colors.white12, Colors.white10],
                ),
                boxShadow: [
                  if (enabled)
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.7),
                      blurRadius: 18,
                    ),
                ],
              ),
              child: Icon(
                player.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size: big * 0.62,
                color: Colors.white,
              ),
            ),
          ),
        ),
        SizedBox(width: compact ? 4 : 14),
        IconButton(
          tooltip: 'Next',
          iconSize: compact ? 22 : 30,
          icon: const Icon(Icons.skip_next_rounded),
          onPressed: enabled ? player.next : null,
        ),
      ],
    );
  }
}

class _PlaylistPicker extends StatelessWidget {
  const _PlaylistPicker({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final playlists = player.store.playlists;
    final current = player.playlist;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            current?.name ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: AppColors.accent),
          ),
        ),
        if (playlists.length > 1)
          const Icon(Icons.arrow_drop_down_rounded, color: AppColors.accent),
      ],
    );
    if (playlists.length < 2) {
      return Align(alignment: Alignment.centerLeft, child: label);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: PopupMenuButton<String>(
        tooltip: 'Switch playlist',
        position: PopupMenuPosition.under,
        constraints: const BoxConstraints(maxHeight: 200, minWidth: 180),
        onSelected: player.selectPlaylist,
        itemBuilder: (_) => [
          for (final pl in playlists)
            PopupMenuItem(
              value: pl.id,
              height: 34,
              child: Text(
                pl.name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: pl.id == current?.id ? AppColors.accent : null,
                ),
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: label,
        ),
      ),
    );
  }
}

class _SeekBar extends StatelessWidget {
  const _SeekBar({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: AppColors.accent.withValues(alpha: 0.8),
    );
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (context, snapshot) {
        final total = player.duration;
        final hasTrack = player.track != null && total != null;
        final totalMs = hasTrack ? total.inMilliseconds.toDouble() : 1.0;
        final pos = hasTrack ? (snapshot.data ?? Duration.zero) : Duration.zero;
        final value = pos.inMilliseconds.toDouble().clamp(0.0, totalMs);
        return Row(
          children: [
            SizedBox(width: 36, child: Text(formatDuration(pos), style: small)),
            Expanded(
              child: Slider(
                value: value,
                max: totalMs <= 0 ? 1.0 : totalMs,
                onChanged: hasTrack
                    ? (v) => player.seek(Duration(milliseconds: v.round()))
                    : null,
              ),
            ),
            SizedBox(
              width: 36,
              child: Text(
                formatDuration(player.track == null ? null : total),
                style: small,
                textAlign: TextAlign.right,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Small toggle icon at the bottom right of the panel.
class _SmallToggle extends StatelessWidget {
  const _SmallToggle({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      iconSize: 20,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      style: IconButton.styleFrom(
        backgroundColor: active
            ? AppColors.primary.withValues(alpha: 0.45)
            : null,
      ),
      color: active ? AppColors.glow : AppColors.accent.withValues(alpha: 0.55),
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }
}
