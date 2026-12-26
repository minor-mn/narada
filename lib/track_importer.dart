import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

bool _isMp3(String path) => p.extension(path).toLowerCase() == '.mp3';

/// Collects mp3 files from file and folder paths and turns them into [Track]s.
/// Folders are walked recursively.
Future<List<Track>> importPaths(
  Iterable<String> paths, {
  Map<String, String> fallbackTitles = const {},
}) async {
  final input = paths.toList();
  final rows = await Isolate.run(() => _scan(input));
  return [
    for (final r in rows)
      Track(
        path: r.path,
        title:
            r.title ??
            fallbackTitles[r.path] ??
            p.basenameWithoutExtension(r.path),
        artist: r.artist ?? '',
        durationMs: r.durationMs,
      ),
  ];
}

typedef _Row = ({String path, String? title, String? artist, int? durationMs});

List<_Row> _scan(List<String> paths) {
  final files = <String>[];
  for (final path in paths) {
    if (FileSystemEntity.isDirectorySync(path)) {
      final found = [
        for (final e in Directory(path).listSync(recursive: true))
          if (e is File && _isMp3(e.path)) e.path,
      ]..sort();
      files.addAll(found);
    } else if (_isMp3(path) && File(path).existsSync()) {
      files.add(path);
    }
  }
  return [for (final f in files) _read(f)];
}

_Row _read(String path) {
  try {
    final m = readMetadata(File(path), getImage: false);
    String? clean(String? s) =>
        (s == null || s.trim().isEmpty) ? null : s.trim();
    return (
      path: path,
      title: clean(m.title),
      artist: clean(m.artist),
      durationMs: m.duration?.inMilliseconds,
    );
  } catch (_) {
    return (path: path, title: null, artist: null, durationMs: null);
  }
}

/// Lets the user pick mp3 files with the file dialog.
Future<List<Track>> pickTracks() async {
  final picked = await FilePicker.pickFiles(
    dialogTitle: 'Choose mp3 files',
    type: FileType.custom,
    allowedExtensions: const ['mp3'],
  );
  if (picked.isEmpty) return const [];

  if (!Platform.isAndroid) {
    return importPaths([
      for (final f in picked)
        if (f.path != null) f.path!,
    ]);
  }

  // On Android a picked file is a content URI or a temporary cache copy,
  // so copy it into the app's own storage before registering it.
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'music'));
  await dir.create(recursive: true);
  final names = <String, String>{};
  for (final f in picked) {
    final dest = p.join(dir.path, '${newId()}.mp3');
    await f.xFile.saveTo(dest);
    names[dest] = p.basenameWithoutExtension(f.name);
  }
  return importPaths(names.keys, fallbackTitles: names);
}

/// Imports every mp3 under the folder chosen with the folder dialog.
Future<List<Track>> pickFolderTracks() async {
  final dir = await FilePicker.pickDirectory(
    dialogTitle: 'Choose a folder with mp3 files',
  );
  if (dir == null || dir.scheme != 'file') return const [];
  return importPaths([dir.toFilePath()]);
}
