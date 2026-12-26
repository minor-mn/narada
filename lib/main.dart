import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'android_widget.dart';
import 'background_audio.dart';
import 'desktop_shell.dart';
import 'library_store.dart';
import 'player_controller.dart';
import 'theme.dart';
import 'track_importer.dart';
import 'ui/drop_to_play.dart';
import 'ui/player_panel.dart';
import 'ui/playlist_editor.dart';
import 'ui/waveform_pane.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = LibraryStore();
  await store.load();
  final player = PlayerController(store);

  DesktopShell? shell;
  if (Platform.isMacOS) {
    // The app is not sandboxed, so skip file_picker's entitlement checks.
    await FilePicker.skipEntitlementsChecks();
    shell = DesktopShell(player);
    await shell.init();
  } else if (Platform.isAndroid) {
    await initBackgroundAudio(player);
    await initAndroidWidget(player);
  }
  runApp(NaradaApp(player: player, shell: shell));
}

class NaradaApp extends StatelessWidget {
  const NaradaApp({super.key, required this.player, this.shell});

  final PlayerController player;
  final DesktopShell? shell;

  @override
  Widget build(BuildContext context) {
    final shell = this.shell;
    return MaterialApp(
      title: 'Narada',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: shell == null
          ? _MobileHome(player: player)
          : _DesktopHome(player: player, shell: shell),
    );
  }
}

/// macOS: switches between the translucent menu bar panel and the editor window.
class _DesktopHome extends StatelessWidget {
  const _DesktopHome({required this.player, required this.shell});

  final PlayerController player;
  final DesktopShell shell;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([shell.mode, shell.visualizerOpen]),
      builder: (context, _) => Scaffold(
        body: shell.mode.value == ShellMode.panel
            ? _panel()
            : DecoratedBox(
                decoration: AppColors.backdrop(opacity: 0.74),
                child: PlaylistEditor(player: player, desktop: true),
              ),
      ),
    );
  }

  Widget _panel() {
    final open = shell.visualizerOpen.value;
    return DropToPlay(
      player: player,
      onDropped: shell.keepPanelOpen,
      child: Column(
        children: [
          SizedBox(
            height: DesktopShell.panelHeight,
            width: double.infinity,
            child: DecoratedBox(
              decoration: AppColors.backdrop(opacity: 0.5),
              child: PlayerPanel(
                player: player,
                onEditPlaylists: shell.showEditor,
                onOpenFiles: () => shell.runModal(
                  () async => player.playOpened(await pickTracks()),
                ),
                visualizerOpen: open,
                onToggleVisualizer: shell.toggleVisualizer,
              ),
            ),
          ),
          if (open)
            Expanded(
              child: _VisualizerCard(
                child: WaveformPane(player: player, runModal: shell.runModal),
              ),
            ),
        ],
      ),
    );
  }
}

/// Background of the waveform view attached below the panel.
class _VisualizerCard extends StatelessWidget {
  const _VisualizerCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.72),
        border: Border(
          top: BorderSide(color: AppColors.accent.withValues(alpha: 0.35)),
        ),
      ),
      child: child,
    );
  }
}

/// Android: the control panel is the main screen; the editor opens as a page.
class _MobileHome extends StatefulWidget {
  const _MobileHome({required this.player});

  final PlayerController player;

  @override
  State<_MobileHome> createState() => _MobileHomeState();
}

class _MobileHomeState extends State<_MobileHome> {
  bool _visualizerOpen = false;

  void _openEditor() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: DecoratedBox(
            decoration: AppColors.backdrop(opacity: 1),
            child: SafeArea(
              child: PlaylistEditor(
                player: widget.player,
                desktop: false,
                onBack: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: AppColors.backdrop(opacity: 1),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: DropToPlay(
                player: widget.player,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PlayerPanel(
                      player: widget.player,
                      onEditPlaylists: _openEditor,
                      onOpenFiles: () async =>
                          widget.player.playOpened(await pickTracks()),
                      visualizerOpen: _visualizerOpen,
                      onToggleVisualizer: () =>
                          setState(() => _visualizerOpen = !_visualizerOpen),
                    ),
                    if (_visualizerOpen)
                      SizedBox(
                        height: 180,
                        child: _VisualizerCard(
                          child: WaveformPane(player: widget.player),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
