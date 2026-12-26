import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'player_controller.dart';

const _widgetChannel = MethodChannel('narada/widget');

/// Connects [PlayerController] to the Android home screen AppWidget.
///
/// Pushes title, artist, playback state and app-specific volume whenever they
/// change, and handles transport / volume actions tapped on the widget.
Future<void> initAndroidWidget(
  PlayerController player, {
  MethodChannel channel = _widgetChannel,
}) async {
  String? lastTitle;
  String? lastArtist;
  bool? lastPlaying;
  int? lastVolumePercent;

  Future<void> sync() async {
    final track = player.track;
    final title = track?.title ?? '';
    final artist = track?.artist ?? '';
    final playing = player.isPlaying;
    final volPercent = (player.volume * 100).round();
    if (title == lastTitle &&
        artist == lastArtist &&
        playing == lastPlaying &&
        volPercent == lastVolumePercent) {
      return;
    }
    lastTitle = title;
    lastArtist = artist;
    lastPlaying = playing;
    lastVolumePercent = volPercent;
    try {
      await channel.invokeMethod<void>('updateWidget', {
        'title': title,
        'artist': artist,
        'isPlaying': playing,
        'volume': player.volume,
      });
    } on MissingPluginException {
      // Ignored in tests or non-Android environments.
    }
  }

  Future<void> handleAction(String action) async {
    switch (action) {
      case 'prev':
        await player.previous();
      case 'play_pause':
        await player.togglePlay();
      case 'next':
        await player.next();
      case 'vol_down':
        final step = ((player.volume * 10).round() - 1).clamp(0, 10);
        player.setVolume(step / 10);
      case 'vol_up':
        final step = ((player.volume * 10).round() + 1).clamp(0, 10);
        player.setVolume(step / 10);
    }
  }

  channel.setMethodCallHandler((call) async {
    if (call.method == 'action' && call.arguments is String) {
      await handleAction(call.arguments as String);
    }
  });

  player.addListener(() => unawaited(sync()));
  await sync();

  try {
    final pending = await channel.invokeMethod<String>('consumePendingAction');
    if (pending != null) {
      await handleAction(pending);
    }
  } on MissingPluginException {
    // Ignored in tests or non-Android environments.
  } catch (e) {
    debugPrint('Android widget pending action failed: $e');
  }
}
