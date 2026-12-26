import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

/// Writes ID3v2.4 title and artist tags to the mp3 file at [path],
/// preserving any other existing metadata (album, artwork, etc.).
Future<void> writeMp3Tags(
  String path, {
  required String title,
  required String artist,
}) {
  return Isolate.run(() => _writeMp3TagsSync(path, title, artist));
}

void _writeMp3TagsSync(String path, String title, String artist) {
  final file = File(path);
  if (!file.existsSync()) {
    throw FileSystemException('File not found', path);
  }

  Mp3Metadata metadata;
  try {
    final existing = readAllMetadata(file);
    metadata = existing is Mp3Metadata ? existing : Mp3Metadata();
  } catch (_) {
    // Files without any existing ID3 tag fall back to a fresh ID3v2.4 tag.
    metadata = Mp3Metadata();
  }

  final cleanTitle = title.trim();
  final cleanArtist = artist.trim();
  metadata.setTitle(cleanTitle.isEmpty ? null : cleanTitle);
  metadata.setArtist(cleanArtist.isEmpty ? null : cleanArtist);

  Id3v4Writer().write(file, metadata);
}
