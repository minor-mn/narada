import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import 'player_controller.dart';

/// Enables background playback on Android.
///
/// While playing it runs as a foreground service, and [PlayerController] can be
/// controlled from the notification, the lock screen and headset buttons.
Future<void> initBackgroundAudio(PlayerController player) async {
  // Pause when audio focus is lost to a call or another app's playback.
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());

  await AudioService.init(
    builder: () => _PlayerAudioHandler(player),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.example.narada.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationOngoing: true,
    ),
  );
}

class _PlayerAudioHandler extends BaseAudioHandler with SeekHandler {
  _PlayerAudioHandler(this.player) {
    player.addListener(_sync);
    _sync();
  }

  final PlayerController player;

  void _sync() {
    final track = player.track;
    final item = track == null
        ? null
        : MediaItem(
            id: track.id,
            title: track.title,
            artist: track.artist.isEmpty ? null : track.artist,
            album: player.playlist?.name,
            duration: player.duration,
          );
    if (mediaItem.value != item) mediaItem.add(item);

    final playing = player.isPlaying;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: track == null
            ? AudioProcessingState.idle
            : AudioProcessingState.ready,
        playing: playing,
        updatePosition: player.position,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (!player.isPlaying) await player.togglePlay();
  }

  @override
  Future<void> pause() async {
    if (player.isPlaying) await player.togglePlay();
  }

  @override
  Future<void> stop() => pause();

  @override
  Future<void> skipToNext() => player.next();

  @override
  Future<void> skipToPrevious() => player.previous();

  @override
  Future<void> seek(Duration position) => player.seek(position);
}
