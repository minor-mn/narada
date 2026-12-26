import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;

import 'library_store.dart';
import 'models.dart';
import 'mp3_tagger.dart';

enum LoopState { off, all, one }

/// Plays one track at a time along a playlist.
///
/// It advances tracks itself, so editing a playlist during playback
/// never requires rebuilding a queue inside the player.
class PlayerController extends ChangeNotifier {
  PlayerController(this.store) {
    _playlistId =
        store.activePlaylistId ??
        (store.playlists.isEmpty ? null : store.playlists.first.id);
    _trackId = _firstTrackId(playlist);
    _subs = [
      _player.processingStateStream.listen((s) {
        if (s == ProcessingState.completed) _onCompleted();
      }),
      _player.playingStream.listen((_) => notifyListeners()),
    ];
    store.addListener(_onStoreChanged);
    _applyLoopMode();
    _applyVolume();
  }

  final LibraryStore store;
  final AudioPlayer _player = AudioPlayer();
  late final List<StreamSubscription<void>> _subs;

  String? _playlistId;
  String? _trackId;

  /// The track loaded into the player. If it differs from [_trackId], load first.
  String? _loadedId;
  int _loadSeq = 0;

  /// While removing a track from the history itself, ignore store notifications.
  bool _skipStoreEvents = false;

  Playlist? get playlist => store.playlist(_playlistId);
  String? get playlistId => _playlistId;
  String? get trackId => _trackId;

  Track? get track {
    final pl = playlist;
    if (pl == null) return null;
    for (final t in pl.tracks) {
      if (t.id == _trackId) return t;
    }
    return null;
  }

  bool get isPlaying =>
      _player.playing && _player.processingState != ProcessingState.completed;
  bool get loopAll => store.loopAll;
  bool get loopOne => store.loopOne;
  double get volume => store.volume;

  Stream<Duration> get positionStream => _player.positionStream;
  Duration get position => _player.position;
  Duration? get duration => _player.duration ?? track?.duration;

  LoopState get loopState => loopOne
      ? LoopState.one
      : loopAll
      ? LoopState.all
      : LoopState.off;

  /// Cycles loop all -> loop one -> no loop.
  void cycleLoop() {
    final next = switch (loopState) {
      LoopState.off => LoopState.all,
      LoopState.all => LoopState.one,
      LoopState.one => LoopState.off,
    };
    store.setLoop(all: next == LoopState.all, one: next == LoopState.one);
  }

  void setVolume(double value) {
    final v = value.clamp(0.0, 1.0).toDouble();
    unawaited(_player.setVolume(v));
    store.setVolume(v);
  }

  /// Writes updated title and artist tags into the mp3 file and updates all
  /// matching entries in [store].
  Future<void> updateTrackTags(
    Track target, {
    required String title,
    required String artist,
  }) async {
    final cleanTitle = title.trim();
    final cleanArtist = artist.trim();
    await writeMp3Tags(target.path, title: cleanTitle, artist: cleanArtist);
    final displayTitle = cleanTitle.isEmpty
        ? p.basenameWithoutExtension(target.path)
        : cleanTitle;
    store.updateTrackMetadata(
      target.path,
      title: displayTitle,
      artist: cleanArtist,
    );
  }

  Future<void> togglePlay() async {
    if (isPlaying) {
      await _player.pause();
      return;
    }
    final pl = playlist;
    if (pl == null || pl.tracks.isEmpty) return;
    final current = track;
    if (current != null && _loadedId == current.id) {
      unawaited(_player.play());
      return;
    }
    final index = current == null ? 0 : pl.tracks.indexOf(current);
    await _playFrom(index, 1);
  }

  Future<void> next() async {
    final pl = playlist;
    if (pl == null || pl.tracks.isEmpty) return;
    final i = _currentIndex(pl) + 1;
    if (i < pl.tracks.length) {
      await _playFrom(i, 1);
    } else if (loopAll) {
      await _playFrom(0, 1);
    }
  }

