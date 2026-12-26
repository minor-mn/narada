import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../library_store.dart';
import '../models.dart';
import '../player_controller.dart';
import '../theme.dart';
import '../track_importer.dart';
import 'player_panel.dart';

/// Tracks being dragged within a list.
class TrackDrag {
  const TrackDrag(this.playlistId, this.ids);
  final String playlistId;
  final Set<String> ids;
}

/// Screen for creating, editing and deleting playlists.
///
/// - Add tracks: pick files / a folder with the buttons, or drop from Finder
/// - Reorder: drag rows
/// - Remove: select and press Delete, or drag to the trash at the bottom
/// - Add to another playlist: drag onto a playlist on the left
class PlaylistEditor extends StatefulWidget {
  const PlaylistEditor({
    super.key,
    required this.player,
    required this.desktop,
    this.onBack,
  });

  final PlayerController player;

  /// On desktop, rows are selected with click + modifier keys and the header moves the window.
  final bool desktop;
  final VoidCallback? onBack;

  @override
  State<PlaylistEditor> createState() => _PlaylistEditorState();
}

class _PlaylistEditorState extends State<PlaylistEditor> {
  final FocusNode _focus = FocusNode(debugLabel: 'playlist-editor');
  String? _playlistId;
  Set<String> _selected = {};
  String? _anchorId;
  bool _draggingTracks = false;
  bool _fileHover = false;
  bool _importing = false;
  String? _lastTapId;
  DateTime _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);

  PlayerController get player => widget.player;
  LibraryStore get store => widget.player.store;

  Playlist? get _playlist =>
      store.playlist(_playlistId) ??
      player.playlist ??
      (store.playlists.isEmpty ? null : store.playlists.first);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  // ---- Playlists ----

  void _selectPlaylist(String id) {
    setState(() {
      _playlistId = id;
      _selected = {};
      _anchorId = null;
    });
  }

  Future<void> _createPlaylist() async {
    final name = await _promptName(
      title: 'New playlist',
      initial: 'Playlist ${store.playlists.length + 1}',
    );
    if (name == null) return;
    _selectPlaylist(store.createPlaylist(name).id);
  }

  Future<void> _renamePlaylist(Playlist pl) async {
    if (LibraryStore.isHistory(pl)) return;
    final name = await _promptName(title: 'Rename', initial: pl.name);
    if (name != null) store.renamePlaylist(pl.id, name);
  }

  Future<void> _deletePlaylist(Playlist pl) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete playlist'),
        content: Text(
          'Delete "${pl.name}"?\nThe track files themselves are not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    store.deletePlaylist(pl.id);
    if (_playlistId == pl.id) setState(() => _playlistId = null);
  }

  Future<String?> _promptName({
    required String title,
    required String initial,
  }) async {
    final controller = TextEditingController(text: initial)
      ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    final trimmed = name?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  // ---- Tracks ----

  Future<void> _addTracks(Future<List<Track>> Function() load) async {
    setState(() => _importing = true);
    try {
      final tracks = await load();
      if (tracks.isEmpty) return;
      final pl = _playlist ?? store.createPlaylist('Playlist 1');
      store.addTracks(pl.id, tracks);
      if (mounted) setState(() => _playlistId = pl.id);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _removeTracks(String playlistId, Set<String> ids) {
    store.removeTracks(playlistId, ids);
    setState(() {
      _selected = _selected.difference(ids);
      _draggingTracks = false;
    });
  }

  void _removeSelected() {
    final pl = _playlist;
    if (pl != null && _selected.isNotEmpty) {
      _removeTracks(pl.id, {..._selected});
    }
  }

  void _selectAll() {
    final pl = _playlist;
    if (pl == null) return;
    setState(() => _selected = {for (final t in pl.tracks) t.id});
  }

  void _tapTrack(Playlist pl, Track track) {
    _focus.requestFocus();
    final now = DateTime.now();
    final isDouble =
        _lastTapId == track.id &&
        now.difference(_lastTapAt) < const Duration(milliseconds: 350);
    _lastTapId = track.id;
    _lastTapAt = now;
    if (isDouble) {
      player.playTrack(pl.id, track.id);
      return;
    }
    final keys = HardwareKeyboard.instance;
    setState(() {
      if (!widget.desktop || keys.isMetaPressed || keys.isControlPressed) {
        if (!_selected.remove(track.id)) _selected.add(track.id);
        _anchorId = track.id;
      } else if (keys.isShiftPressed && _anchorId != null) {
        final a = pl.tracks.indexWhere((t) => t.id == _anchorId);
        final b = pl.tracks.indexOf(track);
        if (a < 0) {
          _selected = {track.id};
        } else {
          final from = a < b ? a : b;
          final to = a < b ? b : a;
          _selected = {for (var i = from; i <= to; i++) pl.tracks[i].id};
        }
      } else {
        _selected = {track.id};
        _anchorId = track.id;
      }
    });
  }

  // ---- UI ----

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([store, player]),
      builder: (context, _) {
        final pl = _playlist;
        return DropTarget(
          onDragEntered: (_) => setState(() => _fileHover = true),
          onDragExited: (_) => setState(() => _fileHover = false),
          onDragDone: (detail) {
            setState(() => _fileHover = false);
            final paths = [for (final f in detail.files) f.path];
            _addTracks(() => importPaths(paths));
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.delete): _removeSelected,
              const SingleActivator(LogicalKeyboardKey.backspace):
                  _removeSelected,
              const SingleActivator(LogicalKeyboardKey.keyA, meta: true):
                  _selectAll,
              const SingleActivator(LogicalKeyboardKey.keyA, control: true):
                  _selectAll,
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  setState(() => _selected = {}),
            },
            child: Focus(
              focusNode: _focus,
              autofocus: true,
              child: Stack(
                children: [
                  Column(
                    children: [
                      _header(context),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) => c.maxWidth >= 640
                              ? Row(
                                  children: [
                                    SizedBox(width: 230, child: _sidebar(pl)),
                                    const VerticalDivider(width: 1),
                                    Expanded(child: _tracksPane(pl)),
                                  ],
                                )
                              : Column(
                                  children: [
                                    _playlistBar(pl),
                                    const Divider(height: 1),
                                    Expanded(child: _tracksPane(pl)),
                                  ],
                                ),
                        ),
                      ),
                      if (widget.desktop) _MiniPlayer(player: player),
                    ],
                  ),
                  if (_fileHover) const _DropOverlay(),
                  if (_importing)
                    const Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final title = Text(
      'Edit Playlists',
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(color: AppColors.accent),
    );
    if (widget.desktop) {
      // Leaves room for the traffic lights at the top left; drag here to move the window.
      return DragToMoveArea(
        child: SizedBox(
          height: 38,
          width: double.infinity,
          child: Center(child: title),
        ),
      );
    }
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: widget.onBack,
          ),
          title,
        ],
      ),
    );
  }

  /// Wide layout: the list of playlists.
  Widget _sidebar(Playlist? current) {
    return Container(
      color: Colors.black.withValues(alpha: 0.25),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'PLAYLISTS',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.accent,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'New playlist',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_rounded),
                  onPressed: _createPlaylist,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              children: [
                for (final pl in store.playlists)
                  _playlistTile(pl, selected: pl.id == current?.id),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _playlistTile(Playlist pl, {required bool selected}) {
    final playing = player.playlistId == pl.id && player.isPlaying;
    return DragTarget<TrackDrag>(
      onWillAcceptWithDetails: (d) => d.data.playlistId != pl.id,
      onAcceptWithDetails: (d) {
        store.copyTracks(d.data.playlistId, d.data.ids, pl.id);
        setState(() => _draggingTracks = false);
      },
      builder: (context, candidates, _) {
        final hover = candidates.isNotEmpty;
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: hover
                ? AppColors.primary.withValues(alpha: 0.55)
                : selected
                ? AppColors.primary.withValues(alpha: 0.3)
                : null,
            border: Border.all(
              color: hover ? AppColors.glow : Colors.transparent,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _selectPlaylist(pl.id),
            onDoubleTap: () => _renamePlaylist(pl),
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(
                children: [
                  Icon(
                    playing
                        ? Icons.graphic_eq_rounded
                        : LibraryStore.isHistory(pl)
                        ? Icons.history_rounded
                        : Icons.queue_music_rounded,
                    size: 18,
                    color: playing ? AppColors.glow : AppColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          _trackCount(pl.tracks.length),
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.accent.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (LibraryStore.isHistory(pl))
                    const SizedBox(width: 8, height: 40)
                  else
                    _PlaylistMenu(
                      onRename: () => _renamePlaylist(pl),
                      onDelete: () => _deletePlaylist(pl),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Narrow layout: switching, creating, renaming and deleting playlists in one row.
  Widget _playlistBar(Playlist? current) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: current == null
                ? const Text('No playlists')
                : DropdownButton<String>(
                    value: current.id,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: const Color(0xFF1B0A45),
                    items: [
                      for (final pl in store.playlists)
                        DropdownMenuItem(
                          value: pl.id,
                          child: Text(
                            '${pl.name} (${_trackCount(pl.tracks.length)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) {
                      if (id != null) _selectPlaylist(id);
                    },
                  ),
          ),
          IconButton(
            tooltip: 'New playlist',
            icon: const Icon(Icons.add_rounded),
            onPressed: _createPlaylist,
          ),
          if (current != null && !LibraryStore.isHistory(current))
            _PlaylistMenu(
              onRename: () => _renamePlaylist(current),
              onDelete: () => _deletePlaylist(current),
            ),
        ],
      ),
    );
  }

  Widget _tracksPane(Playlist? pl) {
    if (pl == null) {
      return _EmptyState(
        icon: Icons.library_music_rounded,
        message: 'No playlists',
        hint: 'Drop mp3 files or folders here,\nor create a playlist.',
        action: FilledButton.icon(
          onPressed: _createPlaylist,
          icon: const Icon(Icons.add_rounded),
          label: const Text('New playlist'),
        ),
      );
    }
    final selectedHere = {
      for (final t in pl.tracks)
        if (_selected.contains(t.id)) t.id,
    };
    return Column(
      children: [
        _toolbar(pl, selectedHere),
        const Divider(height: 1),
        Expanded(
          child: pl.tracks.isEmpty
              ? _EmptyState(
                  icon: Icons.music_note_rounded,
                  message: 'No tracks yet',
                  hint: widget.desktop
                      ? 'Drop mp3 files or folders here.'
                      : 'Use "Add files" to choose mp3 files.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: pl.tracks.length + 1,
                  itemBuilder: (context, i) => i == pl.tracks.length
                      ? _appendTarget(pl)
                      : _trackRow(pl, pl.tracks[i], i, selectedHere),
                ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 120),
          child: _draggingTracks
              ? _trashZone()
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _toolbar(Playlist pl, Set<String> selectedHere) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              pl.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (selectedHere.isNotEmpty) ...[
            Text(
              '${selectedHere.length} selected',
              style: const TextStyle(fontSize: 12, color: AppColors.accent),
            ),
            IconButton(
              tooltip: 'Remove selected tracks from the playlist',
              icon: const Icon(Icons.delete_outline_rounded),
              color: AppColors.danger,
              onPressed: _removeSelected,
            ),
          ],
          IconButton(
            tooltip: 'Add files',
            icon: const Icon(Icons.note_add_outlined),
            onPressed: _importing ? null : () => _addTracks(pickTracks),
          ),
          if (widget.desktop)
            IconButton(
              tooltip: 'Add folder',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: _importing ? null : () => _addTracks(pickFolderTracks),
            ),
          IconButton(
            tooltip: 'Play this playlist',
            icon: const Icon(Icons.play_circle_outline_rounded),
            onPressed: pl.tracks.isEmpty
                ? null
                : () => player.playTrack(pl.id, pl.tracks.first.id),
          ),
        ],
      ),
    );
  }

  Widget _trackRow(
    Playlist pl,
    Track track,
    int index,
    Set<String> selectedHere,
  ) {
    final selected = selectedHere.contains(track.id);
    final current = player.playlistId == pl.id && player.trackId == track.id;
    final dragIds = selected ? selectedHere : {track.id};
    final dim = AppColors.accent.withValues(alpha: 0.75);

    final row = DragTarget<TrackDrag>(
      onWillAcceptWithDetails: (d) =>
          d.data.playlistId == pl.id && !d.data.ids.contains(track.id),
      onAcceptWithDetails: (d) {
        store.moveTracks(pl.id, d.data.ids, beforeId: track.id);
        setState(() => _draggingTracks = false);
      },
      builder: (context, candidates, _) => Container(
        height: 40,
        // Line marking the insert position (top edge of the row).
        foregroundDecoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              width: 2,
              color: candidates.isNotEmpty
                  ? AppColors.glow
                  : Colors.transparent,
            ),
          ),
        ),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary.withValues(alpha: 0.35) : null,
          borderRadius: BorderRadius.circular(6),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: current
                  ? Icon(
                      player.isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.pause_rounded,
                      size: 16,
                      color: AppColors.glow,
                    )
                  : Text(
                      '${index + 1}',
                      style: TextStyle(fontSize: 12, color: dim),
                    ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: current ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: dim),
              ),
            ),
            SizedBox(
              width: 48,
              child: Text(
                formatDuration(track.duration),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 12, color: dim),
              ),
            ),
          ],
        ),
      ),
    );

    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _tapTrack(pl, track),
      child: row,
    );

    final data = TrackDrag(pl.id, dragIds);
    final feedback = _DragFeedback(count: dragIds.length, title: track.title);
    void started() => setState(() {
      _draggingTracks = true;
      if (!selected) {
        _selected = {track.id};
        _anchorId = track.id;
      }
    });
    void ended(DraggableDetails _) {
      if (mounted) setState(() => _draggingTracks = false);
    }

    return widget.desktop
        ? Draggable<TrackDrag>(
            key: ValueKey(track.id),
            data: data,
            feedback: feedback,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            onDragStarted: started,
            onDragEnd: ended,
            child: tappable,
          )
        : LongPressDraggable<TrackDrag>(
            key: ValueKey(track.id),
            data: data,
            feedback: feedback,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            onDragStarted: started,
            onDragEnd: ended,
            child: tappable,
          );
  }

  /// Blank space at the end of the list. Dropping here moves tracks to the end.
  Widget _appendTarget(Playlist pl) {
    return DragTarget<TrackDrag>(
      onWillAcceptWithDetails: (d) => d.data.playlistId == pl.id,
      onAcceptWithDetails: (d) {
        store.moveTracks(pl.id, d.data.ids);
        setState(() => _draggingTracks = false);
      },
      builder: (context, candidates, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _selected = {}),
        child: Container(
          height: 56,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                width: 2,
                color: candidates.isNotEmpty
                    ? AppColors.glow
                    : Colors.transparent,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _trashZone() {
    return DragTarget<TrackDrag>(
      onAcceptWithDetails: (d) => _removeTracks(d.data.playlistId, d.data.ids),
      builder: (context, candidates, _) {
        final hover = candidates.isNotEmpty;
        return Container(
          height: 56,
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          decoration: BoxDecoration(
            color: AppColors.danger.withValues(alpha: hover ? 0.4 : 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.danger.withValues(alpha: hover ? 1 : 0.5),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                hover ? Icons.delete_rounded : Icons.delete_outline_rounded,
                color: AppColors.danger,
              ),
              const SizedBox(width: 8),
              const Text('Drop here to remove from the playlist'),
            ],
          ),
        );
      },
    );
  }
}

class _PlaylistMenu extends StatelessWidget {
  const _PlaylistMenu({required this.onRename, required this.onDelete});

  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Rename or delete',
      icon: const Icon(Icons.more_horiz_rounded, size: 18),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(value: onRename, height: 36, child: const Text('Rename')),
        PopupMenuItem(
          value: onDelete,
          height: 36,
          child: const Text(
            'Delete',
            style: TextStyle(color: AppColors.danger),
          ),
        ),
      ],
    );
  }
}

class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.count, required this.title});

  final int count;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 260),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.music_note_rounded, size: 16, color: Colors.white),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                count > 1 ? _trackCount(count) : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          margin: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.glow, width: 2),
          ),
          child: const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_rounded, size: 44),
                SizedBox(height: 8),
                Text(
                  'Drop to add to the playlist',
                  style: TextStyle(fontSize: 16),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.message,
    required this.hint,
    this.action,
  });

  final IconData icon;
  final String message;
  final String hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: AppColors.accent.withValues(alpha: 0.6)),
          const SizedBox(height: 10),
          Text(message, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.accent.withValues(alpha: 0.8)),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// Compact player at the bottom of the editor window.
class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final track = player.track;
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(
        children: [
          TransportButtons(player: player, compact: true),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              track == null
                  ? ''
                  : track.artist.isEmpty
                  ? track.title
                  : '${track.title} — ${track.artist}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

String _trackCount(int n) => n == 1 ? '1 track' : '$n tracks';
