import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:narada/library_store.dart';
import 'package:narada/models.dart';
import 'package:narada/player_controller.dart';
import 'package:narada/theme.dart';
import 'package:narada/ui/playlist_editor.dart';

void main() {
  late LibraryStore store;
  late PlayerController player;
  late Playlist main;
  late Playlist other;

  List<String> titles(Playlist pl) => [for (final t in pl.tracks) t.title];

  Future<void> pumpEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(920, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    store = LibraryStore(persist: false);
    main = store.createPlaylist('Main');
    other = store.createPlaylist('Other');
    store.addTracks(main.id, [
      for (final n in ['a', 'b', 'c', 'd']) Track(path: '/$n.mp3', title: n),
    ]);
    player = PlayerController(store);
    addTearDown(player.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: PlaylistEditor(player: player, desktop: true)),
      ),
    );
    await tester.pump();
  }

  /// A row of the track list (the mini player at the bottom shows the same title).
  Finder row(String title) => find.descendant(
    of: find.byType(Draggable<TrackDrag>),
    matching: find.text(title),
  );

  Future<void> drag(WidgetTester tester, Finder from, Finder to) async {
    final gesture = await tester.startGesture(
      tester.getCenter(from),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 30));
    await tester.pumpAndSettle();
    await gesture.moveTo(tester.getCenter(to));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('dragging a row onto another moves it just before that row', (
    tester,
  ) async {
    await pumpEditor(tester);
    await drag(tester, row('a'), row('d'));
    expect(titles(main), ['b', 'c', 'a', 'd']);
  });

  testWidgets(
    'the trash appears only while dragging, and dropping there removes',
    (tester) async {
      await pumpEditor(tester);
      expect(find.text('Drop here to remove from the playlist'), findsNothing);
      await drag(
        tester,
        row('b'),
        find.text('Drop here to remove from the playlist'),
      );
      expect(titles(main), ['a', 'c', 'd']);
      expect(find.text('Drop here to remove from the playlist'), findsNothing);
    },
  );

  testWidgets('dragging onto a playlist on the left copies the track', (
    tester,
  ) async {
    await pumpEditor(tester);
    await drag(tester, row('c'), find.text('Other'));
    expect(titles(other), ['c']);
    expect(titles(main), ['a', 'b', 'c', 'd']);
  });

  testWidgets(
    'a Shift range selection can be dragged together and removed with Delete',
    (tester) async {
      await pumpEditor(tester);
      await tester.tap(row('a'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(row('b'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('2 selected'), findsOneWidget);

      await drag(tester, row('a'), row('d'));
      expect(titles(main), ['c', 'a', 'b', 'd']);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(titles(main), ['c', 'd']);
    },
  );

  testWidgets('Cmd+A selects everything', (tester) async {
    await pumpEditor(tester);
    await tester.tap(row('a'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(find.text('4 selected'), findsOneWidget);
  });
}