  Future<void> previous() async {
    final pl = playlist;
    if (pl == null || pl.tracks.isEmpty) return;
    // In the middle of a track, just go back to its start.
    if (_loadedId == _trackId &&
        _player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    final i = _currentIndex(pl) - 1;
    if (i >= 0) {
      await _playFrom(i, -1);
    } else if (loopAll) {
      await _playFrom(pl.tracks.length - 1, -1);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  Future<void> seek(Duration position) async {
    await _player.seek(position);
    notifyListeners();
  }

  /// Switches playlists. If something was playing, starts the new one from the top.
  Future<void> selectPlaylist(String id) async {
    if (_playlistId == id) return;
    final wasPlaying = isPlaying;
    await _stop();
    _playlistId = id;
    _trackId = _firstTrackId(playlist);
    store.setActivePlaylist(id);
    notifyListeners();
    if (wasPlaying) await togglePlay();
  }

  Future<void> playTrack(String playlistId, String trackId) async {
    final pl = store.playlist(playlistId);
    if (pl == null) return;
    final index = pl.tracks.indexWhere((t) => t.id == trackId);
    if (index < 0) return;
    _playlistId = playlistId;
    store.setActivePlaylist(playlistId);
    await _playFrom(index, 1);
  }

  /// Puts [tracks] at the top of the history and plays the first of them.
  Future<void> playOpened(List<Track> tracks) async {
    final added = store.addToHistory(tracks);
    if (added.isEmpty) return;
    await playTrack(LibraryStore.historyId, added.first.id);
  }

  int _currentIndex(Playlist pl) =>
      pl.tracks.indexWhere((t) => t.id == _trackId);

  String? _firstTrackId(Playlist? pl) =>
      pl == null || pl.tracks.isEmpty ? null : pl.tracks.first.id;

  /// Plays the track at [index]. Unreadable tracks are skipped in [step] direction.
  ///
  /// In the history, a track whose file is gone is also removed while skipping.
  /// Past either end, playback continues from the other end only with loop all.
  Future<void> _playFrom(int index, int step) async {
    final pl = playlist;
    if (pl == null || pl.tracks.isEmpty) return;
    final seq = ++_loadSeq;
    final attempts = pl.tracks.length;
    var i = index;
    for (var tried = 0; tried < attempts && pl.tracks.isNotEmpty; tried++) {
      if (i < 0 || i >= pl.tracks.length) {
        if (!loopAll) break;
        i = i < 0 ? pl.tracks.length - 1 : 0;
      }
      final t = pl.tracks[i];
      _trackId = t.id;
      _loadedId = null;
      notifyListeners();
      try {
        await _player.setFilePath(t.path);
      } catch (e) {
        debugPrint('Skipping unreadable track: ${t.path} ($e)');
        if (seq != _loadSeq) return;
        if (LibraryStore.isHistory(pl) && !File(t.path).existsSync()) {
          _skipStoreEvents = true;
          store.removeTracks(pl.id, {t.id});
          _skipStoreEvents = false;
          // The rest shifts up after the removal, so the next track is at the same index.
          if (step < 0) i--;
        } else {
          i += step;
        }
        continue;
      }
      if (seq != _loadSeq) return;
      _loadedId = t.id;
      unawaited(_player.play());
      notifyListeners();
      return;
    }
    await _stop();
    _trackId = _firstTrackId(pl);
    notifyListeners();
  }

  Future<void> _onCompleted() async {
    final pl = playlist;
    if (pl == null || pl.tracks.isEmpty) return;
    final i = _currentIndex(pl) + 1;
    if (i < pl.tracks.length) {
      await _playFrom(i, 1);
    } else if (loopAll) {
      await _playFrom(0, 1);
    } else {
      await _stop();
      _trackId = _firstTrackId(pl);
      notifyListeners();
    }
  }

  Future<void> _stop() async {
    _loadSeq++;
    _loadedId = null;
    await _player.stop();
  }

  void _applyLoopMode() {
    unawaited(_player.setLoopMode(loopOne ? LoopMode.one : LoopMode.off));
  }

  void _applyVolume() {
    unawaited(_player.setVolume(volume));
  }

  void _onStoreChanged() {
    if (_skipStoreEvents) return;
    _applyLoopMode();
    _applyVolume();
    if (playlist == null) {
      // The playlist being played was deleted.
      unawaited(_stop());
      _playlistId = store.activePlaylistId;
      _trackId = _firstTrackId(playlist);
    } else if (track == null) {
      // The current track was removed (or tracks were added to an empty playlist).
      if (_trackId != null) unawaited(_stop());
      _trackId = _firstTrackId(playlist);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    store.removeListener(_onStoreChanged);
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }
}
