import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:narada/library_store.dart';
import 'package:narada/models.dart';
import 'package:narada/player_controller.dart';
import 'package:narada/theme.dart';
import 'package:narada/ui/player_panel.dart';
import 'package:path/path.dart' as p;

Uint8List _sampleMp3() {
  final b = BytesBuilder();
  for (var i = 0; i < 4; i++) {
    b.add(
      Uint8List(417)
        ..[0] = 0xFF
        ..[1] = 0xFB
        ..[2] = 0x90
        ..[3] = 0x00,
    );
  }
  return b.takeBytes();
}

void main() {
  late Directory tempDir;
  late File mp3File;
  late LibraryStore store;
  late PlayerController player;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('narada_panel_test_');
    mp3File = File(p.join(tempDir.path, 'sample.mp3'));
    await mp3File.writeAsBytes(_sampleMp3());

    store = LibraryStore(persist: false);
    final pl = store.createPlaylist('Mix');
    store.addTracks(pl.id, [
      Track(path: mp3File.path, title: 'Original Title', artist: 'Original Artist'),
    ]);
    player = PlayerController(store);
  });

  tearDown(() async {
    player.dispose();
    await tempDir.delete(recursive: true);
  });

  Widget buildPanel() => MaterialApp(
    theme: buildTheme(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: 360,
          child: PlayerPanel(
            player: player,
            onEditPlaylists: () {},
            onOpenFiles: () {},
            visualizerOpen: false,
            onToggleVisualizer: () {},
          ),
        ),
      ),
    ),
  );

  testWidgets('volume icon pops up vertical bar above it and updates volume', (
    tester,
  ) async {
    await tester.pumpWidget(buildPanel());

    expect(find.byKey(const ValueKey('volume-popup')), findsNothing);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.volume_up_rounded));
    await tester.pump();

    final popup = find.byKey(const ValueKey('volume-popup'));
    expect(popup, findsOneWidget);

    // Popup appears above the volume icon.
    final iconRect = tester.getRect(find.byIcon(Icons.volume_up_rounded));
    final popupRect = tester.getRect(popup);
    expect(popupRect.bottom, lessThanOrEqualTo(iconRect.top));

    // Adjust slider to 0% and verify icon switches to volume_off.
    final slider = tester.widget<Slider>(find.byKey(const ValueKey('volume-slider')));
    slider.onChanged!(0.0);
    await tester.pump();
    expect(player.volume, 0.0);
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    // Adjust to 30% -> volume_down.
    final slider2 = tester.widget<Slider>(find.byKey(const ValueKey('volume-slider')));
    slider2.onChanged!(0.3);
    await tester.pump();
    expect(player.volume, 0.3);
    expect(find.byIcon(Icons.volume_down_rounded), findsOneWidget);

    // Tap icon again to close popup.
    await tester.tap(find.byIcon(Icons.volume_down_rounded));
    await tester.pump();
    expect(find.byKey(const ValueKey('volume-popup')), findsNothing);
  });

  testWidgets('tapping title and artist edits tags and writes to the mp3 file', (
    tester,
  ) async {
    await tester.pumpWidget(buildPanel());

    // Tap title -> enter new title -> submit.
    await tester.tap(find.text('Original Title'));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Edited Title');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(find.text('Edited Title'), findsOneWidget);
    expect(player.track!.title, 'Edited Title');

    // Tap artist -> enter new artist -> submit.
    await tester.tap(find.text('Original Artist'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Edited Artist');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(find.text('Edited Artist'), findsOneWidget);
    expect(player.track!.artist, 'Edited Artist');

    // Verify tags were actually written to the MP3 file on disk.
    final meta = readMetadata(mp3File, getImage: false);
    expect(meta.title, 'Edited Title');
    expect(meta.artist, 'Edited Artist');
  });

  testWidgets('pressing Escape cancels tag editing without saving', (
    tester,
  ) async {
    await tester.pumpWidget(buildPanel());

    await tester.tap(find.text('Original Title'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Should Not Save');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(find.text('Original Title'), findsOneWidget);
    expect(player.track!.title, 'Original Title');
  });
}
