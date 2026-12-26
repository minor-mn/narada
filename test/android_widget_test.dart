import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:narada/android_widget.dart';
import 'package:narada/library_store.dart';
import 'package:narada/models.dart';
import 'package:narada/player_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('syncs state to Android widget and handles volume actions', () async {
    const channel = MethodChannel('narada/widget_test');
    final calls = <MethodCall>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'consumePendingAction') return 'vol_down';
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final store = LibraryStore(persist: false);
    final pl = store.createPlaylist('Main');
    store.addTracks(pl.id, [
      Track(path: '/song.mp3', title: 'Song', artist: 'Artist'),
    ]);
    final player = PlayerController(store);
    addTearDown(player.dispose);

    await initAndroidWidget(player, channel: channel);
    // Initial sync + pending vol_down -> volume 0.9 + second sync.
    expect(player.volume, closeTo(0.9, 1e-9));
    final updates = [
      for (final c in calls)
        if (c.method == 'updateWidget')
          Map<String, dynamic>.from(c.arguments as Map),
    ];
    expect(updates.first['title'], 'Song');
    expect(updates.first['artist'], 'Artist');
    expect(updates.first['volume'], 1.0);
    expect(updates.last['volume'], closeTo(0.9, 1e-9));

    // Simulate widget tapping vol_up via binary messenger.
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(const MethodCall('action', 'vol_up')),
          (_) {},
        );
    expect(player.volume, closeTo(1.0, 1e-9));
  });
}
