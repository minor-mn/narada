import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'player_controller.dart';

enum ShellMode { panel, editor }

/// Menu bar presence and window handling on macOS.
///
/// There is a single window. It switches between the small control panel
/// under the menu bar and the regular-sized playlist editor window.
class DesktopShell with TrayListener, WindowListener {
  DesktopShell(this.player);

  static const panelHeight = 204.0;
  static const visualizerHeight = 150.0;
  static const editorSize = Size(920, 600);
  static const editorMinSize = Size(560, 400);

  final PlayerController player;
  final ValueNotifier<ShellMode> mode = ValueNotifier(ShellMode.panel);

  /// Whether the waveform view is shown below the panel.
  final ValueNotifier<bool> visualizerOpen = ValueNotifier(false);

  Size get panelSize =>
      Size(360, panelHeight + (visualizerOpen.value ? visualizerHeight : 0));

  /// While a dialog is open, losing focus does not close the panel.
  int _modalDepth = 0;

  bool _waitingToHide = false;
  static const _native = MethodChannel('narada/window');

  DateTime _hiddenAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> init() async {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      WindowOptions(
        size: panelSize,
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
        alwaysOnTop: true,
      ),
      () async {
        await windowManager.setPreventClose(true);
        await windowManager.setResizable(false);
        await windowManager.hide();
      },
    );
    windowManager.addListener(this);

    await trayManager.setIcon('assets/tray_icon.png', isTemplate: true);
    await trayManager.setContextMenu(
      Menu(
        items: [
          MenuItem(key: 'panel', label: 'Open Control Panel'),
          MenuItem(key: 'editor', label: 'Edit Playlists…'),
          MenuItem.separator(),
          MenuItem(key: 'quit', label: 'Quit'),
        ],
      ),
    );
    trayManager.addListener(this);
    player.addListener(_updateToolTip);
    _updateToolTip();
  }

  void _updateToolTip() {
    final t = player.track;
    trayManager.setToolTip(
      t == null
          ? 'Narada'
          : (t.artist.isEmpty ? t.title : '${t.title} — ${t.artist}'),
    );
  }

  /// Shows the control panel right below the menu bar icon.
  Future<void> showPanel() async {
    mode.value = ShellMode.panel;
    await windowManager.setMinimumSize(panelSize);
    await windowManager.setResizable(false);
    await windowManager.setTitleBarStyle(
      TitleBarStyle.hidden,
      windowButtonVisibility: false,
    );
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setBounds(
      null,
      position: await _panelPosition(),
      size: panelSize,
    );
    await windowManager.show();
    await windowManager.focus();
  }

  /// Opens or closes the waveform view. The panel grows and shrinks downward
  /// with its top-left corner fixed.
  Future<void> toggleVisualizer() async {
    visualizerOpen.value = !visualizerOpen.value;
    if (mode.value != ShellMode.panel) return;
    final position = await windowManager.getPosition();
    await windowManager.setMinimumSize(const Size(360, panelHeight));
    await windowManager.setBounds(null, position: position, size: panelSize);
  }

  Future<T> runModal<T>(Future<T> Function() body) async {
    _modalDepth++;
    try {
      return await body();
    } finally {
      _modalDepth--;
      if (mode.value == ShellMode.panel) await windowManager.focus();
    }
  }

  Future<void> showEditor() async {
    if (mode.value != ShellMode.editor) {
      mode.value = ShellMode.editor;
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: true,
      );
      await windowManager.setResizable(true);
      await windowManager.setSize(editorSize);
      await windowManager.setMinimumSize(editorMinSize);
      await windowManager.center();
    }
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _hide() async {
    _hiddenAt = DateTime.now();
    await windowManager.hide();
  }

  Future<Offset> _panelPosition() async {
    final icon = await trayManager.getBounds();
    if (icon == null) return const Offset(100, 40);
    var x = icon.center.dx - panelSize.width / 2;
    final y = icon.bottom + 6;
    try {
      // Keep the panel inside the display that has the icon.
      for (final d in await screenRetriever.getAllDisplays()) {
        final origin = d.visiblePosition ?? Offset.zero;
        final width = (d.visibleSize ?? d.size).width;
        if (icon.center.dx >= origin.dx && icon.center.dx < origin.dx + width) {
          x = x.clamp(origin.dx + 8, origin.dx + width - panelSize.width - 8);
          break;
        }
      }
    } catch (e) {
      debugPrint('Could not get display information: $e');
    }
    return Offset(x, y);
  }

  Future<void> quit() async {
    await player.store.flush();
    await trayManager.destroy();
    exit(0);
  }

  // ---- TrayListener ----

  @override
  void onTrayIconMouseDown() async {
    if (mode.value == ShellMode.editor && await windowManager.isVisible()) {
      await showEditor();
      return;
    }
    // Clicking the icon while the panel is open first blurs and closes it.
    // Treat a click right after that as "close" and do not reopen.
    final justHidden =
        DateTime.now().difference(_hiddenAt) <
        const Duration(milliseconds: 300);
    if (justHidden) return;
    if (await windowManager.isVisible()) {
      await _hide();
    } else {
      await showPanel();
    }
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'panel':
        showPanel();
      case 'editor':
        showEditor();
      case 'quit':
        quit();
    }
  }

  // ---- WindowListener ----

  @override
  void onWindowBlur() {
    if (mode.value == ShellMode.panel && _modalDepth == 0) {
      _hideAfterMouseRelease();
    }
  }

  /// Closes the panel when it loses focus, but waits while a mouse button is
  /// held, so the panel stays up while a track is dragged in from Finder.
  Future<void> _hideAfterMouseRelease() async {
    if (_waitingToHide) return;
    _waitingToHide = true;
    try {
      while (await _mouseButtonDown()) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      // Let a drop that arrives right after the release be handled first.
      await Future<void>.delayed(const Duration(milliseconds: 200));
    } finally {
      _waitingToHide = false;
    }
    if (mode.value != ShellMode.panel || _modalDepth > 0) return;
    if (await windowManager.isFocused()) return;
    await _hide();
  }

  Future<bool> _mouseButtonDown() async {
    try {
      final buttons = await _native.invokeMethod<int>('pressedMouseButtons');
      return (buttons ?? 0) & 1 != 0;
    } on MissingPluginException {
      return false;
    }
  }

  /// After a drop, keeps the panel open and brings it to the front.
  Future<void> keepPanelOpen() async {
    if (mode.value == ShellMode.panel) await windowManager.focus();
  }

  @override
  void onWindowClose() {
    // Closing the editor window leaves the app in the menu bar.
    mode.value = ShellMode.panel;
    windowManager.hide();
  }
}
