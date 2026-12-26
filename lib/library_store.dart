import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// Holds the playlists and loop settings, and saves them to a JSON file.
class LibraryStore extends ChangeNotifier {
  LibraryStore({this.persist = true});

  /// Play history: a special playlist that cannot be renamed or deleted.
  /// Its tracks can be removed like those of any other playlist.
  static const historyId = 'history';
  static const historyName = 'History';
  static const historyLimit = 100;

  static bool isHistory(Playlist pl) => pl.id == historyId;

  final bool persist;
  final List<Playlist> playlists = [];
  String? activePlaylistId;
  bool loopAll = false;
  bool loopOne = false;

  File? _file;
  Timer? _saveTimer;

  Future<void> load() async {
    if (!persist) return;
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'library.json'));
    if (!await _file!.exists()) return;
    try {
      final j = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
      playlists
        ..clear()
        ..addAll([
          for (final pl in (j['playlists'] as List? ?? const []))
            Playlist.fromJson(Map<String, dynamic>.from(pl as Map)),
        ]);
      activePlaylistId = j['activePlaylistId'] as String?;
      loopAll = j['loopAll'] as bool? ?? false;
      loopOne = j['loopOne'] as bool? ?? false;
      // The history's name is fixed, whatever an older file says.
      playlist(historyId)?.name = historyName;
    } on FormatException catch (e) {
      debugPrint('Could not read library.json: $e');
    }
  }

  Playlist? playlist(String? id) {
    if (id == null) return null;
    for (final pl in playlists) {
      if (pl.id == id) return pl;
    }
    return null;
  }

  Playlist createPlaylist(String name) {
    final pl = Playlist(name: name);
    playlists.add(pl);
    activePlaylistId ??= pl.id;
    _changed();
    return pl;
  }

  void renamePlaylist(String id, String name) {
    final pl = playlist(id);
    if (pl == null || isHistory(pl) || name.isEmpty || pl.name == name) return;
    pl.name = name;
    _changed();
  }

  void deletePlaylist(String id) {
    if (id == historyId) return;
    playlists.removeWhere((pl) => pl.id == id);
    if (activePlaylistId == id) {
      activePlaylistId = playlists.isEmpty ? null : playlists.first.id;
    }
    _changed();
  }

  void setActivePlaylist(String? id) {
    if (activePlaylistId == id) return;
    activePlaylistId = id;
    _changed();
  }

  void setLoop({required bool all, required bool one}) {
    if (loopAll == all && loopOne == one) return;
    loopAll = all;
    loopOne = one;
    _changed();
  }

  /// Puts tracks opened with "Open files" or a drop at the top of the history.
  ///
  /// A track already in the history (same file) is removed and re-added on top.
  /// Anything past [historyLimit] tracks is dropped, oldest first.
  /// Returns the [tracks] that went into the history.
  List<Track> addToHistory(List<Track> tracks) {
    if (tracks.isEmpty) return const [];
    var pl = playlist(historyId);
    if (pl == null) {
      pl = Playlist(id: historyId, name: historyName);
      playlists.add(pl);
    }
    final paths = {for (final t in tracks) t.path};
    pl.tracks
      ..removeWhere((t) => paths.contains(t.path))
      ..insertAll(0, tracks);
    // Drop the oldest ones.
    if (pl.tracks.length > historyLimit) {
      pl.tracks.removeRange(historyLimit, pl.tracks.length);
    }
    _changed();
    return tracks;
  }

  void addTracks(String playlistId, List<Track> tracks) {
    final pl = playlist(playlistId);
    if (pl == null || tracks.isEmpty) return;
    pl.tracks.addAll(tracks);
    _changed();
  }

  void removeTracks(String playlistId, Set<String> trackIds) {
    final pl = playlist(playlistId);
    if (pl == null || trackIds.isEmpty) return;
    pl.tracks.removeWhere((t) => trackIds.contains(t.id));
    _changed();
  }

  /// Moves the tracks in [trackIds] to just before [beforeId], keeping their order.
  /// With a null [beforeId] they move to the end.
  void moveTracks(String playlistId, Set<String> trackIds, {String? beforeId}) {
    final pl = playlist(playlistId);
    if (pl == null || trackIds.isEmpty || trackIds.contains(beforeId)) return;
    final moving = [
      for (final t in pl.tracks)
        if (trackIds.contains(t.id)) t,
    ];
    pl.tracks.removeWhere((t) => trackIds.contains(t.id));
    var index = beforeId == null
        ? pl.tracks.length
        : pl.tracks.indexWhere((t) => t.id == beforeId);
    if (index < 0) index = pl.tracks.length;
    pl.tracks.insertAll(index, moving);
    _changed();
  }

  void copyTracks(String fromId, Set<String> trackIds, String toId) {
    final from = playlist(fromId);
    final to = playlist(toId);
    if (from == null || to == null) return;
    to.tracks.addAll([
      for (final t in from.tracks)
        if (trackIds.contains(t.id)) t.copy(),
    ]);
    _changed();
  }

  void _changed() {
    notifyListeners();
    if (!persist) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), flush);
  }

  /// Writes pending changes right away.
  Future<void> flush() async {
    _saveTimer?.cancel();
    final file = _file;
    if (file == null) return;
    final json = jsonEncode({
      'playlists': [for (final pl in playlists) pl.toJson()],
      'activePlaylistId': activePlaylistId,
      'loopAll': loopAll,
      'loopOne': loopOne,
    });
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(file.path);
  }
}
