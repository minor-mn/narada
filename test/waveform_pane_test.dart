import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_waveform/just_waveform.dart';
import 'package:narada/library_store.dart';
import 'package:narada/models.dart';
import 'package:narada/player_controller.dart';
import 'package:narada/theme.dart';
import 'package:narada/ui/player_panel.dart';
import 'package:narada/ui/waveform_pane.dart';

/// A 10 second waveform (50 pixels per second).
Waveform fakeWaveform() => Waveform(
  version: 1,
  flags: 0,
  sampleRate: 44100,
  samplesPerPixel: 882,
  length: 500,
  data: Int16List.fromList([
    for (var i = 0; i < 500; i++) ...[-(i % 50) * 100, (i % 50) * 100],
  ]),
);

class _RecordingPlayer extends PlayerController {
  _RecordingPlayer(super.store);

  final List<Duration> seeks = [];

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }
}

void main() {
  late PlayerController player;

  setUp(() {
    final store = LibraryStore(persist: false);
    final pl = store.createPlaylist('Main');
    store.addTracks(pl.id, [Track(path: '/a.mp3', title: 'a')]);
    player = PlayerController(store);
  });

  tearDown(() => player.dispose());

  testWidgets(
    'zooms in and out with the gap between the bars (no snapping without frame info)',
    (tester) async {
      tester.view.physicalSize = const Size(436, 150);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: WaveformPane(
              player: player,
              loadWaveform: (_) async => fakeWaveform(),
              // Without a readable frame layout the bars move freely, with no snapping.
              loadFrameGrid: (_) async => null,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('0:00.00 – 0:10.00 (0:10.00)'), findsOneWidget);

      // The waveform is 436 - 36 of side padding = 400px wide.
      final area = tester.getRect(find.byKey(const ValueKey('waveform')));
      expect(area.width, 400);

      Future<TestGesture> grab(double fromX, double toX) async {
        final g = await tester.startGesture(
          Offset(area.left + fromX, area.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        // Use up the slop before the gesture counts as a drag.
        await g.moveBy(const Offset(30, 0));
        await g.moveTo(Offset(area.left + toX, area.center.dy));
        return g;
      }

      Future<void> dragBar(double fromX, double toX) async {
        final g = await grab(fromX, toX);
        await g.up();
        await tester.pumpAndSettle(); // wait for the zoom animation
      }

      /// Reads the end position, in seconds, from "start – end (length)".
      double endSeconds() {
        final label = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .firstWhere((t) => t.contains('–'));
        final end = label.split('–')[1].split('(')[0].trim();
        final parts = end.split(':');
        return int.parse(parts[0]) * 60 + double.parse(parts[1]);
      }

      // Whole track shown (10 s = 400px). Start bar to 25%. The range is wide, so no zoom.
      await dragBar(2, 100);
      expect(find.text('0:02.50 – 0:10.00 (0:07.50)'), findsOneWidget);

      // End bar to 75%. The view zooms so the 5 s range fills 60% of the width,
      // which puts the bars at 80px and 320px.
      await dragBar(398, 300);
      expect(find.text('0:02.50 – 0:07.50 (0:05.00)'), findsOneWidget);

      // In the zoomed coordinates, move the end bar to 3.0 s. The view zooms in further.
      await dragBar(320, 104);
      expect(find.text('0:02.50 – 0:03.00 (0:00.50)'), findsOneWidget);

      // Now 400px is about 0.83 s, so 5px is about 10 ms.
      await dragBar(320, 325);
      expect(find.text('0:02.50 – 0:03.01 (0:00.51)'), findsOneWidget);

      // The end bar cannot pass the start bar (minimum gap 10 ms).
      await dragBar(320, 10);
      expect(find.text('0:02.50 – 0:02.51 (0:00.01)'), findsOneWidget);

      // Holding a bar at the right edge widens the view and reaches what was out of sight.
      // The view is at its minimum of 0.15 s (2.43 to 2.58 s) and the end bar is at about 213px.
      final g = await grab(216, 399);
      final before = endSeconds();
      await tester.pump(const Duration(seconds: 2));
      expect(endSeconds(), greaterThan(before + 0.2));
      await g.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('bars snap to mp3 frame boundaries (about 26 ms apart)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(436, 150);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A 44.1 kHz mp3: one frame = 1152 samples, about 26.12 ms. 383 frames is about 10 s.
    const frameMicros = 1152 * 1000000 / 44100;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: WaveformPane(
            player: player,
            loadWaveform: (_) async => fakeWaveform(),
            loadFrameGrid: (_) async => (count: 383, frameMicros: frameMicros),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('0:00.00 – 0:10.00 (0:10.00)'), findsOneWidget);

    final area = tester.getRect(find.byKey(const ValueKey('waveform')));
    Future<void> dragBar(double fromX, double toX) async {
      final g = await tester.startGesture(
        Offset(area.left + fromX, area.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await g.moveTo(Offset(area.left + toX, area.center.dy));
      await g.up();
      await tester.pumpAndSettle();
    }

    // 25% = 2.5013 s -> the nearest boundary is frame 96 (2.5078 s).
    await dragBar(2, 100);
    expect(find.text('0:02.51 – 0:10.00 (0:07.50)'), findsOneWidget);

    // End bar to the left of the start bar. The minimum gap is one frame (frame 97 = 2.5339 s).
    await dragBar(398, 20);
    expect(find.text('0:02.51 – 0:02.53 (0:00.03)'), findsOneWidget);

    // After zooming, 400px is 0.15 s. Moving 1px (about 0.4 ms) does not reach the next boundary.
    final endX =
        tester.getRect(find.byKey(const ValueKey('waveform'))).width *
        ((97 / 383 - (96.5 / 383 - 0.0075)) / 0.015);
    await dragBar(endX, endX + 1);
    expect(find.text('0:02.51 – 0:02.53 (0:00.03)'), findsOneWidget);
    // Moving one frame's worth (about 70px) advances exactly one frame.
    await dragBar(endX, endX + 70);
    expect(find.text('0:02.51 – 0:02.56 (0:00.05)'), findsOneWidget);
  });

  testWidgets('the loop icon cycles all -> one -> off', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: PlayerPanel(
            player: player,
            onEditPlaylists: () {},
            onOpenFiles: () {},
            visualizerOpen: false,
            onToggleVisualizer: () {},
          ),
        ),
      ),
    );
    expect(player.loopState, LoopState.off);
    await tester.tap(find.byTooltip('Loop: off'));
    await tester.pump();
    expect(player.loopState, LoopState.all);
    await tester.tap(find.byTooltip('Loop: all'));
    await tester.pump();
    expect(player.loopState, LoopState.one);
    expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Loop: one'));
    await tester.pump();
    expect(player.loopState, LoopState.off);
  });

  testWidgets('seeking on the waveform is clamped between start and end bars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(436, 150);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final store = LibraryStore(persist: false);
    final pl = store.createPlaylist('Main');
    store.addTracks(pl.id, [Track(path: '/a.mp3', title: 'a')]);
    final recorder = _RecordingPlayer(store);
    addTearDown(recorder.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: WaveformPane(
            player: recorder,
            loadWaveform: (_) async => fakeWaveform(),
            loadFrameGrid: (_) async => null,
          ),
        ),
      ),
    );
    await tester.pump();

    final area = tester.getRect(find.byKey(const ValueKey('waveform')));
    Future<void> drag(double fromX, double toX) async {
      final g = await tester.startGesture(
        Offset(area.left + fromX, area.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 0));
      await g.moveTo(Offset(area.left + toX, area.center.dy));
      await g.up();
      await tester.pumpAndSettle();
    }

    // Move start to 25% (2.5 s) and end to 75% (7.5 s).
    // After zoom, 2.5 s is at 80px and 7.5 s is at 320px.
    await drag(2, 100);
    await drag(398, 300);
    expect(find.text('0:02.50 – 0:07.50 (0:05.00)'), findsOneWidget);
    recorder.seeks.clear();

    // Drag playback position left past the start bar -> clamped to 2.5 s.
    await drag(200, 10);
    expect(recorder.seeks.last, const Duration(milliseconds: 2500));

    // Drag playback position right past the end bar -> clamped to 7.5 s.
    await drag(200, 390);
    expect(recorder.seeks.last, const Duration(milliseconds: 7500));
  });
}
