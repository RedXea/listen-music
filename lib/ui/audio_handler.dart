import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import 'player_controller.dart';

/// Мост между плеером и системой: уведомление, экран блокировки, Bluetooth.
class YmAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  PlayerController? _controller;
  String? _syncedTrackId;
  String? _syncedQueueKey;

  void attach(PlayerController controller) {
    if (identical(_controller, controller)) return;
    _controller?.removeListener(_sync);
    _controller = controller;
    _syncedTrackId = null;
    _syncedQueueKey = null;
    controller.addListener(_sync);
    _sync();
  }

  void detach(PlayerController controller) {
    if (!identical(_controller, controller)) return;
    controller.removeListener(_sync);
    _controller = null;
    _syncedTrackId = null;
    _syncedQueueKey = null;
  }

  PlayerController? get _c => _controller;

  void _sync() {
    final c = _controller;
    final track = c?.current;
    if (c == null || track == null) return;

    final art = track.coverUrl('600x600');
    if (_syncedTrackId != track.trackId) {
      _syncedTrackId = track.trackId;
      mediaItem.add(
        MediaItem(
          id: track.trackId,
          album: '',
          title: track.title,
          artist: track.artists,
          duration: track.duration,
          artUri: art.isEmpty ? null : Uri.parse(art),
        ),
      );
    }

    final queueKey =
        '${c.queue.length}:${c.queue.first.trackId}:'
        '${c.queue.last.trackId}';
    if (_syncedQueueKey != queueKey) {
      _syncedQueueKey = queueKey;
      final items = c.queue
          .map(
            (t) => MediaItem(
              id: t.trackId,
              album: '',
              title: t.title,
              artist: t.artists,
              duration: t.duration,
              artUri: t.coverUrl('600x600').isEmpty
                  ? null
                  : Uri.parse(t.coverUrl('600x600')),
            ),
          )
          .toList(growable: false);
      if (items.isNotEmpty) {
        queue.add(items);
      }
    }

    final playing = c.playing;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: _processing(c.player.processingState),
        playing: playing,
        updatePosition: c.player.position,
        bufferedPosition: c.player.bufferedPosition,
        speed: c.player.speed,
        queueIndex: c.index,
      ),
    );
  }

  AudioProcessingState _processing(ProcessingState state) {
    return switch (state) {
      ProcessingState.idle => AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };
  }

  @override
  Future<void> play() async {
    final p = _c?.player;
    if (p == null) return;
    if (p.processingState == ProcessingState.completed) {
      await p.seek(Duration.zero);
    }
    unawaited(p.play());
  }

  @override
  Future<void> pause() async {
    await _c?.player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    await _c?.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    await _c?.next();
  }

  @override
  Future<void> skipToPrevious() async {
    await _c?.prev();
  }

  @override
  Future<void> stop() async {
    await _c?.player.stop();
    await super.stop();
  }
}
