import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show lerpDouble;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:just_waveform/just_waveform.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../mp3_cutter.dart';
import '../player_controller.dart';
import '../theme.dart';

int _extractSeq = 0;

/// Extracts the waveform of a whole track, at 2 ms steps so it holds up when zoomed in.
Future<Waveform> extractWaveform(String audioPath) async {
  final dir = await getTemporaryDirectory();
  // On macOS the cache folder may not exist yet.
  await dir.create(recursive: true);
  final out = File(p.join(dir.path, 'waveform-$pid-${_extractSeq++}.wave'));
  try {
    final done = await JustWaveform.extract(
      audioInFile: File(audioPath),
      waveOutFile: out,
      zoom: const WaveformZoom.pixelsPerSecond(500),
    ).firstWhere((e) => e.waveform != null);
    return done.waveform!;
  } finally {
    if (await out.exists()) await out.delete();
  }
}

/// Cuts in another isolate. A closure created inside a State method would try
/// to send the whole widget and fail, so this lives at the top level.
Future<Uint8List> _cutFile(String path, Duration start, Duration end) =>
    Isolate.run(() => cutMp3(File(path).readAsBytesSync(), start, end));

Future<Uint8List> _cutFileFrames(String path, int startFrame, int endFrame) =>
    Isolate.run(
      () => cutMp3Frames(File(path).readAsBytesSync(), startFrame, endFrame),
    );

/// Layout of the mp3 frames. Cuts are only possible on these boundaries,
/// so the bars snap to the same grid (about 26 ms at 44.1 kHz).
typedef FrameGrid = ({int count, double frameMicros});

/// Reads the frame count and frame length from a file. Null if it is not a readable mp3.
Future<FrameGrid?> readFrameGrid(String path) => Isolate.run(() {
  try {
    final frames = parseMp3Frames(File(path).readAsBytesSync());
    if (frames.isEmpty) return null;
    final f = frames.first;
    return (
      count: frames.length,
      frameMicros: f.samples * 1000000 / f.sampleRate,
    );
  } on FileSystemException {
    return null;
  }
});

/// Wraps work that runs only while a dialog is open.
/// The macOS panel uses it to stay open when focus moves to the dialog.
typedef ModalRunner = Future<T> Function<T>(Future<T> Function() body);

/// Waveform of the current track, with two bars that set the range to cut.
///
/// The bars snap to mp3 frame boundaries, so the cut lands exactly where shown.
/// When a bar is released, the zoom changes so the range fills 60% of the width.
/// The closer the bars, the higher the zoom, for fine adjustment. Dragging a bar
/// to the edge and holding it there widens the view in that direction.
class WaveformPane extends StatefulWidget {
  const WaveformPane({
    super.key,
    required this.player,
    this.runModal,
    this.loadWaveform = extractWaveform,
    this.loadFrameGrid = readFrameGrid,
  });

  final PlayerController player;
  final ModalRunner? runModal;
  final Future<Waveform> Function(String path) loadWaveform;
  final Future<FrameGrid?> Function(String path) loadFrameGrid;

  @override
  State<WaveformPane> createState() => _WaveformPaneState();
}

enum _Drag { start, end, seek }

