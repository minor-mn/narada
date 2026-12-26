import 'dart:math';

final _random = Random();
int _counter = 0;

String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
    '-${(_counter++).toRadixString(36)}'
    '-${_random.nextInt(1 << 32).toRadixString(36)}';

class Track {
  Track({
    String? id,
    required this.path,
    required this.title,
    this.artist = '',
    this.durationMs,
  }) : id = id ?? newId();

  /// ID of one row in a playlist. The same file added twice gets two IDs.
  final String id;
  final String path;
  final String title;
  final String artist;
  final int? durationMs;

  Duration? get duration =>
      durationMs == null ? null : Duration(milliseconds: durationMs!);

  Track copy() =>
      Track(path: path, title: title, artist: artist, durationMs: durationMs);

  Track withMetadata({required String title, required String artist}) => Track(
    id: id,
    path: path,
    title: title,
    artist: artist,
    durationMs: durationMs,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'path': path,
    'title': title,
    'artist': artist,
    'durationMs': durationMs,
  };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
    id: j['id'] as String?,
    path: j['path'] as String,
    title: j['title'] as String? ?? '',
    artist: j['artist'] as String? ?? '',
    durationMs: j['durationMs'] as int?,
  );
}

class Playlist {
  Playlist({String? id, required this.name, List<Track>? tracks})
    : id = id ?? newId(),
      tracks = tracks ?? [];

  final String id;
  String name;
  final List<Track> tracks;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'tracks': [for (final t in tracks) t.toJson()],
  };

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
    id: j['id'] as String?,
    name: j['name'] as String? ?? '',
    tracks: [
      for (final t in (j['tracks'] as List? ?? const []))
        Track.fromJson(Map<String, dynamic>.from(t as Map)),
    ],
  );
}
