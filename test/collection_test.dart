import 'package:flutter_test/flutter_test.dart';
import 'package:yandex_music_player/core/models.dart';
import 'package:yandex_music_player/ui/widgets/playlist_cover.dart';

void main() {
  group('Плейлисты и коллекция', () {
    const playlist = YmPlaylist(
      uid: 42,
      kind: 1001,
      title: 'В машину',
      trackCount: 7,
      coverUri: 'covers/%%',
    );

    test('новый плейлист по умолчанию публичный', () {
      expect(playlist.visibilityPublic, isTrue);
      expect(playlist.description, isEmpty);
    });

    test('copyWith меняет только переданные поля', () {
      final updated = playlist.copyWith(
        title: 'Дома',
        visibilityPublic: false,
        description: 'Для дома',
      );

      expect(updated.uid, 42);
      expect(updated.kind, 1001);
      expect(updated.trackCount, 7);
      expect(updated.coverUri, 'covers/%%');
      expect(updated.title, 'Дома');
      expect(updated.visibilityPublic, isFalse);
      expect(updated.description, 'Для дома');
      expect(playlist.title, 'В машину');
    });

    test('источник обложки: свой файл важнее обложки Яндекса', () {
      expect(
        playlistCoverSource(playlist, 'file:/tmp/cover.jpg'),
        'file:/tmp/cover.jpg',
      );
      expect(
        playlistCoverSource(playlist, 'ym:avatars/%%'),
        'ym:avatars/%%',
      );
      expect(
        playlistCoverSource(playlist, null),
        'https://covers/600x600',
      );
      expect(
        playlistCoverSource(playlist.copyWith(coverUri: null), null),
        isNull,
      );
    });
  });
}
