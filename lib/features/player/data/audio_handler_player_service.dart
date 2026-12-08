import 'dart:async';
import 'dart:io';

import 'package:astramusic/core/platform/audio_player_service.dart';
import 'package:astramusic/core/platform/artwork_provider.dart';
import 'package:astramusic/core/utils/throttle_latest.dart';
import 'package:astramusic/features/library/domain/track.dart';
import 'package:astramusic/features/player/data/astra_audio_handler.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

final class AudioHandlerPlayerService
    implements
        AudioPlayerService,
        OriginalQueueProvider,
        PositionSnapshotProvider {
  AudioHandlerPlayerService(this._handler, {ArtworkProvider? artworkProvider})
    : _artworkProvider = artworkProvider {
    if (artworkProvider != null) {
      _artworkSubscription = _handler.mediaItem.listen(_handleMediaItem);
    }
  }

  final AstraAudioHandler _handler;
  final ArtworkProvider? _artworkProvider;
  StreamSubscription<MediaItem?>? _artworkSubscription;
  var _artworkGeneration = 0;
  bool _disposed = false;
  Future<void>? _disposeFuture;

  @override
  List<Track> get originalQueue =>
      List.unmodifiable(_handler.originalQueue.map(_toTrack));

  @override
  List<Track> get playbackQueue =>
      List.unmodifiable(_handler.queue.value.map(_toTrack));

  @override
  Stream<AudioPlaybackState> get playbackStateStream =>
      _handler.playbackState.map(_toPlaybackState).distinct(_sameState);

  @override
  Stream<Duration> get positionStream => throttleLatest(
    _handler.positionStream,
    const Duration(milliseconds: 250),
  );

  @override
  Duration get currentPosition => _handler.currentPosition;

  @override
  Stream<Duration?> get durationStream => _handler.durationStream;

  @override
  Stream<AudioItem?> get currentItemStream => _handler.mediaItem.map(
    (item) => item == null ? null : _toAudioItem(item),
  );

  @override
  Stream<List<Track>> get queueStream =>
      _handler.queue.map((items) => List.unmodifiable(items.map(_toTrack)));

  @override
  Stream<int?> get currentIndexStream =>
      _handler.playbackState.map((state) => state.queueIndex).distinct();

  @override
  Stream<bool> get shuffleEnabledStream => _handler.playbackState
      .map((state) => state.shuffleMode == AudioServiceShuffleMode.all)
      .distinct();

  @override
  Stream<RepeatMode> get repeatModeStream =>
      _handler.playbackState.map(_toRepeatMode).distinct();

  @override
  Stream<double> get volumeStream => _handler.volumeStream.distinct();

  @override
  Stream<AudioPlaybackFailure> get failureStream => _handler.failureStream.map(
    (failure) => AudioPlaybackFailure(
      track: _toTrack(failure.item),
      message: failure.message,
    ),
  );

  @override
  Future<void> loadFile({required String path, required String title}) {
    return _playQueue([
      Track(uri: path, title: title, dateAdded: DateTime.now()),
    ]);
  }

  @override
  Future<void> playQueue(List<Track> tracks, {int startIndex = 0}) {
    return _playQueue(tracks, startIndex: startIndex);
  }

  Future<void> _playQueue(List<Track> tracks, {int startIndex = 0}) async {
    if (startIndex < 0 || (tracks.isNotEmpty && startIndex >= tracks.length)) {
      throw RangeError.index(startIndex, tracks, 'startIndex');
    }
    final requestedTrack = tracks.isEmpty ? null : tracks[startIndex];
    final available = tracks.where((track) => track.isAvailable).toList();
    if (available.isEmpty) {
      await _handler.updateQueue(const []);
      throw const AudioPlayerException(
        'No hay canciones disponibles para reproducir.',
      );
    }
    final availableStartIndex = requestedTrack == null
        ? 0
        : available.indexWhere((track) => track.uri == requestedTrack.uri);
    await _handler.loadQueue(
      available.map(_toMediaItem).toList(growable: false),
      startIndex: availableStartIndex < 0 ? 0 : availableStartIndex,
    );
  }

  @override
  Future<void> play() => _handler.play();

  @override
  Future<void> pause() => _handler.pause();

  @override
  Future<void> stop() => _handler.stop();

  @override
  Future<void> seek(Duration position) => _handler.seek(position);

  @override
  Future<void> next() => _handler.skipToNext();

  @override
  Future<void> previous() => _handler.skipToPrevious();

  @override
  Future<void> skipToIndex(int index) => _handler.skipToQueueItem(index);

  @override
  Future<void> setShuffle(bool enabled) => _handler.setShuffleMode(
    enabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
  );

  @override
  Future<void> setRepeatMode(RepeatMode mode) =>
      _handler.setRepeatMode(switch (mode) {
        RepeatMode.off => AudioServiceRepeatMode.none,
        RepeatMode.all => AudioServiceRepeatMode.all,
        RepeatMode.one => AudioServiceRepeatMode.one,
      });

  @override
  Future<void> setVolume(double volume) =>
      _handler.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> addToQueue(Track track) async {
    if (!track.isAvailable) return;
    await _handler.addQueueItem(_toMediaItem(track));
  }

  @override
  Future<void> addToRow(List<Track> tracks) async {
    await _handler.addToRow(
      tracks.where((track) => track.isAvailable).map(_toMediaItem).toList(),
    );
  }

  @override
  Future<void> removeFromQueue(int index) => _handler.removeQueueItemAt(index);

  @override
  Future<void> moveInQueue(int oldIndex, int newIndex) =>
      _handler.moveQueueItem(oldIndex, newIndex);

  @override
  Future<void> clearQueue() => _handler.updateQueue(const []);

  MediaItem _toMediaItem(Track track) => MediaItem(
    id: track.uri,
    title: track.title,
    artist: track.artist,
    duration: track.duration,
    extras: {
      'trackId': track.id,
      'album': track.album,
      'trackNumber': track.trackNumber,
      'year': track.year,
      'fileSize': track.fileSize,
      'dateAddedMs': track.dateAdded.millisecondsSinceEpoch,
      'isFavorite': track.isFavorite,
      'artworkPath': track.artworkPath,
    },
    artUri: _existingArtworkUri(track.artworkPath),
  );

  Track _toTrack(MediaItem item) {
    final extras = item.extras ?? const <String, dynamic>{};
    return Track(
      id: extras['trackId'] as int?,
      uri: item.id,
      title: item.title,
      artist: item.artist,
      album: extras['album'] as String?,
      duration: item.duration,
      trackNumber: extras['trackNumber'] as int?,
      year: extras['year'] as int?,
      fileSize: extras['fileSize'] as int?,
      dateAdded: switch (extras['dateAddedMs']) {
        final int milliseconds => DateTime.fromMillisecondsSinceEpoch(
          milliseconds,
        ),
        _ => DateTime.fromMillisecondsSinceEpoch(0),
      },
      isFavorite: extras['isFavorite'] as bool? ?? false,
      artworkPath: extras['artworkPath'] as String?,
    );
  }

  AudioItem _toAudioItem(MediaItem item) => AudioItem(
    path: item.id,
    title: item.title,
    artist: item.artist,
    duration: item.duration,
    trackId: item.extras?['trackId'] as int?,
    artworkPath: item.extras?['artworkPath'] as String?,
  );

  Uri? _existingArtworkUri(String? artworkPath) {
    if (artworkPath == null) return null;
    final file = File(artworkPath);
    return file.existsSync() ? Uri.file(file.path) : null;
  }

  void _handleMediaItem(MediaItem? item) {
    final generation = ++_artworkGeneration;
    if (item != null && item.artUri == null) {
      unawaited(_attachArtwork(item, generation));
    }
  }

  Future<void> _attachArtwork(MediaItem item, int generation) async {
    final provider = _artworkProvider;
    if (provider == null) return;
    try {
      final artworkPath = await provider.artworkFor(_toTrack(item), size: 512);
      if (_disposed || generation != _artworkGeneration) return;
      if (artworkPath == null || !File(artworkPath).existsSync()) return;
      final updatedExtras = Map<String, dynamic>.of(item.extras ?? const {})
        ..['artworkPath'] = artworkPath;
      await _handler.updateMediaItem(
        item.copyWith(artUri: Uri.file(artworkPath), extras: updatedExtras),
      );
    } catch (error) {
      if (kDebugMode && !_disposed) {
        debugPrint('AstraMusic carátula: $error');
      }
    }
  }

  Future<void> dispose() => _disposeFuture ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    _artworkGeneration++;
    await _artworkSubscription?.cancel();
    _artworkSubscription = null;
    await _handler.dispose();
  }

  AudioPlaybackState _toPlaybackState(PlaybackState state) {
    final status = switch (state.processingState) {
      AudioProcessingState.loading ||
      AudioProcessingState.buffering => AudioPlaybackStatus.loading,
      AudioProcessingState.completed => AudioPlaybackStatus.completed,
      AudioProcessingState.error => AudioPlaybackStatus.error,
      AudioProcessingState.idle || AudioProcessingState.ready =>
        state.playing
            ? AudioPlaybackStatus.playing
            : AudioPlaybackStatus.paused,
    };

    return AudioPlaybackState(status, errorMessage: state.errorMessage);
  }

  RepeatMode _toRepeatMode(PlaybackState state) => switch (state.repeatMode) {
    AudioServiceRepeatMode.none => RepeatMode.off,
    AudioServiceRepeatMode.one => RepeatMode.one,
    AudioServiceRepeatMode.all ||
    AudioServiceRepeatMode.group => RepeatMode.all,
  };

  bool _sameState(AudioPlaybackState previous, AudioPlaybackState next) =>
      previous.status == next.status &&
      previous.errorMessage == next.errorMessage;
}
