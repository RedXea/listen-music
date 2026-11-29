import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/models.dart';
import '../theme.dart';

/// Источник обложки плейлиста: локальный файл, URI Яндекса или каталог.
///
/// Яндекс не предоставляет API для смены обложки плейлиста, поэтому
/// пользовательский выбор хранится локально (AppSettings.playlistCovers).
String? playlistCoverSource(YmPlaylist playlist, String? override) {
  if (override != null && override.isNotEmpty) return override;
  final uri = playlist.coverUri;
  if (uri == null || uri.isEmpty) return null;
  return 'https://${uri.replaceAll('%%', '600x600')}';
}

/// Копирует выбранную картинку рядом с сессией и возвращает `file:<path>`.
Future<String> savePlaylistCoverFile(
  String path,
  int uid,
  int kind,
) async {
  final dir = await getApplicationSupportDirectory();
  final folder = Directory('${dir.path}/ymusic/covers');
  if (!await folder.exists()) await folder.create(recursive: true);
  final name = path.split(RegExp(r'[\\/]')).last;
  final ext = name.contains('.') ? '.${name.split('.').last}' : '.jpg';
  final target = File('${folder.path}/${uid}_$kind${ext.toLowerCase()}');
  final bytes = await File(path).readAsBytes();
  await target.writeAsBytes(bytes, flush: true);
  return 'file:${target.path}';
}

/// Обложка плейлиста: своя картинка, обложка Яндекса или градиент-заглушка.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.source,
    this.size = 56,
    this.radius = 6,
    this.icon = Icons.queue_music,
  });

  final String? source;
  final double size;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          colors: [
            SpColor.cardHover,
            Color.lerp(SpColor.cardHover, Colors.black, 0.45)!,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(icon, size: size * 0.42, color: SpColor.textMuted),
    );

    final src = source;
    if (src == null || src.isEmpty) return placeholder;

    final image = src.startsWith('file:')
        ? Image.file(
            File(src.substring(5)),
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => placeholder,
          )
        : Image.network(
            src.startsWith('ym:')
                ? 'https://${src.substring(3).replaceAll('%%', '600x600')}'
                : src,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => placeholder,
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: image,
    );
  }
}
