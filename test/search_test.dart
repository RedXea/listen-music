import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/core/models.dart';

Map<String, dynamic> _searchJson() => {
  'result': {
    'artists': {
      'total': 37,
      'perPage': 10,
      'results': [
        {
          'id': 158511,
          'name': 'Сектор Газа',
          'cover': {'uri': 'music-avatars/%%'},
          'counts': {'tracks': 106, 'directAlbums': 13},
        },
      ],
    },
    'albums': {
      'total': 25,
      'results': [
        {
          'id': 11,
          'title': 'Гуляй, мутанты!',
          'artists': [
            {'id': 158511, 'name': 'Сектор Газа'},
          ],
          'coverUri': 'covers/%%',
          'year': 1992,
          'trackCount': 12,
        },
        {
          'id': 12,
          'title': 'Враг народа',
          'artists': [
            {'id': 158511, 'name': 'Сектор Газа'},
          ],
          'year': 1989,
        },
      ],
    },
    'tracks': {
      'total': 106,
      'results': [
        {
          'id': 101,
          'albumId': 11,
          'title': 'Трактор',
          'artists': [
            {'id': 158511, 'name': 'Сектор Газа'},
          ],
          'durationMs': 180000,
        },
      ],
    },
  },
};

void main() {
  test('поиск type=all разбирает исполнителей, альбомы и треки', () {
    final r = searchResultsFromJson(_searchJson());

    expect(r.artists.length, 1);
    expect(r.artists.single.name, 'Сектор Газа');
    expect(r.artists.single.albumCount, 13);
    expect(r.artists.single.trackCount, 106);
    expect(r.artists.single.coverUrl('100x100'), 'https://music-avatars/100x100');

    expect(r.albums.length, 2);
    expect(r.albums.first.title, 'Гуляй, мутанты!');
    expect(r.albums.first.artists, 'Сектор Газа');
    expect(r.albums.first.year, 1992);

    expect(r.tracks.length, 1);
    expect(r.tracks.single.trackId, '101:11');
    expect(r.tracks.single.primaryArtist?.id, 158511);

    expect(r.artistsTotal, 37);
    expect(r.albumsTotal, 25);
    expect(r.tracksTotal, 106);
    expect(r.isEmpty, isFalse);
  });

  test('пустой ответ поиска не считается найденным', () {
    final r = searchResultsFromJson({'result': {'tracks': {'results': []}}});
    expect(r.isEmpty, isTrue);
    expect(r.tracksTotal, 0);
  });

  test('artistFromJson выдерживает отсутствующие cover и counts', () {
    final artist = artistFromJson({'id': '7', 'name': 'Без обложки'});
    expect(artist, isNotNull);
    expect(artist!.coverUrl(), '');
    expect(artist.albumCount, 0);
    expect(artistFromJson({'name': 'Нет id'}), isNull);
  });

  test('следующая страница добавляется без дублей', () {
    final first = searchResultsFromJson(_searchJson());
    final merged = first.merge(searchResultsFromJson(_searchJson()));

    expect(merged.tracks.length, 1);
    expect(merged.artists.length, 1);
    expect(merged.albums.length, 2);
    expect(merged.albumsTotal, 25);
  });
}
