import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:narada/mp3_cutter.dart';
import 'package:narada/mp3_tagger.dart';
import 'package:path/path.dart' as p;

/// Minimal valid MPEG1 Layer III / 128 kbps / 44.1 kHz frame (417 bytes).
Uint8List _mp3Frame(int marker) => Uint8List(417)
  ..[0] = 0xFF
  ..[1] = 0xFB
  ..[2] = 0x90
  ..[3] = 0x00
  ..[100] = marker;

Uint8List _rawMp3({int frames = 5}) {
  final b = BytesBuilder();
  for (var i = 0; i < frames; i++) {
    b.add(_mp3Frame(i + 1));
  }
  return b.takeBytes();
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('narada_tagger_test_');
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('writes UTF-8 title and artist to a tagless mp3 without losing audio frames', () async {
    final file = File(p.join(tempDir.path, 'tagless.mp3'));
    await file.writeAsBytes(_rawMp3(frames: 8));

    await writeMp3Tags(
      file.path,
      title: '夜に駆ける',
      artist: 'YOASOBI',
    );

    final meta = readMetadata(file, getImage: false);
    expect(meta.title, '夜に駆ける');
    expect(meta.artist, 'YOASOBI');

    final frames = parseMp3Frames(await file.readAsBytes());
    expect(frames.length, 8);
  });

  test('updates title and artist while preserving other existing ID3v2 tags', () async {
    final file = File(p.join(tempDir.path, 'tagged.mp3'));
    await file.writeAsBytes(_rawMp3(frames: 6));

    // Seed with an existing ID3v2 tag that also has an album name.
    final initial = Mp3Metadata()
      ..songName = 'Old Title'
      ..leadPerformer = 'Old Artist'
      ..album = 'Keep This Album';
    Id3v4Writer().write(file, initial);

    await writeMp3Tags(
      file.path,
      title: 'Updated Title',
      artist: 'Updated Artist',
    );

    final meta = readMetadata(file, getImage: false);
    expect(meta.title, 'Updated Title');
    expect(meta.artist, 'Updated Artist');
    expect(meta.album, 'Keep This Album');
    expect(parseMp3Frames(await file.readAsBytes()).length, 6);
  });

  test('throws when the file does not exist', () async {
    final missing = p.join(tempDir.path, 'missing.mp3');
    await expectLater(
      writeMp3Tags(missing, title: 'A', artist: 'B'),
      throwsA(isA<FileSystemException>()),
    );
  });
}
