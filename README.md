# Narada

An mp3 player that lives in the macOS menu bar, written in Flutter / Dart. It also runs on Android.

![Narada](screen-shot.webp)

## Install (macOS)

```bash
curl -fsSL https://raw.githubusercontent.com/minor-mn/narada/main/scripts/install.sh | sh
```

After installation, launch **Narada** from the Applications folder.

To uninstall (playlist data in `~/Library/Application Support/com.example.narada` is kept):

```bash
curl -fsSL https://raw.githubusercontent.com/minor-mn/narada/main/scripts/uninstall.sh | sh
```

## Run

```bash
flutter run -d macos
```

```bash
flutter run -d android
```

To build the macOS `.app` bundle locally:

```bash
sh scripts/make-app.sh
```

## Usage (macOS)

- Click the note icon in the menu bar to open the translucent control panel. Clicking outside closes it.
- Right-click the icon for a menu with "Edit Playlists…" and "Quit".
- The loop icon at the bottom right of the panel cycles all → one → off.
- The waveform icon to its left shows the waveform of the current track below the panel.
  - Drag the two bars to set a range, then use the save icon to save that range as a separate mp3 (no re-encoding; the original file is not changed).
  - Click or drag anywhere else on the waveform to seek.
  - The bars snap to mp3 frame boundaries (about 26 ms apart at 44.1 kHz). Cuts are only possible on those boundaries, so the saved length matches what is shown.
  - When a bar is released, the zoom changes so the range fills about 60% of the width. The closer the bars, the higher the zoom, for fine adjustment. Drag a bar to the edge of the view and hold it there to widen the view in that direction.
- Drop mp3 files or folders on the panel, or choose mp3 files with the folder button at the top right, to stop the current track and play them at once.
  - The chosen tracks go to the top of a playlist called "History" (up to 100 tracks; a repeated file moves back to the top). When a track ends, playback moves on to the next one in the history.
  - A track whose file no longer exists is removed from the history when it comes up, and playback moves on.
  - Tracks in the history can be removed in the editor window, but the playlist itself cannot be renamed or deleted.
  - The panel stays open while you drag from Finder.
- The button at the top right of the panel opens the playlist editor window.
  - Add: choose files / a folder, or drop mp3 files or folders from Finder
  - Reorder: drag rows
  - Remove: select and press Delete, or drop on the trash that appears at the bottom while dragging
  - Add to another playlist: drag onto a playlist on the left
  - Select: click / Cmd+click / Shift+click / Cmd+A; double-click to play

## Android

Playback continues when the screen is off or the app is in the background. While playing, the notification and the lock screen show previous / play-pause / next buttons, and headset buttons work too.

## Layout

| File | Role |
| --- | --- |
| `lib/main.dart` | Startup and per-platform screen layout |
| `lib/desktop_shell.dart` | Menu bar presence, switching between the panel and the editor window |
| `lib/player_controller.dart` | Playback, track advance, looping |
| `lib/background_audio.dart` | Android background playback and notification controls |
| `lib/library_store.dart` | Playlists and settings, and saving them |
| `lib/track_importer.dart` | Importing mp3 files and reading tags |
| `lib/mp3_cutter.dart` | Cutting a range out of an mp3 (frame-accurate) |
| `lib/ui/player_panel.dart` | Control panel |
| `lib/ui/waveform_pane.dart` | Waveform display and range selection |
| `lib/ui/drop_to_play.dart` | Drop area that plays what is dropped |
| `lib/ui/playlist_editor.dart` | Playlist editor |
| `lib/theme.dart` | Colors |

Playlists are saved to `~/Library/Application Support/com.example.narada/library.json`.
