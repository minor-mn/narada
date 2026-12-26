import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:narada/mp3_cutter.dart';

/// An MPEG1 Layer III / 128 kbps / 44.1 kHz frame (417 bytes, 1152 samples).
Uint8List frame(int marker, {String? tag}) {
  final f = Uint8List(417)
    ..[0] = 0xFF
    ..[1] = 0xFB
    ..[2] = 0x90
    ..[3] = 0x00
    ..[100] = marker;
  if (tag != null) f.setRange(36, 40, tag.codeUnits);
  return f;
}

Uint8List id3v2(int bodyLength) => Uint8List(10 + bodyLength)
  ..setRange(0, 3, 'ID3'.codeUnits)
  ..[3] = 4
  ..[8] = bodyLength >> 7
  ..[9] = bodyLength & 0x7F;

Uint8List build({required int frames, bool tag = true, bool info = true}) {
  final b = BytesBuilder();
  if (tag) b.add(id3v2(300));
  if (info) b.add(frame(0, tag: 'Info'));
  for (var i = 0; i < frames; i++) {
    b.add(frame(i + 1));
  }
  return b.takeBytes();
}

void main() {
  const frameUs = 1152 * 1000000 ~/ 44100; // about 26.1 ms

  test('counts audio frames, leaving out the ID3 tag and the Info frame', () {
    final frames = parseMp3Frames(build(frames: 100));
    expect(frames.length, 100);
    expect(frames.first.offset, 310 + 417);
    expect(frames.first.samples, 1152);
    expect(frames.first.sampleRate, 44100);
  });

  test('a file with neither a tag nor an Info frame', () {
    expect(
      parseMp3Frames(build(frames: 10, tag: false, info: false)).length,
      10,
    );
  });

  test('takes only the frames in range and adds the tag and a Xing header', () {
    final source = build(frames: 100);
    final out = cutMp3(
      source,
      const Duration(microseconds: frameUs * 10),
      const Duration(microseconds: frameUs * 30),
    );
    // The original ID3v2 tag is carried over.
    expect(out.sublist(0, 310), source.sublist(0, 310));
    // Then the Xing header. The frame count is 20.
    final xing = out.sublist(310, 310 + 417);
    expect(String.fromCharCodes(xing, 36, 40), 'Xing');
    expect(ByteData.sublistView(xing).getUint32(44), 20);
    expect(ByteData.sublistView(xing).getUint32(48), 21 * 417);
    // The audio is frames 11 through 30.
    final audio = parseMp3Frames(out);
    expect(audio.length, 20);
    expect(out[audio.first.offset + 100], 11);
    expect(out[audio.last.offset + 100], 30);
    expect(out.length, 310 + 21 * 417);
  });

  test('cuts by frame number', () {
    final source = build(frames: 100);
    final out = cutMp3Frames(source, 5, 8);
    final audio = parseMp3Frames(out);
    expect([for (final f in audio) out[f.offset + 100]], [6, 7, 8]);
    expect(() => cutMp3Frames(source, 8, 8), throwsFormatException);
  });

  test('an end past the track length means up to the end', () {
    final out = cutMp3(
      build(frames: 50),
      const Duration(microseconds: frameUs * 40),
      const Duration(minutes: 5),
    );
    expect(parseMp3Frames(out).length, 10);
  });

  test('non-mp3 data and an empty range are errors', () {
    expect(
      () => cutMp3(Uint8List(2000), Duration.zero, const Duration(seconds: 1)),
      throwsFormatException,
    );
    expect(
      () => cutMp3(
        build(frames: 10),
        const Duration(seconds: 30),
        const Duration(seconds: 40),
      ),
      throwsFormatException,
    );
  });
}