class _WaveformPaneState extends State<WaveformPane>
    with SingleTickerProviderStateMixin {
  static const _handleReach = 14.0;

  /// Minimum gap between the two bars when the frame layout is unknown.
  static const _minGap = Duration(milliseconds: 10);

  /// Share of the visible span taken by the selection. The rest is margin on both sides.
  static const _selectionShare = 0.6;

  /// The view never zooms in past this time span.
  static const _minViewSpan = Duration(milliseconds: 150);

  /// Holding a bar within this distance of an edge widens the view.
  static const _edgeZone = 6.0;

  String? _path;
  Waveform? _waveform;
  FrameGrid? _grid;
  double _peak = 1;
  String? _error;

  /// Both ends of the range, as fractions of the whole track.
  double _start = 0;
  double _end = 1;

  /// The span currently shown, as fractions of the whole track.
  double _viewStart = 0;
  double _viewEnd = 1;

  _Drag? _drag;
  double _dragX = 0;
  double _dragWidth = 1;
  Timer? _edgeTimer;

  late final AnimationController _zoom = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  double _fromStart = 0, _fromEnd = 1, _toStart = 0, _toEnd = 1;

  bool _exporting = false;
  String? _status;

  PlayerController get player => widget.player;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() {
      final t = Curves.easeOutCubic.transform(_zoom.value);
      setState(() {
        _viewStart = lerpDouble(_fromStart, _toStart, t)!;
        _viewEnd = lerpDouble(_fromEnd, _toEnd, t)!;
      });
    });
    player.addListener(_onPlayerChanged);
    _onPlayerChanged();
  }

  @override
  void dispose() {
    _edgeTimer?.cancel();
    _zoom.dispose();
    player.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    final path = player.track?.path;
    if (path == _path) return;
    _path = path;
    _waveform = null;
    _grid = null;
    _error = null;
    _status = null;
    _start = 0;
    _end = 1;
    _zoom.stop();
    _viewStart = 0;
    _viewEnd = 1;
    if (mounted) setState(() {});
    if (path != null) _load(path);
  }

  Future<void> _load(String path) async {
    try {
      final gridFuture = widget.loadFrameGrid(path);
      final wf = await widget.loadWaveform(path);
      final grid = await gridFuture;
      if (!mounted || _path != path) return;
      var peak = 1;
      for (var i = 0; i < wf.length; i++) {
        peak = math.max(
          peak,
          math.max(wf.getPixelMin(i).abs(), wf.getPixelMax(i).abs()),
        );
      }
      setState(() {
        _waveform = wf;
        _grid = grid;
        _peak = peak.toDouble();
      });
    } catch (e) {
      if (!mounted || _path != path) return;
      setState(() => _error = 'Could not load the waveform');
      debugPrint('Waveform extraction failed: $path ($e)');
    }
  }

  /// Track length. Based on the frame layout when it is known.
  Duration get _total {
    final grid = _grid;
    if (grid != null) {
      return Duration(microseconds: (grid.count * grid.frameMicros).round());
    }
    return _waveform?.duration ?? player.duration ?? Duration.zero;
  }

  /// Snaps to the nearest frame boundary.
  double _snap(double fraction) {
    final grid = _grid;
    return grid == null
        ? fraction
        : (fraction * grid.count).round() / grid.count;
  }

  /// Minimum gap between the two bars (one frame).
  double get _gap {
    final grid = _grid;
    return grid == null ? _fractionOf(_minGap) : 1 / grid.count;
  }

  Duration _at(double fraction) => _total * fraction;

  /// [d] as a fraction of the whole track.
  double _fractionOf(Duration d) {
    final total = _total.inMicroseconds;
    return total <= 0 ? 1 : (d.inMicroseconds / total).clamp(0.0, 1.0);
  }

  double get _viewSpan => _viewEnd - _viewStart;
  double _toX(double fraction, double width) =>
      (fraction - _viewStart) / _viewSpan * width;
  double _toFraction(double x, double width) =>
      (_viewStart + x / width * _viewSpan).clamp(0.0, 1.0);

  // ---- Bars ----

  void _dragStart(double x, double width) {
    _zoom.stop();
    final startX = _toX(_start, width);
    final endX = _toX(_end, width);
    final ds = (x - startX).abs();
    final de = (x - endX).abs();
    if (math.min(ds, de) > _handleReach) {
      _drag = _Drag.seek;
    } else if (ds == de) {
      // When they overlap, pick the bar that can move in that direction.
      _drag = x < startX ? _Drag.start : _Drag.end;
    } else {
      _drag = ds < de ? _Drag.start : _Drag.end;
    }
    if (_drag != _Drag.seek) {
      _edgeTimer = Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => _expandAtEdge(),
      );
    }
    _dragUpdate(x, width);
  }

  void _dragUpdate(double x, double width) {
    _dragX = x;
    _dragWidth = width;
    final f = _toFraction(x, width);
    final snapped = _snap(f);
    final gap = _gap;
    switch (_drag) {
      case _Drag.start:
        setState(() => _start = math.max(0, math.min(snapped, _end - gap)));
      case _Drag.end:
        setState(() => _end = math.min(1, math.max(snapped, _start + gap)));
      case _Drag.seek:
        player.seek(_at(f.clamp(_start, _end)));
      case null:
    }
  }

  void _dragEnd() {
    _edgeTimer?.cancel();
    _edgeTimer = null;
    final wasHandle = _drag == _Drag.start || _drag == _Drag.end;
    _drag = null;
    if (wasHandle) _fitViewToSelection();
  }

  /// While a bar is held at the edge of the view, widen the view in that direction.
  void _expandAtEdge() {
    final grow = _viewSpan * 0.04;
    if (_dragX <= _edgeZone && _viewStart > 0) {
      _viewStart = math.max(0, _viewStart - grow);
    } else if (_dragX >= _dragWidth - _edgeZone && _viewEnd < 1) {
      _viewEnd = math.min(1, _viewEnd + grow);
    } else {
      return;
    }
    _dragUpdate(_dragX, _dragWidth);
  }

  /// Sets the zoom so the selection fills [_selectionShare] of the width.
  void _fitViewToSelection() {
    final span = math
        .max((_end - _start) / _selectionShare, _fractionOf(_minViewSpan))
        .clamp(0.0, 1.0);
    final center = (_start + _end) / 2;
    final from = (center - span / 2).clamp(0.0, 1.0 - span);
    _fromStart = _viewStart;
    _fromEnd = _viewEnd;
    _toStart = from;
    _toEnd = from + span;
    _zoom.forward(from: 0);
  }

  // ---- Cutting ----

  Future<void> _export() async {
    final path = _path;
    if (path == null || _exporting) return;
    final start = _at(_start);
    final end = _at(_end);
    setState(() {
      _exporting = true;
      _status = null;
    });
    String? status;
    try {
      final grid = _grid;
      final bytes = grid == null
          ? await _cutFile(path, start, end)
          : await _cutFileFrames(
              path,
              (_start * grid.count).round(),
              (_end * grid.count).round(),
            );
      final name =
          '${p.basenameWithoutExtension(path)}'
          ' (${_fileTime(start)}-${_fileTime(end)}).mp3';
      Future<Uri?> save() => FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType: 'audio/mpeg',
        dialogTitle: 'Save the selected range',
      );
      final runModal = widget.runModal;
      final saved = await (runModal == null ? save() : runModal<Uri?>(save));
      if (saved != null) status = 'Saved';
    } catch (e) {
      status = 'Could not save';
      debugPrint('Cut failed: $path ($e)');
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _status = status;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(
      fontSize: 12,
      color: AppColors.accent.withValues(alpha: 0.9),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final ready = _waveform != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _waveformArea()),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  _status ??
                      (ready
                          ? '${_clock(_at(_start))} – ${_clock(_at(_end))}'
                                ' (${_clock(_at(_end - _start))})'
                          : ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
              IconButton(
                tooltip: 'Save the selected range',
                iconSize: 20,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 34,
                  height: 34,
                ),
                color: AppColors.glow,
                disabledColor: AppColors.accent.withValues(alpha: 0.3),
                icon: const Icon(Icons.save_alt_rounded),
                onPressed: ready && !_exporting ? _export : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _waveformArea() {
    final wf = _waveform;
    if (wf == null) {
      if (_path == null) return const SizedBox.expand();
      final message = _error;
      return Center(
        child: message != null
            ? Text(message, style: const TextStyle(color: AppColors.accent))
            : const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Decide which bar was grabbed from where the pointer went down, not where it started moving.
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (d) => player.seek(
            _at(_toFraction(d.localPosition.dx, width).clamp(_start, _end)),
          ),
          onHorizontalDragStart: (d) => _dragStart(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) => _dragUpdate(d.localPosition.dx, width),
          onHorizontalDragEnd: (_) => _dragEnd(),
          onHorizontalDragCancel: _dragEnd,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeLeftRight,
            child: StreamBuilder<Duration>(
              stream: player.positionStream,
              builder: (context, snapshot) => CustomPaint(
                key: const ValueKey('waveform'),
                size: Size.infinite,
                painter: _WaveformPainter(
                  waveform: wf,
                  peak: _peak,
                  start: _start,
                  end: _end,
                  position: _fractionOf(player.position),
                  viewStart: _viewStart,
                  viewEnd: _viewEnd,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// For display: 1:23.45
String _clock(Duration d) {
  final hundredths = (d.inMilliseconds / 10).round();
  final m = hundredths ~/ 6000;
  final s = (hundredths % 6000) / 100;
  return '$m:${s.toStringAsFixed(2).padLeft(5, '0')}';
}

/// For file names: 1m23s
String _fileTime(Duration d) =>
    '${d.inMinutes}m${(d.inSeconds % 60).toString().padLeft(2, '0')}s';

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.waveform,
    required this.peak,
    required this.start,
    required this.end,
    required this.position,
    required this.viewStart,
    required this.viewEnd,
  });

  final Waveform waveform;
  final double peak;
  final double start;
  final double end;
  final double position;
  final double viewStart;
  final double viewEnd;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 3.0;
    final mid = size.height / 2;
    final span = viewEnd - viewStart;
    double toX(double fraction) => (fraction - viewStart) / span * size.width;
    final startX = toX(start);
    final endX = toX(end);
    final positionX = toX(position);
    final outside = Paint()..color = AppColors.accent.withValues(alpha: 0.28);
    final inside = Paint()..color = AppColors.primary;
    final played = Paint()..color = AppColors.glow;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Tint the selected range.
    canvas.drawRect(
      Rect.fromLTRB(startX, 0, endX, size.height),
      Paint()..color = AppColors.primary.withValues(alpha: 0.14),
    );

    int indexAt(double x) =>
        ((viewStart + x / size.width * span) * waveform.length).floor();
    for (var x = 0.0; x < size.width; x += step) {
      final from = indexAt(x);
      final to = math.max(from + 1, indexAt(x + step));
      var level = 0;
      for (var i = from; i < to; i++) {
        level = math.max(
          level,
          math.max(
            waveform.getPixelMin(i).abs(),
            waveform.getPixelMax(i).abs(),
          ),
        );
      }
      final half = math.max(1.0, level / peak * (mid - 2));
      final center = x + step / 2;
      final paint = center < startX || center > endX
          ? outside
          : center <= positionX
          ? played
          : inside;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, mid - half, x + step - 1, mid + half),
          const Radius.circular(1),
        ),
        paint,
      );
    }

    // Playback position.
    canvas.drawRect(
      Rect.fromLTWH(positionX - 0.5, 0, 1, size.height),
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );

    // The two bars that set the range. Their grips point inward.
    final bar = Paint()..color = AppColors.glow;
    void handle(double x, {required bool left}) {
      canvas.drawRect(Rect.fromLTWH(x - 1, 0, 2, size.height), bar);
      final grip = left
          ? Rect.fromLTWH(x - 1, 0, 8, 12)
          : Rect.fromLTWH(x - 7, 0, 8, 12);
      canvas.drawRRect(
        RRect.fromRectAndRadius(grip, const Radius.circular(2)),
        bar,
      );
    }

    handle(startX, left: true);
    handle(endX, left: false);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.waveform != waveform ||
      old.start != start ||
      old.end != end ||
      old.position != position ||
      old.viewStart != viewStart ||
      old.viewEnd != viewEnd;
}
