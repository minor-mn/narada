import 'package:flutter_test/flutter_test.dart';
import 'package:narada/library_store.dart';
import 'package:narada/models.dart';

void main() {
  late LibraryStore store;
  late Playlist pl;

  List<String> titles() => [for (final t in pl.tracks) t.title];
  String idOf(String title) => pl.tracks.firstWhere((t) => t.title == title).id;

  setUp(() {
    store = LibraryStore(persist: false);
    pl = store.createPlaylist('test');
    store.addTracks(pl.id, [
      for (final n in ['a', 'b', 'c', 'd', 'e'])
        Track(path: '/$n.mp3', title: n),
    ]);
  });

  test('the first playlist created becomes the active one', () {
    expect(store.activePlaylistId, pl.id);
  });

  test('moves several tracks forward, keeping their order', () {
    store.moveTracks(pl.id, {idOf('d'), idOf('b')}, beforeId: idOf('a'));
    expect(titles(), ['b', 'd', 'a', 'c', 'e']);
  });

  test('moves to the end when beforeId is omitted', () {
    store.moveTracks(pl.id, {idOf('a'), idOf('c')});
    expect(titles(), ['b', 'd', 'e', 'a', 'c']);
  });

  test('dropping onto one of the moved tracks does nothing', () {
    store.moveTracks(pl.id, {idOf('b'), idOf('c')}, beforeId: idOf('c'));
    expect(titles(), ['a', 'b', 'c', 'd', 'e']);
  });

  test('removes tracks', () {
    store.removeTracks(pl.id, {idOf('a'), idOf('e')});
    expect(titles(), ['b', 'c', 'd']);
  });

  test('a copy in another playlist gets a new ID', () {
    final other = store.createPlaylist('other');
    final id = idOf('c');
    store.copyTracks(pl.id, {id}, other.id);
    expect(other.tracks.single.title, 'c');
    expect(other.tracks.single.id, isNot(id));
    expect(pl.tracks.length, 5);
  });

  test('deleting the active playlist activates the first one left', () {
    final other = store.createPlaylist('other');
    store.deletePlaylist(pl.id);
    expect(store.activePlaylistId, other.id);
  });

  group('history', () {
    Playlist history() => store.playlist(LibraryStore.historyId)!;
    List<String> historyTitles() => [for (final t in history().tracks) t.title];
    Track t(String n) => Track(path: '/$n.mp3', title: n);

    test(
      'opened tracks go on top, and a repeated file moves back to the top',
      () {
        store.addToHistory([t('x'), t('y')]);
        expect(history().name, 'History');
        expect(historyTitles(), ['x', 'y']);
        store.addToHistory([t('z')]);
        expect(historyTitles(), ['z', 'x', 'y']);
        store.addToHistory([t('y')]);
        expect(historyTitles(), ['y', 'z', 'x']);
        expect(store.playlists.length, 2);
      },
    );

    test('drops the oldest tracks past 100', () {
      store.addToHistory([for (var i = 0; i < 100; i++) t('old$i')]);
      store.addToHistory([t('new1'), t('new2')]);
      expect(history().tracks.length, 100);
      expect(historyTitles().take(3), ['new1', 'new2', 'old0']);
      expect(historyTitles().last, 'old97');
    });

    test('tracks can be removed from the history', () {
      store.addToHistory([t('x'), t('y')]);
      store.removeTracks(LibraryStore.historyId, {history().tracks.first.id});
      expect(historyTitles(), ['y']);
    });

    test('it cannot be renamed or deleted', () {
      store.addToHistory([t('x')]);
      store.renamePlaylist(LibraryStore.historyId, 'other');
      store.deletePlaylist(LibraryStore.historyId);
      expect(history().name, 'History');
    });
  });

  test('JSON round trip', () {
    final restored = Playlist.fromJson(pl.toJson());
    expect(restored.id, pl.id);
    expect(
      [for (final t in restored.tracks) t.id],
      [for (final t in pl.tracks) t.id],
    );
  });
}
