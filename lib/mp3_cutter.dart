import 'dart:typed_data';

/// One mp3 frame.
class Mp3Frame {
  const Mp3Frame(this.offset, this.length, this.samples, this.sampleRate);
  final int offset;
  final int length;
  final int samples;
  final int sampleRate;
}

const _bitratesV1L3 = [
  0,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
];
const _bitratesV2L3 = [
  0,
  8,
  16,
  24,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  144,
  160,
];
const _sampleRates = {
  3: [44100, 48000, 32000], // MPEG1
  2: [22050, 24000, 16000], // MPEG2
  0: [11025, 12000, 8000], // MPEG2.5
};

/// Returns the frame at [offset] if a Layer III frame starts there.
Mp3Frame? _frameAt(Uint8List b, int offset) {
  if (offset + 4 > b.length) return null;
  if (b[offset] != 0xFF || (b[offset + 1] & 0xE0) != 0xE0) return null;
  final version = (b[offset + 1] >> 3) & 0x3;
  final layer = (b[offset + 1] >> 1) & 0x3;
  final bitrateIndex = b[offset + 2] >> 4;
  final rateIndex = (b[offset + 2] >> 2) & 0x3;
  final padding = (b[offset + 2] >> 1) & 0x1;
  if (version == 1 || layer != 1) return null;
  if (bitrateIndex == 0 || bitrateIndex == 15 || rateIndex == 3) return null;
  final mpeg1 = version == 3;
  final bitrate = (mpeg1 ? _bitratesV1L3 : _bitratesV2L3)[bitrateIndex] * 1000;
  final sampleRate = _sampleRates[version]![rateIndex];
  final samples = mpeg1 ? 1152 : 576;
  final length = (samples ~/ 8) * bitrate ~/ sampleRate + padding;
  return Mp3Frame(offset, length, samples, sampleRate);
}

/// Length of the ID3v2 tag (0 if there is none).
int _id3v2Length(Uint8List b) {
  if (b.length < 10 || b[0] != 0x49 || b[1] != 0x44 || b[2] != 0x33) return 0;
  final size =
      (b[6] & 0x7F) << 21 |
      (b[7] & 0x7F) << 14 |
      (b[8] & 0x7F) << 7 |
      (b[9] & 0x7F);
  final footer = (b[5] & 0x10) != 0 ? 10 : 0;
  return 10 + size + footer;
}

/// Whether this is a silent frame that only carries a Xing / Info / VBRI header.
bool _isInfoFrame(Uint8List b, Mp3Frame f) {
  final end = (f.offset + f.length).clamp(0, b.length);
  final limit = (f.offset + 48).clamp(0, end - 4);
  for (var i = f.offset + 4; i <= limit; i++) {
    final tag = String.fromCharCodes(b, i, i + 4);
    if (tag == 'Xing' || tag == 'Info' || tag == 'VBRI') return true;
  }
  return false;
}

/// Lists the audio frames in order.
List<Mp3Frame> parseMp3Frames(Uint8List b) {
  var offset = _id3v2Length(b);
  // Find the first frame. Only accept a position followed by another valid frame.
  Mp3Frame? first;
  for (; offset + 4 <= b.length; offset++) {
    final f = _frameAt(b, offset);
    if (f == null) continue;
    final next = offset + f.length;
    if (next + 4 > b.length || _frameAt(b, next) != null) {
      first = f;
      break;
    }
  }
  if (first == null) return const [];

  final frames = <Mp3Frame>[];
  Mp3Frame? f = first;
  while (f != null && f.offset + f.length <= b.length) {
    frames.add(f);
    f = _frameAt(b, f.offset + f.length);
  }
  if (frames.isNotEmpty && _isInfoFrame(b, frames.first)) frames.removeAt(0);
  return frames;
}

/// Builds a Xing header frame so players report the right duration.
Uint8List _xingFrame(
  Uint8List b,
  Mp3Frame model,
  int frameCount,
  int byteCount,
) {
  final out = Uint8List(model.length);
  out.setRange(0, 4, b, model.offset);
  out[1] |= 0x01; // no CRC
  final mpeg1 = (out[1] >> 3) & 0x3 == 3;
  final mono = (out[3] >> 6) == 3;
  final sideInfo = mpeg1 ? (mono ? 17 : 32) : (mono ? 9 : 17);
  final view = ByteData.sublistView(out);
  var p = 4 + sideInfo;
  out.setRange(p, p + 4, 'Xing'.codeUnits);
  view.setUint32(p + 4, 0x3); // has frame count and byte count
  view.setUint32(p + 8, frameCount);
  view.setUint32(p + 12, byteCount + model.length);
  return out;
}

/// Cuts [start] to [end] without re-encoding.
///
/// Cuts fall on frame boundaries (about 26 ms), so they can be off by that much.
/// The original ID3v2 tag (title and so on) is carried over.
Uint8List cutMp3(Uint8List source, Duration start, Duration end) {
  final frames = parseMp3Frames(source);
  final startUs = start.inMicroseconds;
  final endUs = end.inMicroseconds;
  var first = frames.length;
  var last = 0;
  var samples = 0;
  for (var i = 0; i < frames.length; i++) {
    final t = samples * 1000000 ~/ frames[i].sampleRate;
    if (t >= endUs) break;
    if (t >= startUs) {
      if (i < first) first = i;
      last = i + 1;
    }
    samples += frames[i].samples;
  }
  return _cutFrames(source, frames, first, last);
}

/// Cuts from frame [startFrame] up to, but not including, frame [endFrame].
Uint8List cutMp3Frames(Uint8List source, int startFrame, int endFrame) =>
    _cutFrames(source, parseMp3Frames(source), startFrame, endFrame);

Uint8List _cutFrames(
  Uint8List source,
  List<Mp3Frame> frames,
  int startFrame,
  int endFrame,
) {
  if (frames.isEmpty) {
    throw const FormatException('No mp3 frames found');
  }
  final from = startFrame.clamp(0, frames.length);
  final to = endFrame.clamp(0, frames.length);
  if (from >= to) {
    throw const FormatException('No audio in the range to cut');
  }
  final picked = frames.sublist(from, to);

  final audioBytes = picked.fold<int>(0, (sum, f) => sum + f.length);
  final out = BytesBuilder(copy: false);
  final tag = _id3v2Length(source);
  if (tag > 0 && tag <= source.length) {
    out.add(Uint8List.sublistView(source, 0, tag));
  }
  // At very low bitrates the header does not fit in one frame, so leave it out.
  if (picked.first.length >= 4 + 32 + 16) {
    out.add(_xingFrame(source, picked.first, picked.length, audioBytes));
  }
  // The range is contiguous, so copy it in one piece.
  out.add(
    Uint8List.sublistView(
      source,
      picked.first.offset,
      picked.last.offset + picked.last.length,
    ),
  );
  return out.takeBytes();
}
