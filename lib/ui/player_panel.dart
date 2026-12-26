import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
              _EditableTagLine(
                key: const ValueKey('track-title-field'),
                trackId: track?.id,
                displayText: track?.title ?? '',
                editValue: track?.title ?? '',
                hintText: 'Title',
                tooltip: 'Click to edit title',
                style: text.titleMedium?.copyWith(
                  color: AppColors.glow,
                  fontWeight: FontWeight.w600,
                ),
                onSave: track == null
                    ? null
                    : (value) => player.updateTrackTags(
                        track,
                        title: value,
                        artist: track.artist,
                      ),
              ),
              const SizedBox(height: 2),
              _EditableTagLine(
                key: const ValueKey('track-artist-field'),
                trackId: track?.id,
                displayText: track == null
                    ? ''
                    : (track.artist.isEmpty ? 'Unknown artist' : track.artist),
                editValue: track?.artist ?? '',
                hintText: 'Artist',
                tooltip: 'Click to edit artist',
                style: text.bodySmall?.copyWith(color: AppColors.accent),
                onSave: track == null
                    ? null
                    : (value) => player.updateTrackTags(
                        track,
                        title: track.title,
                        artist: value,
                      ),
              ),
              const SizedBox(height: 12),
              _SeekBar(player: player),
              const SizedBox(height: 6),
              Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: _VolumeControl(player: player),
                  ),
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

/// Volume icon at the bottom left that pops up a vertical slider above it.
class _VolumeControl extends StatefulWidget {
  const _VolumeControl({required this.player});

  final PlayerController player;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl> {
  final _overlay = OverlayPortalController();
  final _link = LayerLink();

  IconData _volumeIcon(double volume) {
    if (volume <= 0.001) return Icons.volume_off_rounded;
    if (volume < 0.5) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  void _toggle() {
    setState(() {
      if (_overlay.isShowing) {
        _overlay.hide();
      } else {
        _overlay.show();
      }
    });
  }

  void _close() {
    if (!_overlay.isShowing) return;
    setState(() => _overlay.hide());
  }

  @override
  Widget build(BuildContext context) {
    final volume = widget.player.volume;
    final percent = (volume * 100).round();
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (context) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _close,
            ),
          ),
          CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            offset: const Offset(0, -6),
            child: ListenableBuilder(
              listenable: widget.player,
              builder: (context, _) {
                final v = widget.player.volume;
                return Material(
                  color: Colors.transparent,
                  child: Container(
                    key: const ValueKey('volume-popup'),
                    width: 34,
                    height: 124,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xEC16073A),
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: AppColors.accent.withValues(alpha: 0.35),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: RotatedBox(
                      quarterTurns: 3,
                      child: Slider(
                        key: const ValueKey('volume-slider'),
                        value: v,
                        onChanged: widget.player.setVolume,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: _SmallToggle(
          icon: _volumeIcon(volume),
          tooltip: 'Volume: $percent%',
          active: _overlay.isShowing,
          onPressed: _toggle,
        ),
      ),
    );
  }
}

/// Single-line track metadata (title or artist) that switches to an inline
/// text field when tapped and writes changes back to the mp3 file.
class _EditableTagLine extends StatefulWidget {
  const _EditableTagLine({
    super.key,
    required this.trackId,
    required this.displayText,
    required this.editValue,
    required this.hintText,
    required this.tooltip,
    required this.style,
    required this.onSave,
  });

  final String? trackId;
  final String displayText;
  final String editValue;
  final String hintText;
  final String tooltip;
  final TextStyle? style;
  final Future<void> Function(String value)? onSave;

  @override
  State<_EditableTagLine> createState() => _EditableTagLineState();
}

class _EditableTagLineState extends State<_EditableTagLine> {
  late final TextEditingController _controller = TextEditingController();
  late final FocusNode _focusNode = FocusNode(onKeyEvent: _handleKeyEvent);
  bool _editing = false;
  bool _saving = false;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _EditableTagLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trackId != oldWidget.trackId && _editing) {
      _editing = false;
      _cancelled = true;
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _cancel();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onFocusChange() {
    if (!_focusNode.hasFocus && _editing && !_cancelled && !_saving) {
      _commit();
    }
  }

  void _startEditing() {
    if (widget.onSave == null || _editing) return;
    _cancelled = false;
    _controller.text = widget.editValue;
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _focusNode.requestFocus();
    });
  }

  void _cancel() {
    _cancelled = true;
    if (mounted) setState(() => _editing = false);
  }

  Future<void> _commit() async {
    if (!_editing || _saving) return;
    final onSave = widget.onSave;
    final value = _controller.text.trim();
    final unchanged = value == widget.editValue.trim();
    setState(() => _editing = false);
    if (onSave == null || unchanged) return;
    _saving = true;
    try {
      await onSave(value);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Could not save tag: $e')),
        );
      }
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_editing) {
      final text = Text(
        widget.displayText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: widget.style,
      );
      if (widget.onSave == null) return text;
      return Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 600),
        child: MouseRegion(
          cursor: SystemMouseCursors.text,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _startEditing,
            child: text,
          ),
        ),
      );
    }

    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      style: widget.style,
      maxLines: 1,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _commit(),
      decoration: InputDecoration(
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
        hintText: widget.hintText,
        hintStyle: widget.style?.copyWith(
          color: AppColors.accent.withValues(alpha: 0.45),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(
            color: AppColors.accent.withValues(alpha: 0.45),
          ),
        ),
        focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: AppColors.glow),
        ),
      ),
    );
  }
}
